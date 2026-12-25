import SwiftUI

private enum SearchFilter: String, CaseIterable, Equatable, Identifiable {
    case all = "Todo"
    case songs = "Canciones"
    case albums = "Álbumes"
    case artists = "Artistas"
    case playlists = "Playlists"

    var id: String { rawValue }
}

struct SearchTabView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.scenePhase) private var scenePhase

    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @Binding var query: String
    let youTubeEnabled: Bool
    let albumsEnabled: Bool
    let exploreEnabled: Bool
    let mixesEnabled: Bool
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @StateObject private var explorePreview = ExplorePreviewPlayer()

    @State private var filter: SearchFilter = .all

    @State private var youTubeResults: [SearchItem] = []
    @State private var youTubeError: String?
    @State private var youTubeLoadMoreError: String?
    @State private var isLoadingYouTube = false
    @State private var isLoadingMore = false
    @State private var youTubeHasMore = false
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
        exploreEnabled: Bool,
        mixesEnabled: Bool,
        onOpenPlayer: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.configuration = configuration
        self.player = player
        _query = query
        self.youTubeEnabled = youTubeEnabled
        self.albumsEnabled = albumsEnabled
        self.exploreEnabled = exploreEnabled
        self.mixesEnabled = mixesEnabled
        self.onOpenPlayer = onOpenPlayer
        self.onOpenSettings = onOpenSettings
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var libraryResults: [Track] {
        catalog.searchTracks(trimmedQuery)
    }

    private var localArtists: [CatalogCollection] {
        let tokens = queryTokens
        guard !tokens.isEmpty else { return [] }
        return CatalogGrouping.artists(from: catalog.tracks).filter { collection in
            matches([collection.title], tokens: tokens)
        }
    }

    private var playlistResults: [UserList] {
        let tokens = queryTokens
        guard !tokens.isEmpty else { return [] }
        return catalog.lists.filter { userList in
            matches([userList.name], tokens: tokens)
        }
    }

    private var queryTokens: [String] {
        Self.fold(trimmedQuery)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private var availableFilters: [SearchFilter] {
        albumsEnabled ? SearchFilter.allCases : SearchFilter.allCases.filter { $0 != .albums }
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
                    if !trimmedQuery.isEmpty || !exploreEnabled {
                        filterChips
                    }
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
        .onChange(of: albumsEnabled) { enabled in
            if !enabled && filter == .albums {
                filter = .all
            }
        }
        .onChange(of: exploreEnabled) { enabled in
            if !enabled {
                explorePreview.stop()
            }
        }
        .onChange(of: player.state) { state in
            switch state {
            case .playing, .loading:
                explorePreview.stop()
            default:
                break
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                explorePreview.stop()
            }
        }
        .onDisappear {
            explorePreview.stop()
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableFilters) { item in
                    Button {
                        filter = item
                    } label: {
                        Text(item.rawValue)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(filter == item ? Color.appOnAccent : Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(filter == item ? theme.accent.color : Color.appSurfaceElevated)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color.appBackground)
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            if exploreEnabled {
                ExploreHomeView(
                    configuration: configuration,
                    player: player,
                    preview: explorePreview,
                    mixesEnabled: mixesEnabled
                )
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Buscá canciones, álbumes, artistas o playlists.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    if youTubeEnabled || albumsEnabled {
                        Text("Primero buscamos en tu biblioteca y en la PC, y también podés encontrar música para descargar.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }
        } else {
            searchList
        }
    }

    @ViewBuilder
    private var searchList: some View {
        switch filter {
        case .all:
            List {
                if !libraryResults.isEmpty {
                    librarySection
                }
                if albumsEnabled && hasAlbumSectionContent {
                    albumsSection
                }
                if !localArtists.isEmpty {
                    artistsSection
                }
                if !playlistResults.isEmpty {
                    playlistsSection
                }
                if youTubeEnabled && hasYouTubeSectionContent {
                    youTubeSection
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
        case .songs:
            List {
                librarySection
                if youTubeEnabled {
                    youTubeSection
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        case .albums:
            List {
                if albumsEnabled {
                    albumsSection
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        case .artists:
            List {
                artistsSection
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        case .playlists:
            List {
                playlistsSection
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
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
        !libraryResults.isEmpty
            || !localArtists.isEmpty
            || !playlistResults.isEmpty
            || hasAlbumSectionContent
            || hasYouTubeSectionContent
    }

    private var librarySection: some View {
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
                        player: player,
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
    }

    private var albumsSection: some View {
        Section {
            albumsSectionContent
        } header: {
            sectionHeader("Álbumes")
        }
    }

    @ViewBuilder
    private var albumsSectionContent: some View {
        if isLoadingAlbums && albumResults.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(theme.accent.color)
                Text("Buscando álbumes…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
        } else if let error = albumError, albumResults.isEmpty {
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
        } else if albumResults.isEmpty {
            Text("No se encontraron álbumes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
        } else {
            ForEach(albumOnlyResults) { album in
                albumLink(album)
            }

            if !singleAlbumResults.isEmpty {
                if !albumOnlyResults.isEmpty {
                    Text("Sencillos")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .padding(.top, 8)
                        .listRowBackground(Color.clear)
                }
                ForEach(singleAlbumResults) { album in
                    albumLink(album)
                }
            }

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
            if localArtists.isEmpty {
                Text("No se encontraron artistas en tu biblioteca.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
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
            }
        } header: {
            sectionHeader("Artistas")
        }
    }

    private var playlistsSection: some View {
        Section {
            if playlistResults.isEmpty {
                Text("No se encontraron playlists.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(playlistResults) { userList in
                    NavigationLink {
                        ListDetailView(
                            userList: userList,
                            configuration: configuration,
                            player: player
                        )
                    } label: {
                        PlaylistLibraryRow(
                            userList: userList,
                            tracks: catalog.tracks(inList: userList.id),
                            subtitle: trackCountText(userList.track_count),
                            configuration: configuration
                        )
                    }
                    .listRowBackground(Color.clear)
                }
            }
        } header: {
            sectionHeader("Playlists")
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
                .fill(Color.appSurface)
            Image(systemName: "music.note")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 48, height: 48)
    }
}
