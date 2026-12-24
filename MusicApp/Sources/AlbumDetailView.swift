import SwiftUI
import UIKit

enum AlbumDetailSource {
    case search(AlbumSummary)
    case library(CatalogCollection, LibraryCollectionKind)
}

struct AlbumDetailView: View {
    @EnvironmentObject private var theme: ThemeStore
    private let source: AlbumDetailSource
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    private let onRefresh: (() async -> Void)?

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

    init(
        collection: AlbumSummary,
        configuration: ServerConfiguration,
        player: AudioPlayerModel
    ) {
        self.source = .search(collection)
        self.configuration = configuration
        self.player = player
        self.onRefresh = nil
    }

    init(
        libraryCollection: CatalogCollection,
        kind: LibraryCollectionKind,
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        onRefresh: (() async -> Void)? = nil
    ) {
        self.source = .library(libraryCollection, kind)
        self.configuration = configuration
        self.player = player
        self.onRefresh = onRefresh
    }

    private var isLibraryMode: Bool {
        if case .library(_, _) = source { return true }
        return false
    }

    private var localKind: LibraryCollectionKind? {
        if case .library(_, let kind) = source { return kind }
        return nil
    }

    private var localSnapshot: CatalogCollection? {
        guard case .library(let collection, let kind) = source else { return nil }
        let grouped: [CatalogCollection]
        switch kind {
        case .album:
            grouped = CatalogGrouping.albums(from: catalog.tracks)
        case .genre:
            grouped = CatalogGrouping.genres(from: catalog.tracks)
        }
        return grouped.first { $0.id == collection.id } ?? collection
    }

    private var localTracks: [Track] {
        localSnapshot?.tracks ?? []
    }

    private var localPlayableTracks: [Track] {
        localTracks.filter { downloads.isDownloaded($0.id) || network.isConnected }
    }

    private var localCoverTrack: Track? {
        localTracks.first { $0.has_cover != false } ?? localTracks.first
    }

    private var searchLoadKey: String {
        if case .search(let collection) = source {
            return "search-\(collection.collection_id)"
        }
        return "library"
    }

    private var localArtworkKey: String {
        guard isLibraryMode else { return "search" }
        let track = localCoverTrack
        return "\(localSnapshot?.id ?? "")|\(localTracks.count)|\(track?.id ?? "none")|\(track?.revision ?? 0)"
    }

    private var albumInfo: AlbumSummary {
        if case .search(let collection) = source {
            return detail?.album ?? collection
        }
        return AlbumSummary(
            collection_id: 0,
            name: localSnapshot?.title ?? "",
            artist: localTracks.first?.displayArtist,
            year: nil,
            track_count: localTracks.count,
            artwork_url: nil,
            genre: localKind == .genre ? localSnapshot?.title : localTracks.first?.genre,
            country: nil
        )
    }

    private var tracks: [AlbumTrack] {
        detail?.tracks ?? []
    }

    private var subtitleText: String {
        if let kind = localKind {
            var parts: [String] = []
            if kind == .album {
                let artist = albumInfo.artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !artist.isEmpty {
                    parts.append(artist)
                }
            }
            let count = localTracks.count
            if count > 0 {
                parts.append(count == 1 ? "1 tema" : "\(count) temas")
            }
            return parts.joined(separator: " · ")
        }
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
                if isLibraryMode {
                    if let onRefresh = onRefresh {
                        await onRefresh()
                    }
                } else {
                    await loadAlbumAndPoll()
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: searchLoadKey) {
            guard !isLibraryMode else { return }
            await loadAlbumAndPoll()
        }
        .task(id: localArtworkKey) {
            guard isLibraryMode else { return }
            await loadLocalArtworkColor()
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
                heroCover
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
                    .foregroundStyle(theme.accent.color)
                    .buttonStyle(.plain)
                }
            }

            if let detail = detail, detail.matching.done == false {
                matchingBanner(detail)
            }

            if let reviewSummaryText = reviewSummaryText {
                Text("Para revisar: \(reviewSummaryText)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.appWarning)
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

    @ViewBuilder
    private var heroCover: some View {
        if let kind = localKind {
            if kind == .genre {
                PlaylistCoverView(
                    tracks: localTracks,
                    configuration: configuration,
                    displaySize: 230,
                    cornerRadius: 12
                )
                .shadow(color: Color.appShadow, radius: 18, y: 10)
            } else if let track = localCoverTrack {
                CoverImage(
                    track: track,
                    pixelSize: 600,
                    displaySize: 230,
                    configuration: configuration
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.appShadow, radius: 18, y: 10)
            } else {
                localCoverPlaceholder
            }
        } else {
            RemoteArtworkHero(urlString: albumInfo.artwork_url, size: 230) { color in
                artworkColor = color
            }
        }
    }

    private var localCoverPlaceholder: some View {
        ZStack {
            Color.appSurface
            Image(systemName: "music.note")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 230, height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Color.appShadow, radius: 18, y: 10)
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
            .disabled(isLibraryMode ? localTracks.isEmpty : (tracks.isEmpty || isEnqueueing))
            .accessibilityLabel(localKind == .genre ? "Descargar género" : "Descargar álbum")

            Menu {
                albumMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(localKind == .genre ? "Opciones del género" : "Opciones del álbum")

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
                .tint(theme.accent.color)
        } else if allTracksDownloadedToPhone {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.appSuccess)
        } else {
            Image(systemName: "arrow.down.circle")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    @ViewBuilder
    private var albumMenuItems: some View {
        if isLibraryMode {
            if !localTracks.isEmpty {
                Button {
                    downloadAllLocalToPhone()
                } label: {
                    Label("Descargar todo al iPhone", systemImage: "arrow.down.to.line")
                }
                .disabled(isEnqueueing || !network.isConnected)
            }

            Button(role: .destructive) {
                deleteLocalDownloads()
            } label: {
                Label(localRemoveDownloadsTitle, systemImage: "trash")
            }
            .disabled(!hasAnyPhoneDownload)

            Divider()

            Button {
                Task {
                    if let onRefresh = onRefresh {
                        await onRefresh()
                    }
                }
            } label: {
                Label("Actualizar", systemImage: "arrow.clockwise")
            }
        } else {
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
    }

    private var localRemoveDownloadsTitle: String {
        localKind == .genre ? "Quitar descargas del género" : "Quitar descargas del álbum"
    }

    private func matchingBanner(_ detail: AlbumDetailResponse) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .tint(theme.accent.color)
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
        if isLibraryMode {
            if localTracks.isEmpty {
                Text(localKind == .genre ? "Este género no tiene temas." : "Este álbum no tiene temas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(Array(localTracks.enumerated()), id: \.element.id) { index, track in
                    localTrackRow(track, index: index)
                        .listRowBackground(Color.clear)
                }

                Text(localTracks.count == 1 ? "1 tema" : "\(localTracks.count) temas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
            }
        } else if isLoading && detail == nil {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(theme.accent.color)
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
                    .tint(theme.accent.color)
                Text("Cargando álbum…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    private func localTrackRow(_ track: Track, index: Int) -> AlbumTrackRow {
        let status = DownloadStatusResolver.status(for: track)
        let canPlay = downloads.isDownloaded(track.id) || network.isConnected
        return AlbumTrackRow(
            index: index,
            trackNumber: nil,
            title: track.title,
            artistText: track.displayArtist,
            durationSeconds: track.duration_seconds,
            stateBadge: nil,
            resultBadge: nil,
            status: status,
            isSearching: false,
            canPlay: canPlay,
            isWorking: false,
            showsPickButton: false,
            menuTrack: track,
            configuration: configuration,
            onPlay: { playLocal(track) },
            onAction: { DownloadStatusAction.perform(for: track, status: status) },
            onPick: {},
            onPlayNext: canPlay ? {
                player.playNext(track, configuration: configuration)
            } : nil,
            onAddToQueue: canPlay ? {
                player.addToQueue(track, configuration: configuration)
            } : nil
        )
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
        let canPick = local == nil
            && active == nil
            && (track.state == "dudoso" || track.state == "no_encontrado")
            && !(track.candidates ?? []).isEmpty
        let resultText = albumResultStatuses[track.track_id]
        let pickerBadge = resultBadge(for: resultText)

        return AlbumTrackRow(
            index: index,
            trackNumber: track.track_number,
            title: track.title,
            artistText: track.displayArtist,
            durationSeconds: track.durationSeconds,
            stateBadge: stateBadge(for: track.state),
            resultBadge: pickerBadge,
            status: rowStatus,
            isSearching: track.state == "buscando" && rowStatus == nil,
            canPlay: canPlay,
            isWorking: isEnqueueing,
            showsPickButton: canPick,
            menuTrack: canPlay ? local : nil,
            configuration: configuration,
            onPlay: { play(track) },
            onAction: { handleDownloadAction(for: track) },
            onPick: { pickerTrack = track },
            onPlayNext: canPlay ? {
                if let local = local {
                    player.playNext(local, configuration: configuration)
                }
            } : nil,
            onAddToQueue: canPlay ? {
                if let local = local {
                    player.addToQueue(local, configuration: configuration)
                }
            } : nil
        )
    }

    private func stateBadge(for state: String) -> AlbumTrackBadge? {
        switch state {
        case "buscando":
            return AlbumTrackBadge(text: "Buscando fuente…", color: .secondary)
        case "dudoso":
            return AlbumTrackBadge(text: "Dudoso", color: Color.appWarning)
        case "no_encontrado":
            return AlbumTrackBadge(text: "No encontrado", color: Color.appError)
        default:
            return nil
        }
    }

    private func resultBadge(for resultStatus: String?) -> AlbumTrackBadge? {
        guard let resultStatus = resultStatus else { return nil }
        switch resultStatus {
        case "queued":
            return AlbumTrackBadge(text: "En cola", color: theme.accent.color)
        case "already_queued":
            return AlbumTrackBadge(text: "Ya en cola", color: theme.accent.color)
        case "already_in_library":
            return AlbumTrackBadge(text: "En biblioteca", color: .secondary)
        case "pending":
            return AlbumTrackBadge(text: "Pendiente", color: .secondary)
        case "needs_review":
            return AlbumTrackBadge(text: "Necesita elegir fuente", color: Color.appWarning)
        case "no_candidate":
            return AlbumTrackBadge(text: "Sin resultado", color: Color.appError)
        case "invalid":
            return AlbumTrackBadge(text: "Inválido", color: Color.appError)
        default:
            return nil
        }
    }

    // MARK: - Estado y resolución local

    private func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private var searchCollectionID: Int {
        if case .search(let collection) = source {
            return collection.collection_id
        }
        return 0
    }

    private func activeRequest(for track: AlbumTrack) -> YouTubeRequest? {
        if let chosen = track.chosen, let request = youTubeDownloads.request(for: chosen) {
            return request
        }
        return youTubeDownloads.requests.values.first { request in
            request.albumCollectionID == searchCollectionID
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

    private func playLocal(_ track: Track) {
        let queue = playableTracks
        guard let startIndex = queue.firstIndex(where: { $0.id == track.id }) else { return }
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
        if isLibraryMode {
            return localPlayableTracks
        }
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
        if isLibraryMode {
            guard !localTracks.isEmpty else { return false }
            return localTracks.allSatisfy { downloads.isDownloaded($0.id) }
        }
        guard !tracks.isEmpty else { return false }
        return tracks.allSatisfy { track in
            guard let local = localTrack(for: track) else { return false }
            return downloads.isDownloaded(local.id)
        }
    }

    private var hasAnyPhoneDownload: Bool {
        if isLibraryMode {
            return localTracks.contains { downloads.isDownloaded($0.id) }
        }
        return playableTracks.contains { downloads.isDownloaded($0.id) }
    }

    // MARK: - Acciones de descarga

    private func handleHeaderDownload() {
        if isLibraryMode {
            downloadAllLocalToPhone()
            return
        }
        // Baja el álbum completo: lo que ya está en la PC pasa al iPhone y lo
        // que todavía falta se encola en la PC (que después lo pasa solo).
        downloadAllToPhone()
        if !isAlbumInLibrary {
            downloadMissing()
        }
    }

    private func downloadAllLocalToPhone() {
        for track in localTracks where !downloads.isDownloaded(track.id) {
            downloads.startDownload(track: track, manual: true)
        }
    }

    private func deleteLocalDownloads() {
        downloads.deleteDownloads(for: localTracks.map { $0.id })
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
                    .downloadAlbumMissing(collectionID: searchCollectionID)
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
                        collectionID: searchCollectionID,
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
            collectionID: searchCollectionID,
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
            var response = try await client.fetchAlbum(collectionID: searchCollectionID)
            if Task.isCancelled { return }
            await MainActor.run {
                detail = response
                isLoading = false
            }

            while response.matching.done == false && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { return }
                response = try await client.fetchAlbum(collectionID: searchCollectionID)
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
@MainActor
    private func loadLocalArtworkColor() async {
        guard let track = localCoverTrack else {
            artworkColor = nil
            return
        }
        let color = await CoverCache.shared.averageColor(
            for: track,
            size: 600,
            configuration: configuration
        )
        guard !Task.isCancelled else { return }
        artworkColor = color
    }
}

private struct AlbumTrackBadge {
    let text: String
    let color: Color
}

private struct AlbumTrackRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let index: Int
    let trackNumber: Int?
    let title: String
    let artistText: String
    let durationSeconds: Double?
    let stateBadge: AlbumTrackBadge?
    let resultBadge: AlbumTrackBadge?
    let status: TrackDownloadStatus?
    let isSearching: Bool
    let canPlay: Bool
    let isWorking: Bool
    let showsPickButton: Bool
    let menuTrack: Track?
    let configuration: ServerConfiguration
    let onPlay: () -> Void
    let onAction: () -> Void
    let onPick: () -> Void
    let onPlayNext: (() -> Void)?
    let onAddToQueue: (() -> Void)?

    @ObservedObject private var taste = TasteStore.shared
    @State private var showAddToList = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 10) {
                    Text("\(trackNumber ?? index + 1)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 22, alignment: .trailing)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.body)
                            .foregroundStyle(.white)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text(artistText)
                            if let duration = durationSeconds {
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
            .accessibilityLabel("Reproducir \(title)")

            trailingControl

            if let menuTrack = menuTrack {
                Menu {
                    Button {
                        taste.toggleLike(menuTrack)
                    } label: {
                        Label(
                            taste.isLiked(menuTrack.id) ? "Quitar de Me gusta" : "Me gusta",
                            systemImage: taste.isLiked(menuTrack.id) ? "heart.fill" : "heart"
                        )
                    }
                    Divider()
                    if let onPlayNext = onPlayNext {
                        Button(action: onPlayNext) {
                            Label("Reproducir a continuación", systemImage: "arrow.right.circle")
                        }
                    }
                    if let onAddToQueue = onAddToQueue {
                        Button(action: onAddToQueue) {
                            Label("Agregar a la cola", systemImage: "plus.circle")
                        }
                    }
                    Divider()
                    Button {
                        showAddToList = true
                    } label: {
                        Label("Agregar a playlist", systemImage: "text.badge.plus")
                    }
                    Divider()
                    TrackDownloadMenuItems(track: menuTrack)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Opciones de \(title)")
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if let onAddToQueue = onAddToQueue {
                Button(action: onAddToQueue) {
                    Label("Agregar a la cola", systemImage: "plus.circle")
                }
                .tint(theme.accent.color)
            }
        }
        .sheet(isPresented: $showAddToList) {
            if let menuTrack = menuTrack {
                AddToListSheet(track: menuTrack, configuration: configuration)
            }
        }
    }

    @ViewBuilder
    private var badges: some View {
        let state = stateBadge
        let result = resultBadge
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
        if isSearching {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(theme.accent.color)
                .frame(minWidth: 32, minHeight: 44)
        } else if let status = status {
            DownloadStatusControl(status: status, showLabel: false) {
                onAction()
            }
            .disabled(isWorking)
        } else if showsPickButton {
            Button {
                onPick()
            } label: {
                Text("Elegir")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .accessibilityLabel("Elegir fuente para \(title)")
        }
    }
}

private struct AlbumCandidatePickerSheet: View {
    @EnvironmentObject private var theme: ThemeStore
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
                    .foregroundStyle(isSelected ? theme.accent.color : .secondary)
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
                .fill(Color.appSurface)
            Image(systemName: "music.note")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 48, height: 48)
    }
}
