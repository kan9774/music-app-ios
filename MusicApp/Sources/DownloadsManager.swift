import Foundation

enum DownloadState: Equatable {
    case notDownloaded
    case downloading(progress: Double)
    case downloaded
    case failed(String)
}

struct DownloadRecord: Codable, Equatable {
    var fileName: String
    var etag: String?
    var sizeBytes: Int64
    var coverFileName: String?
    var lyricsFileName: String?
    var downloadedAt: Date
    var manual: Bool
}

/// Gestiona las descargas de temas usando una sesión en segundo plano.
///
/// Los archivos viven en Application Support/Downloads (excluido del backup de
/// iCloud): audio completo, portada 300 y letra. El metadata.json guarda, por
/// tema, el archivo, el ETag del audio y si la descarga fue manual.
final class DownloadsManager: NSObject, ObservableObject {
    static let shared = DownloadsManager()
    static let sessionIdentifier = "com.kan9774.musicappios.downloads"

    @Published private(set) var states: [String: DownloadState] = [:]
    @Published private(set) var records: [String: DownloadRecord] = [:]
    @Published private(set) var usedSpaceBytes: Int64 = 0
    @Published private(set) var offlineListIDs: Set<Int> = []
    @Published var wifiOnly: Bool = true {
        didSet {
            guard oldValue != wifiOnly else { return }
            UserDefaults.standard.set(wifiOnly, forKey: Self.wifiOnlyKey)
            handleWifiOnlyChange()
        }
    }

    private static let wifiOnlyKey = "downloads.wifiOnly"
    private static let offlineListsKey = "downloads.offlineLists"
    private let maxRetries = 3

    private var configuration: ServerConfiguration?
    private var session: URLSession!
    private var auxSession: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var pending: [String: Bool] = [:]
    private var desiredManual: [String: Bool] = [:]
    private var attempts: [String: Int] = [:]
    private var etagsInFlight: [String: String] = [:]
    private var serverErrors: [String: Int] = [:]
    private var explicitlyCancelled: Set<String> = []
    private var usedResume: Set<String> = []
    private var retriedFresh: Set<String> = []

    // MARK: - Rutas

    static var downloadsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Downloads", isDirectory: true)
    }

    private static var metadataURL: URL {
        downloadsDirectory.appendingPathComponent("metadata.json")
    }

    private static var resumeDirectory: URL {
        downloadsDirectory.appendingPathComponent("Resume", isDirectory: true)
    }

    private static func directoryName(for trackID: String) -> String {
        Data(trackID.utf8).map { String(format: "%02x", $0) }.joined()
    }

    static func trackDirectory(for trackID: String) -> URL {
        downloadsDirectory.appendingPathComponent(directoryName(for: trackID), isDirectory: true)
    }

    private func resumeURL(for trackID: String) -> URL {
        Self.resumeDirectory.appendingPathComponent("\(Self.directoryName(for: trackID)).resume")
    }

    // MARK: - Ciclo de vida

    private override init() {
        let defaults = UserDefaults.standard
        let storedWifi = (defaults.object(forKey: Self.wifiOnlyKey) as? Bool) ?? true
        _wifiOnly = Published(initialValue: storedWifi)
        let storedLists = Set(defaults.array(forKey: Self.offlineListsKey) as? [Int] ?? [])
        _offlineListIDs = Published(initialValue: storedLists)
        super.init()

        Self.prepareDirectories()
        loadMetadata()

        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.httpMaximumConnectionsPerHost = 3
        config.timeoutIntervalForRequest = 60
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)

        let auxConfig = URLSessionConfiguration.ephemeral
        auxConfig.timeoutIntervalForRequest = 20
        auxConfig.timeoutIntervalForResource = 60
        auxConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        auxSession = URLSession(configuration: auxConfig)

        usedSpaceBytes = Self.calculateUsedSpace()
        NetworkMonitor.shared.onPathChange = { [weak self] in
            self?.networkDidChange()
        }
        reattachTasks()
    }

    func configure(_ configuration: ServerConfiguration) {
        self.configuration = configuration
    }

    private static func prepareDirectories() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: resumeDirectory, withIntermediateDirectories: true)
        excludeFromBackup(downloadsDirectory)
    }

    private static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(&values)
    }

    private func loadMetadata() {
        guard let data = try? Data(contentsOf: Self.metadataURL),
              let decoded = try? JSONDecoder().decode([String: DownloadRecord].self, from: data) else {
            return
        }
        var valid: [String: DownloadRecord] = [:]
        var restoredStates: [String: DownloadState] = [:]
        for (id, record) in decoded {
            let audioURL = Self.trackDirectory(for: id).appendingPathComponent(record.fileName)
            if FileManager.default.fileExists(atPath: audioURL.path) {
                valid[id] = record
                restoredStates[id] = .downloaded
            }
        }
        records = valid
        states = restoredStates
    }

    private func saveMetadata() {
        do {
            try FileManager.default.createDirectory(at: Self.downloadsDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(records)
            try data.write(to: Self.metadataURL, options: .atomic)
        } catch {
            // Se mantiene el estado en memoria aunque falle la escritura.
        }
        usedSpaceBytes = Self.calculateUsedSpace()
    }

    private static func calculateUsedSpace() -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        var total: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: downloadsDirectory, includingPropertiesForKeys: Array(keys)) {
            for case let url as URL in enumerator {
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true else { continue }
                total += Int64(values.fileSize ?? 0)
            }
        }
        return total
    }

    private func reattachTasks() {
        session.getAllTasks { [weak self] allTasks in
            DispatchQueue.main.async {
                guard let self = self else { return }
                for task in allTasks {
                    guard let downloadTask = task as? URLSessionDownloadTask,
                          let id = downloadTask.taskDescription,
                          !id.isEmpty else { continue }
                    if self.records[id] == nil {
                        self.tasks[id] = downloadTask
                        let progress = max(0, min(1, downloadTask.progress.fractionCompleted))
                        self.states[id] = .downloading(progress: progress)
                    }
                }
            }
        }
    }

    // MARK: - Consultas

    func state(for trackID: String) -> DownloadState {
        if let current = states[trackID] {
            return current
        }
        return records[trackID] != nil ? .downloaded : .notDownloaded
    }

    func isDownloaded(_ trackID: String) -> Bool {
        records[trackID] != nil
    }

    func localAudioURL(for trackID: String) -> URL? {
        guard let record = records[trackID] else { return nil }
        let url = Self.trackDirectory(for: trackID).appendingPathComponent(record.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func localCoverURL(for trackID: String) -> URL? {
        guard let record = records[trackID], let name = record.coverFileName else { return nil }
        let url = Self.trackDirectory(for: trackID).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func localLyricsText(for trackID: String) -> String? {
        guard let record = records[trackID], let name = record.lyricsFileName else { return nil }
        let url = Self.trackDirectory(for: trackID).appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Descarga de un tema

    func startDownload(track: Track, manual: Bool = true) {
        let id = track.id
        if var record = records[id] {
            if manual && !record.manual {
                record.manual = true
                records[id] = record
                saveMetadata()
            }
            return
        }
        if tasks[id] != nil {
            if manual {
                desiredManual[id] = true
            }
            return
        }
        guard configuration != nil else {
            states[id] = .failed("La conexión no está configurada.")
            return
        }
        guard NetworkMonitor.shared.isConnected else {
            if manual {
                states[id] = .failed("Sin conexión a la red.")
            } else {
                pending[id] = false
            }
            return
        }
        if wifiOnly && !NetworkMonitor.shared.isWiFi {
            if manual {
                states[id] = .failed("Solo Wi-Fi está activado. Conectate a una red Wi-Fi.")
            } else {
                pending[id] = false
            }
            return
        }
        attempts[id] = 0
        startTask(trackID: id, manual: manual)
    }

    private func startTask(trackID: String, manual: Bool) {
        guard let configuration = configuration else {
            states[trackID] = .failed("La conexión no está configurada.")
            return
        }
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/tracks/\(trackID)/audio"
        ) else {
            states[trackID] = .failed("No se pudo armar la dirección del audio.")
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("*/*", forHTTPHeaderField: "Accept")

        desiredManual[trackID] = manual
        explicitlyCancelled.remove(trackID)
        serverErrors.removeValue(forKey: trackID)
        etagsInFlight.removeValue(forKey: trackID)

        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: resumeURL(for: trackID)), !data.isEmpty {
            task = session.downloadTask(withResumeData: data)
            usedResume.insert(trackID)
        } else {
            task = session.downloadTask(with: request)
            usedResume.remove(trackID)
        }
        task.taskDescription = trackID
        tasks[trackID] = task
        states[trackID] = .downloading(progress: statesProgress(trackID))
        task.resume()
    }

    private func statesProgress(_ trackID: String) -> Double {
        if case .downloading(let progress)? = states[trackID] {
            return progress
        }
        return 0
    }

    func cancelDownload(trackID: String) {
        pending.removeValue(forKey: trackID)
        if let task = tasks.removeValue(forKey: trackID) {
            explicitlyCancelled.insert(trackID)
            task.cancel(byProducingResumeData: { [weak self] data in
                DispatchQueue.main.async {
                    if let data = data {
                        self?.writeResumeData(data, for: trackID)
                    }
                }
            })
        }
        if records[trackID] != nil {
            deleteFilesAndRecord(trackID)
            saveMetadata()
        }
        states[trackID] = .notDownloaded
    }

    func deleteDownload(trackID: String) {
        if let task = tasks.removeValue(forKey: trackID) {
            explicitlyCancelled.insert(trackID)
            task.cancel()
        }
        pending.removeValue(forKey: trackID)
        desiredManual.removeValue(forKey: trackID)
        attempts.removeValue(forKey: trackID)
        serverErrors.removeValue(forKey: trackID)
        etagsInFlight.removeValue(forKey: trackID)
        deleteFilesAndRecord(trackID)
        states[trackID] = .notDownloaded
        saveMetadata()
    }

    private func deleteFilesAndRecord(_ trackID: String) {
        records.removeValue(forKey: trackID)
        try? FileManager.default.removeItem(at: Self.trackDirectory(for: trackID))
        removeResumeData(for: trackID)
        usedSpaceBytes = Self.calculateUsedSpace()
    }

    func deleteAll() {
        let activeIDs = Array(tasks.keys)
        for id in activeIDs {
            explicitlyCancelled.insert(id)
            tasks[id]?.cancel()
        }
        tasks.removeAll()
        pending.removeAll()
        desiredManual.removeAll()
        attempts.removeAll()
        etagsInFlight.removeAll()
        serverErrors.removeAll()
        usedResume.removeAll()
        retriedFresh.removeAll()
        records.removeAll()
        states.removeAll()
        offlineListIDs.removeAll()
        persistOfflineLists()
        try? FileManager.default.removeItem(at: Self.downloadsDirectory)
        Self.prepareDirectories()
        saveMetadata()
        usedSpaceBytes = Self.calculateUsedSpace()
    }

    // MARK: - Listas disponibles sin conexión

    func isOfflineList(_ listID: Int) -> Bool {
        offlineListIDs.contains(listID)
    }

    func setOfflineList(listID: Int, enabled: Bool, catalog: LocalCatalog) {
        if enabled {
            offlineListIDs.insert(listID)
        } else {
            offlineListIDs.remove(listID)
        }
        persistOfflineLists()
        syncOfflineLists(catalog: catalog)
    }

    private func persistOfflineLists() {
        UserDefaults.standard.set(Array(offlineListIDs).sorted(), forKey: Self.offlineListsKey)
    }

    func handleDeletedLists(_ ids: Set<Int>) {
        guard !ids.isEmpty else { return }
        let before = offlineListIDs
        offlineListIDs.subtract(ids)
        if before != offlineListIDs {
            persistOfflineLists()
        }
    }

    func handleServerDeletedTracks(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            deleteDownload(trackID: id)
        }
    }

    /// Deja en disco exactamente los temas de las listas marcadas (más los que
    /// el usuario descargó a mano) y encola los que falten.
    func syncOfflineLists(catalog: LocalCatalog) {
        let validListIDs = Set(catalog.lists.map { $0.id })
        let pruned = offlineListIDs.intersection(validListIDs)
        if pruned != offlineListIDs {
            offlineListIDs = pruned
            persistOfflineLists()
        }

        var union = Set<String>()
        var orderedTrackIDs: [String] = []
        for list in catalog.lists where offlineListIDs.contains(list.id) {
            for id in catalog.trackIDs(inList: list.id) where union.insert(id).inserted {
                orderedTrackIDs.append(id)
            }
        }

        let obsolete = records
            .filter { !$0.value.manual && !union.contains($0.key) }
            .map { $0.key }
        for id in obsolete {
            deleteDownload(trackID: id)
        }

        for (id, manual) in Array(pending) where !manual && !union.contains(id) {
            pending.removeValue(forKey: id)
        }

        for id in orderedTrackIDs where records[id] == nil && tasks[id] == nil && pending[id] == nil {
            guard let track = catalog.track(id: id) else { continue }
            startDownload(track: track, manual: false)
        }
    }

    // MARK: - Wi-Fi y red

    private func handleWifiOnlyChange() {
        if wifiOnly && !NetworkMonitor.shared.isWiFi {
            pauseActiveTasksForWifi()
        } else if NetworkMonitor.shared.isConnected {
            resumePending()
        }
    }

    private func networkDidChange() {
        guard NetworkMonitor.shared.isConnected else { return }
        if wifiOnly && !NetworkMonitor.shared.isWiFi {
            pauseActiveTasksForWifi()
        } else {
            resumePending()
        }
    }

    private func pauseActiveTasksForWifi() {
        let activeIDs = Array(tasks.keys)
        for id in activeIDs {
            guard let task = tasks.removeValue(forKey: id) else { continue }
            pending[id] = desiredManual[id] ?? false
            explicitlyCancelled.insert(id)
            task.cancel(byProducingResumeData: { [weak self] data in
                DispatchQueue.main.async {
                    if let data = data {
                        self?.writeResumeData(data, for: id)
                    }
                }
            })
            if records[id] == nil {
                states[id] = .notDownloaded
            }
        }
    }

    private func resumePending() {
        guard configuration != nil, NetworkMonitor.shared.isConnected else { return }
        if wifiOnly && !NetworkMonitor.shared.isWiFi { return }
        let ids = Array(pending.keys)
        for id in ids {
            guard records[id] == nil, tasks[id] == nil else {
                pending.removeValue(forKey: id)
                continue
            }
            let manual = pending.removeValue(forKey: id) ?? false
            attempts[id] = 0
            startTask(trackID: id, manual: manual)
        }
    }

    // MARK: - Reanudación y auxiliares

    private func writeResumeData(_ data: Data, for trackID: String) {
        let url = resumeURL(for: trackID)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private func removeResumeData(for trackID: String) {
        try? FileManager.default.removeItem(at: resumeURL(for: trackID))
    }

    private func fetchAuxiliaryFiles(trackID: String) {
        guard let configuration = configuration else { return }
        Task { [weak self] in
            guard let self = self else { return }
            let coverName = await self.downloadCover(trackID: trackID, configuration: configuration)
            let lyricsName = await self.downloadLyrics(trackID: trackID, configuration: configuration)
            DispatchQueue.main.async {
                guard var record = self.records[trackID] else { return }
                if let coverName = coverName {
                    record.coverFileName = coverName
                }
                if let lyricsName = lyricsName {
                    record.lyricsFileName = lyricsName
                }
                self.records[trackID] = record
                self.saveMetadata()
            }
        }
    }

    private func downloadCover(trackID: String, configuration: ServerConfiguration) async -> String? {
        guard let request = APIClient.coverRequest(trackID: trackID, size: 300, configuration: configuration) else {
            return nil
        }
        do {
            let (data, response) = try await auxSession.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                return nil
            }
            let mime = (http.mimeType ?? "image/jpeg").lowercased()
            let fileName = mime.contains("png") ? "cover.png" : "cover.jpg"
            let otherName = fileName == "cover.png" ? "cover.jpg" : "cover.png"
            let directory = Self.trackDirectory(for: trackID)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(otherName))
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private func downloadLyrics(trackID: String, configuration: ServerConfiguration) async -> String? {
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/tracks/\(trackID)/lyrics"
        ) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await auxSession.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                return nil
            }
            let directory = Self.trackDirectory(for: trackID)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("lyrics.lrc"), options: .atomic)
            return "lyrics.lrc"
        } catch {
            return nil
        }
    }

    private static func fileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let number = attributes?[.size] as? NSNumber {
            return number.int64Value
        }
        return 0
    }

    private static func audioExtension(for mime: String?) -> String {
        switch (mime ?? "").lowercased() {
        case "audio/mpeg", "audio/mp3":
            return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a":
            return "m4a"
        case "audio/opus":
            return "opus"
        case "audio/flac", "audio/x-flac":
            return "flac"
        case "audio/ogg":
            return "ogg"
        default:
            return "mp3"
        }
    }

    private static func shouldRetry(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed,
             .callIsActive, .secureConnectionFailed, .cannotLoadFromNetwork, .badServerResponse,
             .zeroByteResource:
            return true
        default:
            return false
        }
    }

    private static func failureMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet:
                return "Sin conexión a internet."
            case NSURLErrorTimedOut:
                return "La descarga tardó demasiado."
            case NSURLErrorNetworkConnectionLost:
                return "Se cortó la conexión."
            default:
                return "Error de red (\(nsError.code))."
            }
        }
        return error.localizedDescription
    }
}

extension DownloadsManager: URLSessionDownloadDelegate {
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription, records[id] == nil else { return }
        let progress: Double
        if totalBytesExpectedToWrite > 0 {
            progress = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        } else {
            progress = 0
        }
        if case .downloading(let current)? = states[id], abs(current - progress) < 0.004 {
            return
        }
        states[id] = .downloading(progress: progress)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let id = downloadTask.taskDescription else {
            completionHandler(.allow)
            return
        }
        if let http = response as? HTTPURLResponse {
            if (200...299).contains(http.statusCode) {
                if let etag = http.value(forHTTPHeaderField: "ETag") {
                    etagsInFlight[id] = etag
                }
                serverErrors.removeValue(forKey: id)
                completionHandler(.allow)
            } else {
                serverErrors[id] = http.statusCode
                completionHandler(.cancel)
            }
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let id = downloadTask.taskDescription, tasks[id] != nil else { return }
        let directory = Self.trackDirectory(for: id)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            Self.excludeFromBackup(directory)
            let fileName = "audio.\(Self.audioExtension(for: downloadTask.response?.mimeType))"
            let destination = directory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)

            let etag = etagsInFlight[id]
                ?? (downloadTask.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag")
            let record = DownloadRecord(
                fileName: fileName,
                etag: etag,
                sizeBytes: Self.fileSize(at: destination),
                coverFileName: nil,
                lyricsFileName: nil,
                downloadedAt: Date(),
                manual: desiredManual[id] ?? false
            )
            records[id] = record
            states[id] = .downloaded
            tasks.removeValue(forKey: id)
            pending.removeValue(forKey: id)
            etagsInFlight.removeValue(forKey: id)
            attempts.removeValue(forKey: id)
            usedResume.remove(id)
            retriedFresh.remove(id)
            removeResumeData(for: id)
            saveMetadata()
            fetchAuxiliaryFiles(trackID: id)
        } catch {
            tasks.removeValue(forKey: id)
            states[id] = .failed("No se pudo guardar el archivo descargado.")
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription else { return }

        if explicitlyCancelled.contains(id) {
            explicitlyCancelled.remove(id)
            if pending[id] != nil, let error = error {
                let nsError = error as NSError
                if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                    writeResumeData(data, for: id)
                }
            }
            if records[id] != nil {
                states[id] = .downloaded
            }
            return
        }

        guard let error = error else {
            tasks.removeValue(forKey: id)
            attempts.removeValue(forKey: id)
            etagsInFlight.removeValue(forKey: id)
            usedResume.remove(id)
            retriedFresh.remove(id)
            return
        }

        if records[id] != nil {
            tasks.removeValue(forKey: id)
            states[id] = .downloaded
            return
        }

        if let status = serverErrors[id] {
            if status == 416, usedResume.contains(id), !retriedFresh.contains(id) {
                serverErrors.removeValue(forKey: id)
                usedResume.remove(id)
                retriedFresh.insert(id)
                removeResumeData(for: id)
                tasks.removeValue(forKey: id)
                startTask(trackID: id, manual: desiredManual[id] ?? false)
                return
            }
            tasks.removeValue(forKey: id)
            serverErrors.removeValue(forKey: id)
            states[id] = .failed("El servidor respondió con error (\(status)).")
            return
        }

        let nsError = error as NSError
        if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            writeResumeData(data, for: id)
        }

        if usedResume.contains(id), !retriedFresh.contains(id) {
            usedResume.remove(id)
            retriedFresh.insert(id)
            removeResumeData(for: id)
            tasks.removeValue(forKey: id)
            startTask(trackID: id, manual: desiredManual[id] ?? false)
            return
        }

        let attempt = (attempts[id] ?? 0) + 1
        if attempt <= maxRetries && Self.shouldRetry(error) {
            attempts[id] = attempt
            tasks.removeValue(forKey: id)
            states[id] = .downloading(progress: statesProgress(id))
            let delay = Double(attempt) * 2.0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self else { return }
                guard self.records[id] == nil, self.tasks[id] == nil, self.pending[id] == nil else { return }
                if !NetworkMonitor.shared.isConnected || (self.wifiOnly && !NetworkMonitor.shared.isWiFi) {
                    self.pending[id] = self.desiredManual[id] ?? false
                    self.states[id] = .notDownloaded
                    return
                }
                self.startTask(trackID: id, manual: self.desiredManual[id] ?? false)
            }
            return
        }

        tasks.removeValue(forKey: id)
        if wifiOnly && !NetworkMonitor.shared.isWiFi && NetworkMonitor.shared.isConnected {
            pending[id] = desiredManual[id] ?? false
            states[id] = .notDownloaded
        } else {
            states[id] = .failed(Self.failureMessage(for: error))
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            let handler = AppDelegate.backgroundCompletionHandler
            AppDelegate.backgroundCompletionHandler = nil
            handler?()
        }
    }
}
