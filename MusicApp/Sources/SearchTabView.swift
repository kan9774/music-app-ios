import SwiftUI

struct SearchTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @Binding var query: String
    let youTubeEnabled: Bool
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var youTubeResults: [SearchItem] = []
    @State private var youTubeError: String?
    @State private var youTubeLoadMoreError: String?
    @State private var isLoadingYouTube = false
    @State private var isLoadingMore = false
    @State private var youTubeHasMore = false
    @State private var activeSearchToken = 0
    @State private var lastYouTubeRequestAt: Date?

    init(
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        query: Binding<String>,
        youTubeEnabled: Bool,
        onOpenPlayer: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.configuration = configuration
        self.player = player
        _query = query
        self.youTubeEnabled = youTubeEnabled
        self.onOpenPlayer = onOpenPlayer
        self.onOpenSettings = onOpenSettings
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var libraryResults: [Track] {
        catalog.searchTracks(trimmedQuery)
    }

    private var searchKey: String {
        "\(youTubeEnabled ? "1" : "0")|\(query)"
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                content
            }
            .navigationTitle("Buscar")
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                TabSettingsButton(action: onOpenSettings)
            }
        }
        .navigationViewStyle(.stack)
        .tabPlayerInset(
            player: player,
            configuration: configuration,
            onOpenPlayer: onOpenPlayer,
            searchText: $query
        )
        .task(id: searchKey) {
            await scheduleSearch()
        }
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("Buscá por título o artista.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if youTubeEnabled {
                    Text("Primero buscamos en tu biblioteca y abajo, para descargar, en YouTube.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            }
            .padding()
        } else {
            List {
                Section {
                    if libraryResults.isEmpty {
                        Text("No se encontraron temas en tu biblioteca.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(Array(libraryResults.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                configuration: configuration,
                                showDownloadStatusLabel: true
                            ) {
                                player.play(
                                    tracks: libraryResults,
                                    startAt: index,
                                    configuration: configuration,
                                    title: "Buscar"
                                )
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                } header: {
                    sectionHeader("En tu biblioteca")
                }

                if youTubeEnabled {
                    Section {
                        youTubeSectionContent
                    } header: {
                        sectionHeader("Para descargar")
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    @ViewBuilder
    private var youTubeSectionContent: some View {
        if isLoadingYouTube && youTubeResults.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Color.appAccent)
                Text("Buscando en YouTube…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
        } else if let error = youTubeError, youTubeResults.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Color.appError)
                Button("Reintentar") {
                    Task { await retrySearch() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
        } else if youTubeResults.isEmpty {
            Text("No se encontraron resultados en YouTube.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
        } else {
            ForEach(youTubeResults) { item in
                let matchedTrack = libraryTrack(for: item)
                YouTubeSearchRow(
                    item: item,
                    configuration: configuration,
                    libraryTrack: matchedTrack
                ) {
                    guard let track = matchedTrack else { return }
                    player.play(
                        tracks: [track],
                        startAt: 0,
                        configuration: configuration,
                        title: "Buscar"
                    )
                }
                .listRowBackground(Color.clear)
            }

            if isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(Color.appAccent)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if let error = youTubeLoadMoreError {
                VStack(alignment: .leading, spacing: 6) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                    Button("Reintentar") {
                        Task { await loadMore() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .buttonStyle(.plain)
                }
                .listRowBackground(Color.clear)
            } else if youTubeHasMore {
                Button {
                    Task { await loadMore() }
                } label: {
                    Text("Cargar más resultados")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func libraryTrack(for item: SearchItem) -> Track? {
        if let trackID = item.track_id, let track = catalog.track(id: trackID) {
            return track
        }
        if let track = catalog.track(id: item.video_id) {
            return track
        }
        guard item.in_library == true else { return nil }
        let wantedTitle = Self.normalize(item.displayTitle)
        let wantedChannel = Self.normalize(item.displayChannel)
        return catalog.tracks.first { track in
            guard Self.normalize(track.title) == wantedTitle else { return false }
            if wantedChannel.isEmpty { return true }
            return Self.normalize(track.displayArtist) == wantedChannel
        } ?? catalog.tracks.first { Self.normalize($0.title) == wantedTitle }
    }

    private static func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    // MARK: - Búsqueda en YouTube

    @MainActor
    private func scheduleSearch() async {
        let trimmed = trimmedQuery
        activeSearchToken += 1
        let token = activeSearchToken
        youTubeError = nil
        youTubeLoadMoreError = nil
        isLoadingMore = false

        guard !trimmed.isEmpty, youTubeEnabled else {
            youTubeResults = []
            isLoadingYouTube = false
            youTubeHasMore = false
            return
        }

        let searchText = String(trimmed.prefix(200))
        isLoadingYouTube = true
        youTubeHasMore = false

        // Pequeño debounce para no buscar en cada tecla.
        try? await Task.sleep(nanoseconds: 550_000_000)
        guard !Task.isCancelled, token == activeSearchToken else { return }
        await runSearchRequest(queryText: searchText, offset: 0, token: token, reset: true)
    }

    @MainActor
    private func retrySearch() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty, youTubeEnabled else { return }
        activeSearchToken += 1
        let token = activeSearchToken
        youTubeError = nil
        youTubeLoadMoreError = nil
        isLoadingMore = false
        isLoadingYouTube = true
        youTubeHasMore = false
        await runSearchRequest(
            queryText: String(trimmed.prefix(200)),
            offset: 0,
            token: token,
            reset: true
        )
    }

    @MainActor
    private func loadMore() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty, youTubeEnabled,
              !isLoadingMore, !isLoadingYouTube, !youTubeResults.isEmpty else {
            return
        }
        let token = activeSearchToken
        isLoadingMore = true
        youTubeLoadMoreError = nil
        await runSearchRequest(
            queryText: String(trimmed.prefix(200)),
            offset: youTubeResults.count,
            token: token,
            reset: false
        )
    }

    @MainActor
    private func runSearchRequest(queryText: String, offset: Int, token: Int, reset: Bool) async {
        do {
            let response = try await fetchSearchWithRetry(query: queryText, offset: offset)
            guard token == activeSearchToken, !Task.isCancelled else { return }
            if reset {
                youTubeResults = response.items
                isLoadingYouTube = false
            } else {
                let existing = Set(youTubeResults.map { $0.video_id })
                youTubeResults.append(contentsOf: response.items.filter { !existing.contains($0.video_id) })
                isLoadingMore = false
            }
            youTubeHasMore = response.items.count >= 20
        } catch is CancellationError {
            guard token == activeSearchToken else { return }
            if reset {
                isLoadingYouTube = false
            } else {
                isLoadingMore = false
            }
        } catch {
            guard token == activeSearchToken, !Task.isCancelled else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if reset {
                youTubeError = message
                youTubeResults = []
                isLoadingYouTube = false
                youTubeHasMore = false
            } else {
                youTubeLoadMoreError = message
                isLoadingMore = false
            }
        }
    }

    @MainActor
    private func fetchSearchWithRetry(query: String, offset: Int) async throws -> SearchResponse {
        let client = APIClient(configuration: configuration)
        var retries = 0
        while true {
            if let last = lastYouTubeRequestAt {
                let elapsed = Date().timeIntervalSince(last)
                if elapsed < 1.1 {
                    let wait = UInt64(max(0, 1.1 - elapsed) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: wait)
                }
            }
            lastYouTubeRequestAt = Date()
            do {
                return try await client.searchYouTube(query: query, limit: 20, offset: offset)
            } catch let error as APIClientError {
                if case .rateLimited(let retryAfter) = error, retries < 2 {
                    retries += 1
                    let seconds = Double(max(1, retryAfter ?? 1))
                    try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                    continue
                }
                throw error
            }
        }
    }
}

private struct YouTubeSearchRow: View {
    let item: SearchItem
    let configuration: ServerConfiguration
    let libraryTrack: Track?
    let onPlay: () -> Void

    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared

    private var status: TrackDownloadStatus {
        DownloadStatusResolver.status(for: item, libraryTrack: libraryTrack)
    }

    private var canPlay: Bool {
        guard let track = libraryTrack else { return false }
        return downloads.isDownloaded(track.id) || network.isConnected
    }

    var body: some View {
        HStack(spacing: 8) {
            if libraryTrack != nil {
                Button(action: onPlay) {
                    info
                }
                .buttonStyle(.plain)
                .disabled(!canPlay)
                .opacity(canPlay ? 1 : 0.45)
            } else {
                info
            }

            DownloadStatusControl(status: status, showLabel: true) {
                DownloadStatusAction.perform(for: item, libraryTrack: libraryTrack, status: status)
            }
        }
        .padding(.vertical, 2)
    }

    private var info: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(item.displayChannel)
                    if let duration = item.duration_seconds {
                        Text("·")
                        Text(duration.formattedDuration)
                            .monospacedDigit()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let raw = item.thumbnail_url, let url = URL(string: raw) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    thumbnailPlaceholder
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            thumbnailPlaceholder
        }
    }

    private var thumbnailPlaceholder: some View {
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
