import SwiftUI

struct SearchTabView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.scenePhase) private var scenePhase

    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @Binding var query: String
    let youTubeEnabled: Bool
    let albumsEnabled: Bool
    let rankingEnabled: Bool
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @StateObject private var rankingPreview = ExplorePreviewPlayer()

    @State private var youTubeResults: [SearchItem] = []
    @State private var youTubeError: String?
    @State private var youTubeLoadMoreError: String?
    @State private var isLoadingYouTube = false
    @State private var isLoadingMore = false
    @State private var youTubeHasMore = false
    @State private var youTubeLoadedCount = 0
    @State private var activeSearchToken = 0
    @State private var lastYouTubeRequestAt: Date?

    @State private var albumResults: [AlbumSummary] = []
    @State private var albumError: String?
    @State private var albumLoadMoreError: String?
    @State private var isLoadingAlbums = false
    @State private var isLoadingMoreAlbums = false
    @State private var albumsHasMore = false
    @State private var activeAlbumToken = 0
    @State private var lastAlbumRequestAt: Date?

    init(
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        query: Binding<String>,
        youTubeEnabled: Bool,
        albumsEnabled: Bool,
        rankingEnabled: Bool,
        onOpenPlayer: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.configuration = configuration
        self.player = player
        _query = query
        self.youTubeEnabled = youTubeEnabled
        self.albumsEnabled = albumsEnabled
        self.rankingEnabled = rankingEnabled
        self.onOpenPlayer = onOpenPlayer
        self.onOpenSettings = onOpenSettings
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var localArtists: [CatalogCollection] {
        let tokens = queryTokens
        guard !tokens.isEmpty else { return [] }
        return CatalogGrouping.artists(from: catalog.tracks).filter { collection in
            matches([collection.title], tokens: tokens)
        }
    }

    private var queryTokens: [String] {
        Self.fold(trimmedQuery)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private var searchKey: String {
        "\(youTubeEnabled ? "1" : "0")|\(query)"
    }

    private var albumSearchKey: String {
        "\(albumsEnabled ? "1" : "0")|\(query)"
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(spacing: 0) {
                    TopSearchBar(text: $query, placeholder: "¿Qué querés escuchar?")
                    content
                }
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
            onOpenPlayer: onOpenPlayer
        )
        .task(id: searchKey) {
            await scheduleSearch()
        }
        .task(id: albumSearchKey) {
            await scheduleAlbumSearch()
        }
        .onChange(of: rankingEnabled) { enabled in
            if !enabled {
                rankingPreview.stop()
            }
        }
        .onChange(of: player.state) { state in
            switch state {
            case .playing, .loading:
                rankingPreview.stop()
            default:
                break
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                rankingPreview.stop()
            }
        }
        .onDisappear {
            rankingPreview.stop()
        }
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            RankingHomeView(
                configuration: configuration,
                player: player,
                preview: rankingPreview,
                rankingEnabled: rankingEnabled
            )
        } else {
            searchList
        }
    }

    @ViewBuilder
    private var searchList: some View {
        List {
            if youTubeEnabled {
                youTubeSection
            }
            if !localArtists.isEmpty {
                artistsSection
            }
            if albumsEnabled {
                albumSections
            }
            if !hasAnyResultContent && !isLoadingAnything {
                Text("No se encontraron resultados.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
    }

    private var hasAlbumSectionContent: Bool {
        !albumResults.isEmpty || isLoadingAlbums || albumError != nil
    }

    private var albumOnlyResults: [AlbumSummary] {
        albumResults.filter { $0.track_count != 1 }
    }

    private var singleAlbumResults: [AlbumSummary] {
        albumResults.filter { $0.track_count == 1 }
    }

    private var hasYouTubeSectionContent: Bool {
        !youTubeResults.isEmpty || isLoadingYouTube || youTubeError != nil
    }

    private var isLoadingAnything: Bool {
        (youTubeEnabled && isLoadingYouTube) || (albumsEnabled && isLoadingAlbums)
    }

    private var hasAnyResultContent: Bool {
        !localArtists.isEmpty
            || hasAlbumSectionContent
            || hasYouTubeSectionContent
    }

    @ViewBuilder
    private var albumSections: some View {
        if isLoadingAlbums && albumResults.isEmpty {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(theme.accent.color)
                    Text("Buscando álbumes…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
            } header: {
                sectionHeader("Álbumes")
            }
        } else if let error = albumError, albumResults.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Reintentar") {
                        Task { await retryAlbumSearch() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.clear)
            } header: {
                sectionHeader("Álbumes")
            }
        } else if albumResults.isEmpty {
            Section {
                Text("No se encontraron álbumes.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } header: {
                sectionHeader("Álbumes")
            }
        } else {
            if !singleAlbumResults.isEmpty {
                Section {
                    ForEach(singleAlbumResults) { album in
                        albumLink(album)
                    }
                } header: {
                    sectionHeader("Sencillos")
                }
            }
            if !albumOnlyResults.isEmpty {
                Section {
                    ForEach(albumOnlyResults) { album in
                        albumLink(album)
                    }
                } header: {
                    sectionHeader("Álbumes")
                }
            }
            if isLoadingMoreAlbums || albumLoadMoreError != nil || albumsHasMore {
                Section {
                    albumPaginationContent
                }
            }
        }
    }

    @ViewBuilder
    private var albumPaginationContent: some View {
        if isLoadingMoreAlbums {
            HStack {
                Spacer()
                ProgressView()
                    .tint(theme.accent.color)
                Spacer()
            }
            .listRowBackground(Color.clear)
        } else if let error = albumLoadMoreError {
            VStack(alignment: .leading, spacing: 6) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Color.appError)
                Button("Reintentar") {
                    Task { await loadMoreAlbums() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
            }
            .listRowBackground(Color.clear)
        } else if albumsHasMore {
            Button {
                Task { await loadMoreAlbums() }
            } label: {
                Text("Cargar más álbumes")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
        }
    }

    private func albumLink(_ album: AlbumSummary) -> some View {
        NavigationLink {
            AlbumDetailView(
                collection: album,
                configuration: configuration,
                player: player
            )
        } label: {
            AlbumSearchRow(album: album)
        }
        .listRowBackground(Color.clear)
    }

    private var artistsSection: some View {
        Section {
            ForEach(localArtists) { artist in
                NavigationLink {
                    CatalogCollectionView(
                        collection: artist,
                        configuration: configuration,
                        player: player
                    )
                } label: {
                    LibraryRow(
                        track: artist.coverTrack,
                        title: artist.title,
                        subtitle: trackCountText(artist.tracks.count),
                        configuration: configuration
                    )
                }
                .listRowBackground(Color.clear)
            }
        } header: {
            sectionHeader("Artistas")
        }
    }

    private var youTubeSection: some View {
        Section {
            youTubeSectionContent
        } header: {
            sectionHeader("Para descargar")
        }
    }

    @ViewBuilder
    private var youTubeSectionContent: some View {
        if let message = rankingPreview.errorMessage {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
                .listRowBackground(Color.clear)
        }

        if isLoadingYouTube && youTubeResults.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(theme.accent.color)
                Text("Buscando en YouTube.")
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
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
        } else {
            if youTubeResults.isEmpty {
                Text("No hay temas para descargar.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(youTubeResults) { item in
                    let matchedTrack = libraryTrack(for: item)
                    YouTubeSearchRow(
                        item: item,
                        configuration: configuration,
                        libraryTrack: matchedTrack,
                        preview: rankingPreview
                    ) {
                        guard let track = matchedTrack else { return }
                        player.play(
                            tracks: [track],
                            startAt: 0,
                            configuration: configuration,
                            title: "Buscar"
                        )
                    } onPreview: {
                        rankingPreview.toggle(
                            videoID: item.video_id,
                            duration: item.duration_seconds,
                            configuration: configuration
                        ) {
                            player.pause()
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }

            if isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(theme.accent.color)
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
                    .foregroundStyle(theme.accent.color)
                    .buttonStyle(.plain)
                }
                .listRowBackground(Color.clear)
            } else if youTubeHasMore {
                Button {
                    Task { await loadMore() }
                } label: {
                    Text("Cargar más resultados")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.accent.color)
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

    private func trackCountText(_ count: Int) -> String {
        count == 1 ? "1 tema" : "\(count) temas"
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

    private func isInLibrary(_ item: SearchItem) -> Bool {
        if item.in_library == true || item.track_id != nil {
            return true
        }
        return libraryTrack(for: item) != nil
    }

    private static func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private static func fold(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private func matches(_ values: [String], tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return false }
        let haystack = Self.fold(values.joined(separator: " "))
        return tokens.allSatisfy { haystack.contains($0) }
    }

    // MARK: - Búsqueda en YouTube

    @MainActor
    private func scheduleSearch() async {
        let trimmed = trimmedQuery
        rankingPreview.stop()
        activeSearchToken += 1
        let token = activeSearchToken
        youTubeError = nil
        youTubeLoadMoreError = nil
        isLoadingMore = false

        guard !trimmed.isEmpty, youTubeEnabled else {
            youTubeResults = []
            isLoadingYouTube = false
            youTubeHasMore = false
            youTubeLoadedCount = 0
            return
        }

        let searchText = String(trimmed.prefix(200))
        isLoadingYouTube = true
        youTubeHasMore = false
        youTubeLoadedCount = 0

        // Pequeño debounce para no buscar en cada tecla.
        try? await Task.sleep(nanoseconds: 550_000_000)
        guard !Task.isCancelled, token == activeSearchToken else { return }
        await runSearchRequest(queryText: searchText, offset: 0, token: token, reset: true)
    }

    @MainActor
    private func retrySearch() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty, youTubeEnabled else { return }
        rankingPreview.stop()
        activeSearchToken += 1
        let token = activeSearchToken
        youTubeError = nil
        youTubeLoadMoreError = nil
        isLoadingMore = false
        isLoadingYouTube = true
        youTubeHasMore = false
        youTubeLoadedCount = 0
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
              !isLoadingMore, !isLoadingYouTube, youTubeHasMore else {
            return
        }
        let token = activeSearchToken
        isLoadingMore = true
        youTubeLoadMoreError = nil
        await runSearchRequest(
            queryText: String(trimmed.prefix(200)),
            offset: youTubeLoadedCount,
            token: token,
            reset: false
        )
    }

    @MainActor
    private func runSearchRequest(queryText: String, offset: Int, token: Int, reset: Bool) async {
        do {
            let response = try await fetchSearchWithRetry(query: queryText, offset: offset)
            guard token == activeSearchToken, !Task.isCancelled else { return }
            let downloadable = response.items.filter { !isInLibrary($0) }
            if reset {
                youTubeResults = downloadable
                youTubeLoadedCount = response.items.count
                isLoadingYouTube = false
            } else {
                let existing = Set(youTubeResults.map { $0.video_id })
                youTubeResults.append(contentsOf: downloadable.filter { !existing.contains($0.video_id) })
                youTubeLoadedCount += response.items.count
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
                youTubeLoadedCount = 0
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

    // MARK: - Búsqueda de álbumes

    @MainActor
    private func scheduleAlbumSearch() async {
        let trimmed = trimmedQuery
        activeAlbumToken += 1
        let token = activeAlbumToken
        albumError = nil
        albumLoadMoreError = nil
        isLoadingMoreAlbums = false

        guard !trimmed.isEmpty, albumsEnabled else {
            albumResults = []
            isLoadingAlbums = false
            albumsHasMore = false
            return
        }

        let searchText = String(trimmed.prefix(200))
        isLoadingAlbums = true
        albumsHasMore = false

        try? await Task.sleep(nanoseconds: 550_000_000)
        guard !Task.isCancelled, token == activeAlbumToken else { return }
        await runAlbumSearchRequest(queryText: searchText, offset: 0, token: token, reset: true)
    }

    @MainActor
    private func retryAlbumSearch() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty, albumsEnabled else { return }
        activeAlbumToken += 1
        let token = activeAlbumToken
        albumError = nil
        albumLoadMoreError = nil
        isLoadingMoreAlbums = false
        isLoadingAlbums = true
        albumsHasMore = false
        await runAlbumSearchRequest(
            queryText: String(trimmed.prefix(200)),
            offset: 0,
            token: token,
            reset: true
        )
    }

    @MainActor
    private func loadMoreAlbums() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty, albumsEnabled,
              !isLoadingMoreAlbums, !isLoadingAlbums, !albumResults.isEmpty else {
            return
        }
        let token = activeAlbumToken
        isLoadingMoreAlbums = true
        albumLoadMoreError = nil
        await runAlbumSearchRequest(
            queryText: String(trimmed.prefix(200)),
            offset: albumResults.count,
            token: token,
            reset: false
        )
    }

    @MainActor
    private func runAlbumSearchRequest(queryText: String, offset: Int, token: Int, reset: Bool) async {
        do {
            let response = try await fetchAlbumSearchWithRetry(query: queryText, offset: offset)
            guard token == activeAlbumToken, !Task.isCancelled else { return }
            if reset {
                albumResults = response.items
                isLoadingAlbums = false
            } else {
                let existing = Set(albumResults.map { $0.collection_id })
                albumResults.append(contentsOf: response.items.filter { !existing.contains($0.collection_id) })
                isLoadingMoreAlbums = false
            }
            albumsHasMore = response.items.count >= 20
        } catch is CancellationError {
            guard token == activeAlbumToken else { return }
            if reset {
                isLoadingAlbums = false
            } else {
                isLoadingMoreAlbums = false
            }
        } catch {
            guard token == activeAlbumToken, !Task.isCancelled else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if reset {
                albumError = message
                albumResults = []
                isLoadingAlbums = false
                albumsHasMore = false
            } else {
                albumLoadMoreError = message
                isLoadingMoreAlbums = false
            }
        }
    }

    @MainActor
    private func fetchAlbumSearchWithRetry(query: String, offset: Int) async throws -> AlbumsResponse {
        let client = APIClient(configuration: configuration)
        var retries = 0
        while true {
            if let last = lastAlbumRequestAt {
                let elapsed = Date().timeIntervalSince(last)
                if elapsed < 1.1 {
                    let wait = UInt64(max(0, 1.1 - elapsed) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: wait)
                }
            }
            lastAlbumRequestAt = Date()
            do {
                return try await client.searchAlbums(query: query, limit: 20, offset: offset)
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

private struct AlbumSearchRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let album: AlbumSummary

    private var subtitle: String {
        var parts: [String] = []
        if let artist = album.artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty {
            parts.append(artist)
        }
        if let year = album.year?.trimmingCharacters(in: .whitespacesAndNewlines), !year.isEmpty {
            parts.append(year)
        }
        if let count = album.track_count, count > 1 {
            parts.append("\(count) temas")
        }
        return parts.joined(separator: " · ")
    }

    private var isSingle: Bool {
        album.track_count == 1
    }

    var body: some View {
        HStack(spacing: 12) {
            RemoteArtworkImage(urlString: album.artwork_url, displaySize: 56, cornerRadius: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(album.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if isSingle || !subtitle.isEmpty {
                    HStack(spacing: 6) {
                        if isSingle {
                            Text("Sencillo")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.accent.color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(theme.accent.color.opacity(0.16))
                                )
                        }
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Spacer(minLength: 8)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct YouTubeSearchRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let item: SearchItem
    let configuration: ServerConfiguration
    let libraryTrack: Track?
    @ObservedObject var preview: ExplorePreviewPlayer
    let onPlay: () -> Void
    let onPreview: () -> Void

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

    private var isPreviewing: Bool {
        preview.isActive(item.video_id)
    }

    private var isPreviewLoading: Bool {
        isPreviewing && preview.isLoading
    }

    private var previewAccessibilityLabel: String {
        if isPreviewLoading {
            return "Cargando preescucha de \(item.displayTitle). Tocar para detener"
        }
        if isPreviewing {
            return "Detener preescucha de \(item.displayTitle)"
        }
        return "Escuchar 30 segundos de \(item.displayTitle)"
    }

    var body: some View {
        HStack(spacing: 6) {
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

            if let track = libraryTrack {
                LikeButton(track: track, iconSize: 18, width: 32, height: 44)
            }

            Button(action: onPreview) {
                Group {
                    if isPreviewLoading {
                        ProgressView()
                            .tint(theme.accent.color)
                    } else if isPreviewing {
                        Image(systemName: "stop.circle.fill")
                            .font(.title3)
                            .foregroundStyle(theme.accent.color)
                    } else {
                        Image(systemName: "play.circle")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(minWidth: 34, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(previewAccessibilityLabel)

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
                .fill(Color.appSurface)
            Image(systemName: "music.note")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 48, height: 48)
    }
}
