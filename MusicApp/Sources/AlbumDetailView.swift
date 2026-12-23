import SwiftUI
import UIKit

struct AlbumDetailView: View {
    let collection: AlbumSummary
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var detail: AlbumDetailResponse?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var artworkColor: Color?
    @State private var pickerTrack: AlbumTrack?
    @State private var albumResultStatuses: [Int: String] = [:]
    @State private var downloadFeedback: String?
    @State private var isEnqueueing = false

    private var albumInfo: AlbumSummary {
        detail?.album ?? collection
    }

    private var tracks: [AlbumTrack] {
        detail?.tracks ?? []
    }

    private var subtitleText: String {
        var parts: [String] = []
        if let artist = albumInfo.artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty {
            parts.append(artist)
        }
        if let year = albumInfo.year?.trimmingCharacters(in: .whitespacesAndNewlines), !year.isEmpty {
            parts.append(year)
        }
        let count = tracks.isEmpty ? (albumInfo.track_count ?? 0) : tracks.count
        if count > 0 {
            parts.append(count == 1 ? "1 tema" : "\(count) temas")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        ZStack {
            SpotifyDetailBackground(color: artworkColor)

            List {
                heroSection
                tracksSection
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await loadAlbumAndPoll()
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: collection.collection_id) {
            await loadAlbumAndPoll()
        }
        .sheet(item: $pickerTrack) { track in
            AlbumCandidatePickerSheet(track: track, albumTitle: albumInfo.name) { videoID in
                downloadSingle(track: track, videoID: videoID)
            }
        }
    }

    // MARK: - Encabezado

    @ViewBuilder
    private var heroSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            DetailHeroHeader(title: albumInfo.name, subtitle: subtitleText) {
                RemoteArtworkHero(urlString: albumInfo.artwork_url, size: 230) { color in
                    artworkColor = color
                }
            } actions: {
                actionsRow
            }

            if let errorMessage = errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Reintentar") {
                        Task { await loadAlbumAndPoll() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .buttonStyle(.plain)
                }
            }

            if let detail = detail, detail.matching.done == false {
                matchingBanner(detail)
            }

            if let reviewSummaryText = reviewSummaryText {
                Text("Para revisar: \(reviewSummaryText)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.orange)
            }

            if let downloadFeedback = downloadFeedback {
                Text(downloadFeedback)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 12, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var actionsRow: some View {
        HStack(spacing: 18) {
            Button {
                handleHeaderDownload()
            } label: {
                headerDownloadIcon
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(tracks.isEmpty || isEnqueueing)
            .accessibilityLabel("Descargar álbum")

            Menu {
                albumMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Opciones del álbum")

            Spacer(minLength: 8)

            DetailShufflePlayButtons(
                player: player,
                canPlay: !playableTracks.isEmpty,
                onShuffle: {
                    guard !playableTracks.isEmpty else { return }
                    player.playShuffled(
                        tracks: playableTracks,
                        configuration: configuration,
                        title: albumInfo.name
                    )
                },
                onPlay: {
                    guard !playableTracks.isEmpty else { return }
                    player.play(
                        tracks: playableTracks,
                        startAt: 0,
                        configuration: configuration,
                        title: albumInfo.name
                    )
                }
            )
        }
    }

    @ViewBuilder
    private var headerDownloadIcon: some View {
        if isEnqueueing {
            ProgressView()
                .tint(Color.appAccent)
        } else if allTracksDownloadedToPhone {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.appAccent)
        } else {
            Image(systemName: "arrow.down.circle")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    @ViewBuilder
    private var albumMenuItems: some View {
        if !playableTracks.isEmpty {
            Button {
                downloadAllToPhone()
            } label: {
                Label("Descargar todo al iPhone", systemImage: "arrow.down.to.line")
            }
            .disabled(isEnqueueing || !network.isConnected)
        }

        Button(role: .destructive) {
            deleteAlbumDownloads()
        } label: {
            Label("Quitar descargas del álbum", systemImage: "trash")
        }
        .disabled(!hasAnyPhoneDownload)

        Divider()

        Button {
            Task { await loadAlbumAndPoll() }
        } label: {
            Label("Actualizar", systemImage: "arrow.clockwise")
        }
    }

    private func matchingBanner(_ detail: AlbumDetailResponse) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .tint(Color.appAccent)
            Text("Buscando fuentes… \(detail.matching.ready ?? 0)/\(detail.matching.total ?? 0)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var reviewSummaryText: String? {
        let dudosos = tracks.filter { $0.state == "dudoso" }.count
        let noEncontrados = tracks.filter { $0.state == "no_encontrado" }.count
        var parts: [String] = []
        if dudosos > 0 {
            parts.append(dudosos == 1 ? "1 dudoso" : "\(dudosos) dudosos")
        }
        if noEncontrados > 0 {
            parts.append(noEncontrados == 1 ? "1 no encontrado" : "\(noEncontrados) no encontrados")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Lista de temas

    @ViewBuilder
    private var tracksSection: some View {
        if isLoading && detail == nil {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Color.appAccent)
                Text("Cargando álbum…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        } else if let detail = detail {
            if detail.tracks.isEmpty {
                Text("Este álbum no tiene temas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(Array(detail.tracks.enumerated()), id: \.element.id) { index, track in
                    trackRow(track, index: index)
                        .listRowBackground(Color.clear)
                }

                Text(detail.tracks.count == 1 ? "1 tema" : "\(detail.tracks.count) temas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
            }
        } else if errorMessage == nil {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Color.appAccent)
                Text("Cargando álbum…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    private func trackRow(_ track: AlbumTrack, index: Int) -> AlbumTrackRow {
        let active = activeRequest(for: track)
        let local = localTrack(for: track)
        let videoID = active?.videoID ?? track.chosen
        let showStatus = local != nil
            || active != nil
            || (track.state == "encontrado" && videoID != nil)
        let rowStatus = showStatus ? status(for: track) : nil
        let canPlay: Bool = {
            guard let local = local else { return false }
            return downloads.isDownloaded(local.id) || network.isConnected
        }()

        return AlbumTrackRow(
            index: index,
            track: track,
            localTrack: local,
            status: rowStatus,
            hasActiveRequest: active != nil,
            resultStatus: albumResultStatuses[track.track_id],
            isWorking: isEnqueueing,
            canPlay: canPlay,
            onPlay: { play(track) },
            onAction: { handleDownloadAction(for: track) },
            onPick: { pickerTrack = track }
        )
    }

    // MARK: - Estado y resolución local

    private func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private func activeRequest(for track: AlbumTrack) -> YouTubeRequest? {
        if let chosen = track.chosen, let request = youTubeDownloads.request(for: chosen) {
            return request
        }
        return youTubeDownloads.requests.values.first { request in
            request.albumCollectionID == collection.collection_id
                && request.albumTrackID == track.track_id
        }
    }

    private func localTrack(for track: AlbumTrack) -> Track? {
        if let trackID = track.library_track_id, !trackID.isEmpty {
            if let found = catalog.track(id: trackID) {
                return found
            }
            // La biblioteca local puede no haberse sincronizado todavía, pero
            // el álbum ya dice que el tema está en la PC con ese ID.
            return makeLibraryTrack(for: track, id: trackID)
        }
        if let chosen = track.chosen, let found = catalog.track(id: chosen) {
            return found
        }
        if let request = activeRequest(for: track) {
            if let trackID = request.trackID, let found = catalog.track(id: trackID) {
                return found
            }
            if let found = catalog.track(id: request.videoID) {
                return found
            }
        }

        let wantedTitle = normalize(track.title)
        if !wantedTitle.isEmpty {
            let wantedArtist = normalize(track.artist ?? albumInfo.artist ?? "")
            if let found = catalog.tracks.first(where: { candidate in
                guard normalize(candidate.title) == wantedTitle else { return false }
                if wantedArtist.isEmpty { return true }
                return normalize(candidate.displayArtist) == wantedArtist
            }) ?? catalog.tracks.first(where: { normalize($0.title) == wantedTitle }) {
                return found
            }
        }

        if let request = activeRequest(for: track),
           let trackID = request.trackID,
           !trackID.isEmpty {
            return makeLibraryTrack(for: track, id: trackID)
        }
        return nil
    }

    private func makeLibraryTrack(for track: AlbumTrack, id: String) -> Track {
        Track(
            id: id,
            title: track.title,
            artist: track.artist ?? albumInfo.artist,
            album: albumInfo.name,
            genre: albumInfo.genre,
            track_number: track.track_number,
            disc_number: track.disc_number,
            duration_seconds: track.durationSeconds,
            size_bytes: nil,
            added_at: nil,
            favorite: nil,
            has_cover: nil,
            has_lyrics: nil,
            etag: nil,
            revision: nil
        )
    }

    private func play(_ track: AlbumTrack) {
        let queue = playableTracks
        guard let target = localTrack(for: track),
              let startIndex = queue.firstIndex(where: { $0.id == target.id }) else {
            return
        }
        player.play(
            tracks: queue,
            startAt: startIndex,
            configuration: configuration,
            title: albumInfo.name
        )
    }

    private func makeSearchItem(for track: AlbumTrack, videoID: String) -> SearchItem {
        let candidate = track.candidates?.first { $0.video_id == videoID }
        let durationSeconds = candidate?.duration_seconds.map { Double($0) } ?? track.durationSeconds
        return SearchItem(
            video_id: videoID,
            title: candidate?.title ?? track.title,
            channel: candidate?.channel ?? track.artist ?? albumInfo.artist,
            duration_seconds: durationSeconds,
            thumbnail_url: candidate?.thumbnail_url,
            in_library: track.in_library,
            queued: false,
            track_id: track.library_track_id
        )
    }

    private func status(for track: AlbumTrack) -> TrackDownloadStatus {
        let local = localTrack(for: track)
        let active = activeRequest(for: track)

        if let local = local {
            let base = DownloadStatusResolver.status(for: local)
            if base == .both {
                return .both
            }
            if let active = active {
                if active.phase == .error {
                    return .error(active.errorMessage ?? "No se pudo descargar.")
                }
                if active.phase == .queued || active.phase == .downloading {
                    let progress = active.phase == .downloading
                        ? DownloadStatusResolver.progressValue(active.progress)
                        : nil
                    return .inProgress(progress: progress)
                }
                if active.phase == .awaitingDevice {
                    let targetID = active.trackID ?? active.videoID
                    switch downloads.state(for: targetID) {
                    case .downloaded:
                        return .both
                    case .downloading(let progress):
                        return .inProgress(progress: DownloadStatusResolver.progressValue(progress))
                    case .pending:
                        return .pending
                    case .failed(let message):
                        return .error(message)
                    case .notDownloaded:
                        return .pending
                    }
                }
            }
            return base
        }

        if let videoID = active?.videoID ?? track.chosen, !videoID.isEmpty {
            let item = makeSearchItem(for: track, videoID: videoID)
            return DownloadStatusResolver.status(for: item, libraryTrack: nil)
        }

        return .notInLibrary
    }

    private var isAlbumInLibrary: Bool {
        guard !tracks.isEmpty else { return false }
        return tracks.allSatisfy { track in
            track.in_library == true
                || track.state == "en_biblioteca"
                || localTrack(for: track) != nil
        }
    }

    private var playableTracks: [Track] {
        var seen = Set<String>()
        var result: [Track] = []
        for track in tracks {
            guard let local = localTrack(for: track) else { continue }
            if seen.insert(local.id).inserted {
                result.append(local)
            }
        }
        return result
    }

    private var allTracksDownloadedToPhone: Bool {
        guard !tracks.isEmpty else { return false }
        return tracks.allSatisfy { track in
            guard let local = localTrack(for: track) else { return false }
            return downloads.isDownloaded(local.id)
        }
    }

    private var hasAnyPhoneDownload: Bool {
        playableTracks.contains { downloads.isDownloaded($0.id) }
    }

    // MARK: - Acciones de descarga

    private func handleHeaderDownload() {
        // Baja el álbum completo: lo que ya está en la PC pasa al iPhone y lo
        // que todavía falta se encola en la PC (que después lo pasa solo).
        downloadAllToPhone()
        if !isAlbumInLibrary {
            downloadMissing()
        }
    }

    private func downloadAllToPhone() {
        for track in playableTracks where !downloads.isDownloaded(track.id) {
            downloads.startDownload(track: track, manual: true)
        }
    }

    private func deleteAlbumDownloads() {
        let ids = playableTracks.map { $0.id }
        downloads.deleteDownloads(for: ids)
    }

    private func handleDownloadAction(for track: AlbumTrack) {
        let local = localTrack(for: track)
        let active = activeRequest(for: track)
        let videoID = active?.videoID ?? track.chosen
        let currentStatus = status(for: track)

        switch currentStatus {
        case .both:
            return
        case .notInLibrary:
            if let videoID = videoID, !videoID.isEmpty {
                downloadSingle(track: track, videoID: videoID)
            } else if !(track.candidates ?? []).isEmpty {
                pickerTrack = track
            }
        case .inLibraryOnly:
            if let local = local {
                downloads.startDownload(track: local, manual: true)
            } else {
                youTubeDownloads.notifyLibraryChanged()
            }
        case .inProgress:
            let targetID = local?.id ?? active?.trackID
            if let targetID = targetID {
                switch downloads.state(for: targetID) {
                case .downloading, .pending:
                    downloads.cancelDownload(trackID: targetID)
                    if let active = active, active.phase == .awaitingDevice {
                        youTubeDownloads.cancel(videoID: active.videoID)
                    }
                    return
                default:
                    break
                }
            }
            if let active = active,
               active.phase == .queued || active.phase == .downloading {
                youTubeDownloads.cancel(videoID: active.videoID)
                return
            }
            if let videoID = videoID, !videoID.isEmpty {
                let item = makeSearchItem(for: track, videoID: videoID)
                DownloadStatusAction.perform(for: item, libraryTrack: local, status: currentStatus)
            }
        case .pending:
            if let active = active, active.phase == .awaitingDevice {
                youTubeDownloads.resumeDeviceTransfer(videoID: active.videoID)
            } else if let local = local {
                downloads.startDownload(track: local, manual: true)
            }
        case .error:
            if let active = active {
                if active.phase == .error {
                    youTubeDownloads.retry(videoID: active.videoID)
                } else if let local = local {
                    downloads.startDownload(track: local, manual: true)
                } else {
                    youTubeDownloads.retry(videoID: active.videoID)
                }
            } else if let local = local {
                downloads.startDownload(track: local, manual: true)
            }
        }
    }

    private func downloadMissing() {
        guard !isEnqueueing else { return }
        guard network.isConnected else {
            downloadFeedback = "Sin conexión con la PC. No se puede encolar la descarga."
            return
        }
        isEnqueueing = true
        downloadFeedback = nil
        Task {
            do {
                let response = try await APIClient(configuration: configuration)
                    .downloadAlbumMissing(collectionID: collection.collection_id)
                await MainActor.run {
                    isEnqueueing = false
                    applyDownloadResults(response.results)
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isEnqueueing = false
                    downloadFeedback = message
                }
            }
        }
    }

    private func downloadSingle(track: AlbumTrack, videoID: String) {
        guard !isEnqueueing else { return }
        guard network.isConnected else {
            downloadFeedback = "Sin conexión con la PC. No se puede encolar la descarga."
            return
        }
        isEnqueueing = true
        downloadFeedback = nil
        Task {
            do {
                let response = try await APIClient(configuration: configuration)
                    .downloadAlbumSelection(
                        collectionID: collection.collection_id,
                        tracks: [(trackID: track.track_id, videoID: videoID)]
                    )
                await MainActor.run {
                    isEnqueueing = false
                    applyDownloadResults(response.results, explicitVideos: [track.track_id: videoID])
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isEnqueueing = false
                    downloadFeedback = message
                }
            }
        }
    }

    private func applyDownloadResults(
        _ results: [AlbumDownloadResult],
        explicitVideos: [Int: String] = [:]
    ) {
        var statuses = albumResultStatuses
        for result in results {
            statuses[result.track_id] = result.status
            if result.status == "queued" || result.status == "already_queued" {
                guard let track = tracks.first(where: { $0.track_id == result.track_id }) else {
                    continue
                }
                if let videoID = result.video_id
                    ?? explicitVideos[track.track_id]
                    ?? track.chosen {
                    registerQueued(track: track, videoID: videoID)
                }
            } else if result.status == "already_in_library" {
                youTubeDownloads.notifyLibraryChanged()
            }
        }
        albumResultStatuses = statuses
        downloadFeedback = summary(for: results)
    }

    private func registerQueued(track: AlbumTrack, videoID: String) {
        let candidate = track.candidates?.first { $0.video_id == videoID }
        let durationSeconds = candidate?.duration_seconds.map { Double($0) } ?? track.durationSeconds
        youTubeDownloads.registerAlbumQueued(
            videoID: videoID,
            title: candidate?.title ?? track.title,
            channel: candidate?.channel ?? track.artist ?? albumInfo.artist,
            thumbnailURL: candidate?.thumbnail_url,
            durationSeconds: durationSeconds,
            collectionID: collection.collection_id,
            trackID: track.track_id,
            libraryTrackID: track.library_track_id
        )
    }

    private func summary(for results: [AlbumDownloadResult]) -> String {
        guard !results.isEmpty else { return "No se encoló ningún tema." }
        let queued = results.filter { $0.status == "queued" || $0.status == "already_queued" }.count
        let inLibrary = results.filter { $0.status == "already_in_library" }.count
        let pending = results.filter { $0.status == "pending" }.count
        let review = results.filter { $0.status == "needs_review" }.count
        let noCandidate = results.filter { $0.status == "no_candidate" }.count
        let invalid = results.filter { $0.status == "invalid" }.count

        var parts: [String] = []
        if queued > 0 {
            parts.append(queued == 1 ? "1 tema en cola" : "\(queued) temas en cola")
        }
        if inLibrary > 0 {
            parts.append(inLibrary == 1 ? "1 ya estaba en tu biblioteca" : "\(inLibrary) ya estaban en tu biblioteca")
        }
        if pending > 0 {
            parts.append(pending == 1 ? "1 pendiente" : "\(pending) pendientes")
        }
        if review > 0 {
            parts.append(review == 1 ? "1 dudoso para revisar" : "\(review) dudosos para revisar")
        }
        if noCandidate > 0 {
            parts.append(noCandidate == 1 ? "1 no encontrado" : "\(noCandidate) no encontrados")
        }
        if invalid > 0 {
            parts.append(invalid == 1 ? "1 inválido" : "\(invalid) inválidos")
        }
        return parts.isEmpty ? "No se encoló ningún tema." : parts.joined(separator: " · ")
    }

    // MARK: - Carga del detalle

    private func loadAlbumAndPoll() async {
        let client = APIClient(configuration: configuration)
        if detail == nil {
            await MainActor.run { isLoading = true }
        }
        await MainActor.run { errorMessage = nil }

        do {
            var response = try await client.fetchAlbum(collectionID: collection.collection_id)
            if Task.isCancelled { return }
            await MainActor.run {
                detail = response
                isLoading = false
            }

            while response.matching.done == false && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { return }
                response = try await client.fetchAlbum(collectionID: collection.collection_id)
                if Task.isCancelled { return }
                await MainActor.run {
                    detail = response
                    isLoading = false
                }
            }
        } catch is CancellationError {
            await MainActor.run {
                if detail == nil {
                    isLoading = false
                }
            }
        } catch {
            if Task.isCancelled { return }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                isLoading = false
                errorMessage = message
            }
        }
    }
}

private struct AlbumTrackRow: View {
    let index: Int
    let track: AlbumTrack
    let localTrack: Track?
    let status: TrackDownloadStatus?
    let hasActiveRequest: Bool
    let resultStatus: String?
    let isWorking: Bool
    let canPlay: Bool
    let onPlay: () -> Void
    let onAction: () -> Void
    let onPick: () -> Void

    private var stateLabel: (text: String, color: Color)? {
        switch track.state {
        case "buscando":
            return ("Buscando fuente…", .secondary)
        case "dudoso":
            return ("Dudoso", .orange)
        case "no_encontrado":
            return ("No encontrado", Color.appError)
        default:
            return nil
        }
    }

    private var resultLabel: (text: String, color: Color)? {
        guard let resultStatus = resultStatus else { return nil }
        switch resultStatus {
        case "queued":
            return ("En cola", Color.appAccent)
        case "already_queued":
            return ("Ya en cola", Color.appAccent)
        case "already_in_library":
            return ("En biblioteca", .secondary)
        case "pending":
            return ("Pendiente", .secondary)
        case "needs_review":
            return ("Necesita elegir fuente", .orange)
        case "no_candidate":
            return ("Sin resultado", Color.appError)
        case "invalid":
            return ("Inválido", Color.appError)
        default:
            return nil
        }
    }

    private var canPickCandidate: Bool {
        localTrack == nil
            && !hasActiveRequest
            && (track.state == "dudoso" || track.state == "no_encontrado")
            && !(track.candidates ?? []).isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 10) {
                    Text("\(track.track_number ?? index + 1)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 22, alignment: .trailing)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.body)
                            .foregroundStyle(.white)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text(track.displayArtist)
                            if let duration = track.durationSeconds {
                                Text("·")
                                Text(duration.formattedDuration)
                                    .monospacedDigit()
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                        badges
                    }

                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .accessibilityLabel("Reproducir \(track.title)")

            trailingControl
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var badges: some View {
        let state = stateLabel
        let result = resultLabel
        if state != nil || result != nil {
            HStack(spacing: 6) {
                if let state = state {
                    badge(state.text, color: state.color)
                }
                if let result = result, result.text != state?.text {
                    badge(result.text, color: result.color)
                }
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(color.opacity(0.16))
            )
    }

    @ViewBuilder
    private var trailingControl: some View {
        if track.state == "buscando" && status == nil {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(Color.appAccent)
                .frame(minWidth: 32, minHeight: 44)
        } else if let status = status {
            DownloadStatusControl(status: status, showLabel: false) {
                onAction()
            }
            .disabled(isWorking)
        } else if canPickCandidate {
            Button {
                onPick()
            } label: {
                Text("Elegir")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .accessibilityLabel("Elegir fuente para \(track.title)")
        }
    }
}

private struct AlbumCandidatePickerSheet: View {
    let track: AlbumTrack
    let albumTitle: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedVideoID: String?

    init(track: AlbumTrack, albumTitle: String, onSelect: @escaping (String) -> Void) {
        self.track = track
        self.albumTitle = albumTitle
        self.onSelect = onSelect
        _selectedVideoID = State(
            initialValue: track.chosen ?? track.candidates?.first?.video_id
        )
    }

    private var candidates: [AlbumCandidate] {
        track.candidates ?? []
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()

                List {
                    Section {
                        if candidates.isEmpty {
                            Text("No hay fuentes candidatas para este tema.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                        } else {
                            ForEach(candidates) { candidate in
                                candidateRow(candidate)
                                    .listRowBackground(Color.clear)
                            }
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .textCase(nil)
                            Text(albumTitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textCase(nil)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Elegir fuente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Descargar") {
                        guard let videoID = selectedVideoID else { return }
                        dismiss()
                        onSelect(videoID)
                    }
                    .disabled(selectedVideoID == nil)
                }
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
    }

    private func candidateRow(_ candidate: AlbumCandidate) -> some View {
        let isSelected = selectedVideoID == candidate.video_id
        return Button {
            selectedVideoID = candidate.video_id
        } label: {
            HStack(spacing: 12) {
                candidateThumbnail(candidate)

                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.title)
                        .font(.body)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(candidate.channel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                             ? (candidate.channel ?? "YouTube")
                             : "YouTube")
                        if let duration = candidate.duration_seconds {
                            Text("·")
                            Text(Double(duration).formattedDuration)
                                .monospacedDigit()
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.appAccent : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func candidateThumbnail(_ candidate: AlbumCandidate) -> some View {
        if let raw = candidate.thumbnail_url, let url = URL(string: raw) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    placeholder
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white.opacity(0.08))
            Image(systemName: "music.note")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 48, height: 48)
    }
}
