import Foundation
import Combine

/// Estado local de un pedido hecho desde el iPhone para que la PC descargue
/// un tema de YouTube. Se guarda únicamente en este dispositivo y nunca se
/// envía una lista destino a la PC.
struct YouTubeRequest: Codable, Identifiable, Equatable {
    enum Phase: String, Codable {
        case queued
        case downloading
        case awaitingDevice
        case error
    }

    var videoID: String
    var title: String
    var channel: String?
    var thumbnailURL: String?
    var durationSeconds: Double?
    var phase: Phase
    var progress: Double?
    var trackID: String?
    var errorMessage: String?
    var createdAt: Date
    var albumCollectionID: Int? = nil
    var albumTrackID: Int? = nil

    var id: String { videoID }

    func makeTrack() -> Track {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanChannel = channel?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Track(
            id: trackID ?? videoID,
            title: cleanTitle.isEmpty ? videoID : cleanTitle,
            artist: (cleanChannel?.isEmpty ?? true) ? nil : cleanChannel,
            album: nil,
            genre: nil,
            track_number: nil,
            disc_number: nil,
            duration_seconds: durationSeconds,
            size_bytes: nil,
            added_at: nil,
            favorite: nil,
            has_cover: nil,
            has_lyrics: nil,
            etag: nil,
            revision: nil
        )
    }
}

/// Coordina la cola de descargas de YouTube en la PC (`/api/v1/downloads`) y
/// el pasaje automático al iPhone usando `DownloadsManager`.
///
/// Los pedidos hechos desde el iPhone se persisten en el dispositivo. Al abrir
/// la app, o al volver la red/Wi-Fi, se retoman: se consulta la cola de la PC,
/// y cuando el tema está en la PC se descarga el audio al iPhone respetando
/// "Solo Wi-Fi".
final class YouTubeDownloadsManager: ObservableObject {
    static let shared = YouTubeDownloadsManager()

    @Published private(set) var requests: [String: YouTubeRequest] = [:]
    @Published private(set) var syncRequestToken = 0
    @Published var autoPassToIPhone: Bool = false {
        didSet {
            guard oldValue != autoPassToIPhone else { return }
            UserDefaults.standard.set(autoPassToIPhone, forKey: Self.autoPassKey)
            if autoPassToIPhone {
                resumeAwaitingDeviceTransfers()
            }
            schedulePollingIfNeeded()
        }
    }

    private static let autoPassKey = "downloads.autoPassToIPhone"

    private var configuration: ServerConfiguration?
    private var youtubeEnabled = false
    private var albumsEnabled = false
    private var queueEnabled: Bool { youtubeEnabled || albumsEnabled }
    private var pollTimer: Timer?
    private var refreshInFlight = false
    private var enqueueInFlight: Set<String> = []
    private let fileURL: URL

    private init() {
        let storedAutoPass = (UserDefaults.standard.object(forKey: Self.autoPassKey) as? Bool) ?? false
        _autoPassToIPhone = Published(initialValue: storedAutoPass)

        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent("YouTubeRequests", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("requests.json")
        loadRequests()
        NetworkMonitor.shared.addPathChangeHandler { [weak self] in
            self?.networkDidChange()
        }
    }

    // MARK: - Configuración

    func configure(_ configuration: ServerConfiguration, youtubeEnabled: Bool, albumsEnabled: Bool = false) {
        self.configuration = configuration
        self.youtubeEnabled = youtubeEnabled
        self.albumsEnabled = albumsEnabled
        if queueEnabled {
            resumePendingWork()
        } else {
            stopPolling()
        }
    }

    func setYouTubeEnabled(_ enabled: Bool) {
        guard youtubeEnabled != enabled else { return }
        youtubeEnabled = enabled
        if queueEnabled {
            resumePendingWork()
        } else {
            stopPolling()
        }
    }

    func setAlbumsEnabled(_ enabled: Bool) {
        guard albumsEnabled != enabled else { return }
        albumsEnabled = enabled
        if queueEnabled {
            resumePendingWork()
        } else {
            stopPolling()
        }
    }

    func resume() {
        guard queueEnabled else { return }
        resumePendingWork()
    }

    func notifyLibraryChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.syncRequestToken += 1
        }
    }

    func request(for videoID: String) -> YouTubeRequest? {
        requests[videoID]
    }

    // MARK: - Persistencia

    private func loadRequests() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: YouTubeRequest].self, from: data) else {
            return
        }
        requests = decoded
    }

    private func persistRequests() {
        do {
            let data = try JSONEncoder().encode(requests)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Se conserva la cola en memoria aunque falle la escritura.
        }
    }

    // MARK: - Acciones desde la búsqueda

    func enqueue(item: SearchItem) {
        guard youtubeEnabled, configuration != nil else { return }
        if let existing = requests[item.video_id] {
            if existing.phase == .error {
                retry(videoID: item.video_id)
            }
            return
        }

        let request = YouTubeRequest(
            videoID: item.video_id,
            title: item.displayTitle,
            channel: item.displayChannel,
            thumbnailURL: item.thumbnail_url,
            durationSeconds: item.duration_seconds,
            phase: .queued,
            progress: nil,
            trackID: nil,
            errorMessage: nil,
            createdAt: Date(),
            albumCollectionID: nil,
            albumTrackID: nil
        )
        requests[item.video_id] = request
        persistRequests()
        schedulePollingIfNeeded()
        sendEnqueue(videoID: item.video_id)
    }

    /// Registra un tema de álbum que la PC ya encoló con
    /// `POST /api/v1/albums/{collection_id}/downloads`. A partir de acá sigue
    /// el mismo sondeo de la cola y el pasaje automático al iPhone que un
    /// pedido de YouTube.
    func registerAlbumQueued(
        videoID: String,
        title: String,
        channel: String?,
        thumbnailURL: String?,
        durationSeconds: Double?,
        collectionID: Int,
        trackID: Int,
        libraryTrackID: String? = nil
    ) {
        guard queueEnabled, configuration != nil else { return }
        if DownloadsManager.shared.isDownloaded(videoID)
            || (libraryTrackID.map { DownloadsManager.shared.isDownloaded($0) } ?? false) {
            return
        }

        if var existing = requests[videoID] {
            existing.albumCollectionID = collectionID
            existing.albumTrackID = trackID
            if existing.trackID == nil {
                existing.trackID = libraryTrackID
            }
            if existing.phase == .error {
                existing.phase = .queued
                existing.progress = nil
                existing.errorMessage = nil
            }
            requests[videoID] = existing
        } else {
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanChannel = channel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let request = YouTubeRequest(
                videoID: videoID,
                title: cleanTitle.isEmpty ? videoID : cleanTitle,
                channel: (cleanChannel?.isEmpty ?? true) ? nil : cleanChannel,
                thumbnailURL: thumbnailURL,
                durationSeconds: durationSeconds,
                phase: .queued,
                progress: nil,
                trackID: libraryTrackID,
                errorMessage: nil,
                createdAt: Date(),
                albumCollectionID: collectionID,
                albumTrackID: trackID
            )
            requests[videoID] = request
        }
        persistRequests()
        schedulePollingIfNeeded()
        refreshDownloads()
    }

    func retry(videoID: String) {
        guard let request = requests[videoID], queueEnabled, let configuration = configuration else {
            return
        }

        if request.phase == .awaitingDevice {
            forceStartDeviceTransfer(for: request)
            return
        }

        var updated = request
        updated.phase = .queued
        updated.progress = nil
        updated.errorMessage = nil
        requests[videoID] = updated
        persistRequests()
        schedulePollingIfNeeded()

        let client = APIClient(configuration: configuration)
        if request.albumCollectionID != nil, request.albumTrackID != nil {
            Task { [weak self] in
                _ = try? await client.deleteDownloadJob(videoID: videoID)
                await MainActor.run {
                    guard let self = self, let retryRequest = self.requests[videoID] else { return }
                    self.sendAlbumRetry(retryRequest)
                }
            }
            return
        }

        Task { [weak self] in
            _ = try? await client.deleteDownloadJob(videoID: videoID)
            await MainActor.run {
                self?.sendEnqueue(videoID: videoID)
            }
        }
    }

    func resumeDeviceTransfer(videoID: String) {
        guard let request = requests[videoID], request.phase == .awaitingDevice else { return }
        forceStartDeviceTransfer(for: request)
    }

    func cancelRequests(forTrackID trackID: String) {
        let ids = requests.values
            .filter { $0.videoID == trackID || ($0.trackID ?? $0.videoID) == trackID }
            .map { $0.videoID }
        for id in ids {
            cancel(videoID: id)
        }
    }

    func cancel(videoID: String) {
        guard let request = requests.removeValue(forKey: videoID) else {
            cancelServerJob(videoID: videoID)
            return
        }

        let trackID = request.trackID ?? videoID
        switch DownloadsManager.shared.state(for: trackID) {
        case .downloading, .pending:
            DownloadsManager.shared.cancelDownload(trackID: trackID)
        default:
            break
        }

        persistRequests()
        schedulePollingIfNeeded()
        cancelServerJob(videoID: videoID)
    }

    private func cancelServerJob(videoID: String) {
        guard queueEnabled, let configuration = configuration else { return }
        let client = APIClient(configuration: configuration)
        Task {
            _ = try? await client.deleteDownloadJob(videoID: videoID)
        }
    }

    // MARK: - Encolar en la PC

    private func sendEnqueue(videoID: String) {
        guard queueEnabled, let configuration = configuration else { return }
        guard !enqueueInFlight.contains(videoID) else { return }
        enqueueInFlight.insert(videoID)
        let client = APIClient(configuration: configuration)

        Task { [weak self] in
            do {
                let response = try await client.enqueueDownloads(videoIDs: [videoID])
                await MainActor.run {
                    guard let self = self else { return }
                    self.enqueueInFlight.remove(videoID)
                    guard var request = self.requests[videoID] else { return }
                    let status = response.results.first { $0.video_id == videoID }?.status ?? ""
                    switch status {
                    case "queued", "already_queued":
                        if request.phase != .downloading {
                            request.phase = .queued
                            request.progress = nil
                        }
                        request.errorMessage = nil
                    case "already_in_library":
                        request.phase = .awaitingDevice
                        request.progress = nil
                        if request.trackID == nil {
                            request.trackID = self.matchLocalTrack(title: request.title, channel: request.channel)?.id
                        }
                        request.errorMessage = nil
                        self.syncRequestToken += 1
                    default:
                        request.phase = .error
                        request.progress = nil
                        request.errorMessage = "No se pudo encolar la descarga en la PC."
                    }
                    self.requests[videoID] = request
                    self.persistRequests()
                    self.resumeAwaitingDeviceTransfers()
                    self.schedulePollingIfNeeded()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    guard let self = self else { return }
                    self.enqueueInFlight.remove(videoID)
                    guard var request = self.requests[videoID] else { return }
                    request.phase = .error
                    request.progress = nil
                    request.errorMessage = message
                    self.requests[videoID] = request
                    self.persistRequests()
                    self.schedulePollingIfNeeded()
                }
            }
        }
    }

    private func sendAlbumRetry(_ request: YouTubeRequest) {
        guard queueEnabled, let configuration = configuration,
              let collectionID = request.albumCollectionID,
              let trackID = request.albumTrackID else {
            return
        }
        let videoID = request.videoID
        let client = APIClient(configuration: configuration)

        Task { [weak self] in
            do {
                let response = try await client.downloadAlbumSelection(
                    collectionID: collectionID,
                    tracks: [(trackID: trackID, videoID: videoID)]
                )
                await MainActor.run {
                    guard let self = self, var current = self.requests[videoID] else { return }
                    let status = response.results.first { $0.track_id == trackID }?.status ?? ""
                    switch status {
                    case "queued", "already_queued":
                        if current.phase != .downloading {
                            current.phase = .queued
                            current.progress = nil
                        }
                        current.errorMessage = nil
                    case "already_in_library":
                        current.phase = .awaitingDevice
                        current.progress = nil
                        current.errorMessage = nil
                        self.syncRequestToken += 1
                    case "pending":
                        current.phase = .queued
                        current.progress = nil
                        current.errorMessage = "La PC todavía está buscando este tema."
                    case "needs_review":
                        current.phase = .error
                        current.progress = nil
                        current.errorMessage = "Elegí una fuente para este tema."
                    case "no_candidate":
                        current.phase = .error
                        current.progress = nil
                        current.errorMessage = "No se encontró una fuente para este tema."
                    default:
                        current.phase = .error
                        current.progress = nil
                        current.errorMessage = "No se pudo encolar la descarga en la PC."
                    }
                    self.requests[videoID] = current
                    self.persistRequests()
                    self.resumeAwaitingDeviceTransfers()
                    self.schedulePollingIfNeeded()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    guard let self = self, var current = self.requests[videoID] else { return }
                    current.phase = .error
                    current.progress = nil
                    current.errorMessage = message
                    self.requests[videoID] = current
                    self.persistRequests()
                    self.schedulePollingIfNeeded()
                }
            }
        }
    }

    // MARK: - Sondeo de la cola

    private func hasActiveRequests() -> Bool {
        requests.values.contains { request in
            guard request.phase != .error else { return false }
            if request.phase == .awaitingDevice && !autoPassToIPhone {
                return false
            }
            return true
        }
    }

    private func schedulePollingIfNeeded() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.queueEnabled && self.hasActiveRequests() {
                if self.pollTimer == nil {
                    self.pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                        guard let self = self else { return }
                        self.refreshDownloads()
                        self.resumeAwaitingDeviceTransfers()
                    }
                }
            } else {
                self.stopPolling()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func networkDidChange() {
        guard queueEnabled, NetworkMonitor.shared.isConnected else { return }
        resumePendingWork()
    }

    private func resumePendingWork() {
        guard queueEnabled, configuration != nil else { return }
        removeCompletedRequests()
        resumeAwaitingDeviceTransfers()
        schedulePollingIfNeeded()
        if hasActiveRequests() {
            refreshDownloads()
        }
    }

    private func removeCompletedRequests() {
        var changed = false
        for (videoID, request) in requests {
            let trackID = request.trackID ?? videoID
            if DownloadsManager.shared.isDownloaded(trackID) || DownloadsManager.shared.isDownloaded(videoID) {
                requests.removeValue(forKey: videoID)
                changed = true
            }
        }
        if changed {
            persistRequests()
        }
    }

    private func resumeAwaitingDeviceTransfers() {
        guard autoPassToIPhone else { return }
        for videoID in Array(requests.keys) {
            startDeviceTransferIfNeeded(videoID)
        }
    }

    private func startDeviceTransferIfNeeded(_ videoID: String) {
        guard autoPassToIPhone else { return }
        guard var request = requests[videoID], request.phase == .awaitingDevice else { return }
        let trackID = request.trackID ?? videoID
        if DownloadsManager.shared.isDownloaded(trackID) || DownloadsManager.shared.isDownloaded(videoID) {
            requests.removeValue(forKey: videoID)
            persistRequests()
            schedulePollingIfNeeded()
            return
        }

        switch DownloadsManager.shared.state(for: trackID) {
        case .downloading, .pending, .downloaded, .failed:
            return
        case .notDownloaded:
            break
        }

        guard let track = resolveTrack(for: request) else {
            // La PC terminó pero el catálogo local todavía no tiene el tema.
            // El sondeo sigue activo y lo retoma apenas termine la sincronización.
            return
        }
        if request.trackID != track.id {
            request.trackID = track.id
            requests[videoID] = request
            persistRequests()
        }
        if DownloadsManager.shared.isDownloaded(track.id) {
            requests.removeValue(forKey: videoID)
            persistRequests()
            schedulePollingIfNeeded()
            return
        }
        DownloadsManager.shared.startDownload(track: track, manual: true)
    }

    private func resolveTrack(for request: YouTubeRequest) -> Track? {
        if let trackID = request.trackID, let track = LocalCatalog.shared.track(id: trackID) {
            return track
        }
        if let track = LocalCatalog.shared.track(id: request.videoID) {
            return track
        }
        if let track = matchLocalTrack(title: request.title, channel: request.channel) {
            return track
        }
        return nil
    }

    private func matchLocalTrack(title: String, channel: String?) -> Track? {
        let wantedTitle = Self.normalize(title)
        guard !wantedTitle.isEmpty else { return nil }
        let wantedChannel = Self.normalize(channel ?? "")
        let matches = LocalCatalog.shared.tracks.filter { track in
            guard Self.normalize(track.title) == wantedTitle else { return false }
            guard !wantedChannel.isEmpty else { return true }
            return Self.normalize(track.displayArtist) == wantedChannel
        }
        return matches.first
    }

    private static func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private func forceStartDeviceTransfer(for request: YouTubeRequest) {
        let trackID = request.trackID ?? request.videoID
        if DownloadsManager.shared.isDownloaded(trackID) || DownloadsManager.shared.isDownloaded(request.videoID) {
            requests.removeValue(forKey: request.videoID)
            persistRequests()
            schedulePollingIfNeeded()
            return
        }
        guard let track = resolveTrack(for: request) else {
            syncRequestToken += 1
            return
        }
        if track.id != request.trackID {
            var updated = request
            updated.trackID = track.id
            requests[request.videoID] = updated
            persistRequests()
        }
        DownloadsManager.shared.startDownload(track: track, manual: true)
    }

    private func refreshDownloads() {
        guard !refreshInFlight, queueEnabled, NetworkMonitor.shared.isConnected,
              let configuration = configuration, !requests.isEmpty else {
            return
        }
        refreshInFlight = true
        let ids = Array(requests.keys)
        let snapshot = requests
        let catalogIDs = Set(LocalCatalog.shared.tracks.map { $0.id })
        let client = APIClient(configuration: configuration)

        Task { [weak self] in
            do {
                let jobs = try await Self.fetchAllJobs(client: client)
                var fetchedTracks: [String: Track] = [:]
                var missingIDs: [String] = []
                for id in ids {
                    guard let request = snapshot[id] else { continue }
                    guard jobs[id] == nil else { continue }
                    guard request.phase != .awaitingDevice, request.phase != .error else { continue }
                    if !catalogIDs.contains(id) {
                        missingIDs.append(id)
                    }
                }
                for id in missingIDs {
                    if let track = try? await client.fetchTrack(id: id) {
                        fetchedTracks[id] = track
                    }
                }
                await MainActor.run {
                    guard let self = self else { return }
                    self.refreshInFlight = false
                    self.apply(jobs: jobs, fetchedTracks: fetchedTracks, ids: ids)
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.refreshInFlight = false
                }
            }
        }
    }

    private static func fetchAllJobs(client: APIClient) async throws -> [String: DownloadJob] {
        var result: [String: DownloadJob] = [:]
        var offset = 0
        let limit = 100
        while true {
            let page = try await client.fetchDownloads(limit: limit, offset: offset)
            for job in page.items {
                result[job.video_id] = job
            }
            let total = page.count ?? (offset + page.items.count)
            offset += page.items.count
            if page.items.isEmpty || offset >= total || page.items.count < limit {
                break
            }
        }
        return result
    }

    private func apply(jobs: [String: DownloadJob], fetchedTracks: [String: Track], ids: [String]) {
        var changed = false
        var reenqueue: [String] = []

        for id in ids {
            guard var request = requests[id] else { continue }
            let original = request
            let trackID = request.trackID ?? id

            if DownloadsManager.shared.isDownloaded(trackID) || DownloadsManager.shared.isDownloaded(id) {
                requests.removeValue(forKey: id)
                changed = true
                continue
            }

            if let job = jobs[id] {
                let title = (job.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty {
                    request.title = title
                }
                let channel = (job.channel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !channel.isEmpty {
                    request.channel = channel
                }
                request.trackID = job.track_id ?? request.trackID

                switch job.state {
                case "queued":
                    request.phase = .queued
                    request.progress = nil
                    request.errorMessage = nil
                case "downloading":
                    request.phase = .downloading
                    request.progress = job.progress
                    request.errorMessage = nil
                case "done":
                    let newTrackID = job.track_id ?? request.trackID ?? id
                    request.trackID = newTrackID
                    if request.phase != .awaitingDevice {
                        request.phase = .awaitingDevice
                        request.progress = nil
                        syncRequestToken += 1
                    }
                    request.errorMessage = nil
                case "error":
                    request.phase = .error
                    request.progress = nil
                    let errorText = (job.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    request.errorMessage = errorText.isEmpty ? "No se pudo descargar en la PC." : errorText
                case "canceled":
                    requests.removeValue(forKey: id)
                    changed = true
                    continue
                default:
                    break
                }
            } else {
                switch request.phase {
                case .awaitingDevice:
                    request.progress = nil
                    if let track = resolveTrack(for: request), request.trackID != track.id {
                        request.trackID = track.id
                    }
                case .error:
                    request.progress = nil
                case .queued, .downloading:
                    if let track = fetchedTracks[id]
                        ?? LocalCatalog.shared.track(id: id)
                        ?? (request.trackID.flatMap { LocalCatalog.shared.track(id: $0) }) {
                        request.trackID = track.id
                        if request.phase != .awaitingDevice {
                            request.phase = .awaitingDevice
                            syncRequestToken += 1
                        }
                        request.errorMessage = nil
                    } else {
                        request.phase = .queued
                        reenqueue.append(id)
                    }
                }
            }

            if request != original {
                requests[id] = request
                changed = true
            }
        }

        if changed {
            persistRequests()
        }
        resumeAwaitingDeviceTransfers()
        for id in reenqueue {
            if let request = requests[id],
               request.albumCollectionID != nil,
               request.albumTrackID != nil {
                sendAlbumRetry(request)
            } else {
                sendEnqueue(videoID: id)
            }
        }
        schedulePollingIfNeeded()
    }
}
