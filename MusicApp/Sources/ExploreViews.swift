import SwiftUI

struct ExploreHomeView: View {
    @EnvironmentObject private var theme: ThemeStore
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var preview: ExplorePreviewPlayer
    let mixesEnabled: Bool
    @ObservedObject private var mixes = MixesStore.shared

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    init(
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        preview: ExplorePreviewPlayer,
        mixesEnabled: Bool
    ) {
        self.configuration = configuration
        self.player = player
        self.preview = preview
        self.mixesEnabled = mixesEnabled
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if mixesEnabled {
                    mixesBlock
                }

                if let message = preview.errorMessage {
                    previewErrorBanner(message)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Explorá por género")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Elegí un género y un subgénero para descubrir temas sueltos.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(ExploreCatalog.genres) { genre in
                        NavigationLink {
                            ExploreSubgenresView(
                                genre: genre,
                                configuration: configuration,
                                player: player,
                                preview: preview,
                                mixesEnabled: mixesEnabled
                            )
                        } label: {
                            ExploreGenreCard(genre: genre)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: mixesEnabled) {
            guard mixesEnabled else { return }
            await mixes.load(configuration: configuration)
        }
        .onDisappear {
            preview.stop()
        }
    }

    @ViewBuilder
    private var mixesBlock: some View {
        if let snapshot = mixes.snapshot {
            VStack(alignment: .leading, spacing: 12) {
                if mixes.isRefreshing || mixes.isGenerating {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.accent.color)
                        Text(mixes.isGenerating ? "Actualizando mixes…" : "Consultando mixes…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        mixesCard(
                            title: "Novedades para vos",
                            subtitle: "Lo nuevo de tus artistas",
                            items: snapshot.novedades
                        )
                        mixesCard(
                            title: "Para descubrir",
                            subtitle: "Artistas nuevos para tus géneros",
                            items: snapshot.descubrir
                        )
                    }
                    .padding(.vertical, 2)
                }

                if let message = mixes.errorMessage {
                    mixesError(message)
                }
            }
        } else if mixes.needsTaste {
            mixesHint(
                icon: "heart",
                text: "Marcá ♥ o escuchá algunos temas y volvé para generar tus mixes."
            )
        } else if let message = mixes.errorMessage {
            mixesError(message)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(theme.accent.color)
                    Text(mixes.isGenerating ? "Generando mixes…" : "Buscando mixes…")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                Text("La PC está preparando tus mixes. Podés seguir explorando por género mientras tanto.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.appSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.appLine, lineWidth: 1)
            )
        }
    }

    private func mixesCard(
        title: String,
        subtitle: String,
        items: [SearchItem]
    ) -> some View {
        NavigationLink {
            ExploreMixDetailView(
                title: title,
                subtitle: subtitle,
                items: items,
                configuration: configuration,
                player: player,
                preview: preview
            )
        } label: {
            ExploreMixCard(
                title: title,
                subtitle: subtitle,
                items: items
            )
        }
        .buttonStyle(.plain)
    }

    private func mixesHint(icon: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(theme.accent.color)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }

    private func mixesError(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.appWarning)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Reintentar") {
                Task { await mixes.load(configuration: configuration) }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.accent.color)
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.appError.opacity(0.08))
        )
    }

    private func previewErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.appWarning)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.appError.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct ExploreGenreCard: View {
    let genre: ExploreGenre

    private var colors: [Color] {
        Color.exploreGenreGradient(for: genre.id)
    }

    private var subtitle: String {
        genre.subgenres.prefix(2).map { $0.name }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "music.note.list")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: 18)
            Text(genre.name)
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .bottomLeading)
        .background(
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }
}

struct ExploreSubgenresView: View {
    let genre: ExploreGenre
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var preview: ExplorePreviewPlayer
    let mixesEnabled: Bool
    @ObservedObject private var genreMixes = GenreMixesStore.shared

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var paraVosSubtitle: String {
        "Temas de \(genre.name) según tus gustos"
    }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if mixesEnabled {
                        paraVosCard
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(genre.subgenres) { subgenre in
                            NavigationLink {
                                ExploreResultsView(
                                    genre: genre,
                                    subgenre: subgenre,
                                    configuration: configuration,
                                    player: player,
                                    preview: preview
                                )
                            } label: {
                                ExploreSubgenreCard(subgenre: subgenre)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(genre.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: "\(genre.id)|\(mixesEnabled)") {
            guard mixesEnabled else { return }
            await genreMixes.loadIfNeeded(
                genreID: genre.id,
                configuration: configuration
            )
        }
    }

    @ViewBuilder
    private var paraVosCard: some View {
        let items = genreMixes.items(for: genre.id)
        if !items.isEmpty {
            NavigationLink {
                ExploreMixDetailView(
                    title: "Para vos",
                    subtitle: paraVosSubtitle,
                    items: items,
                    configuration: configuration,
                    player: player,
                    preview: preview
                )
            } label: {
                ExploreMixCard(
                    title: "Para vos",
                    subtitle: paraVosSubtitle,
                    items: items
                )
            }
            .buttonStyle(.plain)
        }
    }
}

private struct ExploreSubgenreCard: View {
    let subgenre: ExploreSubgenre

    var body: some View {
        HStack(spacing: 8) {
            Text(subgenre.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }
}

struct ExploreResultsView: View {
    @EnvironmentObject private var theme: ThemeStore
    let genre: ExploreGenre
    let subgenre: ExploreSubgenre
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var preview: ExplorePreviewPlayer

    @State private var language: ExploreLanguage = .all
    @State private var items: [SearchItem] = []
    @State private var total = 0
    @State private var nextOffset: Int?
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var loadMoreError: String?
    @State private var activeToken = 0
    @State private var lastRequestAt: Date?

    private var query: String {
        ExploreCatalog.query(for: subgenre, language: language, in: genre)
    }

    private var loadKey: String {
        "\(subgenre.id)|\(language.rawValue)"
    }

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                if genre.showsLanguageFilter {
                    languageChips
                }
                if let message = preview.errorMessage {
                    previewErrorBanner(message)
                }
                content
            }
        }
        .navigationTitle(subgenre.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: loadKey) {
            await loadFirstPage()
        }
        .onDisappear {
            preview.stop()
        }
    }

    private var languageChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ExploreLanguage.allCases) { option in
                    Button {
                        guard language != option else { return }
                        preview.stop()
                        language = option
                    } label: {
                        Text(option.rawValue)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(language == option ? Color.appOnAccent : Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(language == option ? theme.accent.color : Color.appSurfaceElevated)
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

    private func previewErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.appWarning)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.appError.opacity(0.08))
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && items.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                    .tint(theme.accent.color)
                Text("Buscando temas…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = errorMessage, items.isEmpty {
            VStack(spacing: 12) {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(Color.appError)
                    .multilineTextAlignment(.center)
                Button("Reintentar") {
                    Task { await loadFirstPage() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("No se encontraron temas sueltos para esta búsqueda.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(items) { item in
                    ExploreResultRow(
                        item: item,
                        configuration: configuration,
                        preview: preview
                    ) {
                        preview.toggle(
                            videoID: item.video_id,
                            duration: item.duration_seconds,
                            configuration: configuration
                        ) {
                            player.pause()
                        }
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
                } else if let error = loadMoreError {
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
                } else if hasMore {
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

                if total > 0 {
                    Text("\(items.count) de \(total) temas")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    @MainActor
    private func loadFirstPage() async {
        activeToken += 1
        let token = activeToken
        errorMessage = nil
        loadMoreError = nil
        isLoading = true
        isLoadingMore = false
        items = []
        total = 0
        nextOffset = nil
        hasMore = false

        do {
            let response = try await fetchWithRetry(query: query, offset: 0)
            guard token == activeToken, !Task.isCancelled else { return }
            items = response.items
            updatePage(response)
            isLoading = false
        } catch is CancellationError {
            guard token == activeToken else { return }
            isLoading = false
        } catch {
            guard token == activeToken, !Task.isCancelled else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            items = []
            total = 0
            nextOffset = nil
            hasMore = false
            isLoading = false
        }
    }

    @MainActor
    private func loadMore() async {
        guard !isLoading, !isLoadingMore, hasMore,
              let offset = nextOffset ?? (items.isEmpty ? nil : items.count) else {
            return
        }
        let token = activeToken
        isLoadingMore = true
        loadMoreError = nil
        do {
            let response = try await fetchWithRetry(query: query, offset: offset)
            guard token == activeToken, !Task.isCancelled else { return }
            let existing = Set(items.map { $0.video_id })
            items.append(contentsOf: response.items.filter { !existing.contains($0.video_id) })
            updatePage(response)
            isLoadingMore = false
        } catch is CancellationError {
            guard token == activeToken else { return }
            isLoadingMore = false
        } catch {
            guard token == activeToken, !Task.isCancelled else { return }
            loadMoreError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            isLoadingMore = false
        }
    }

    private func updatePage(_ response: SearchResponse) {
        if let page = response.page {
            total = page.total ?? items.count
            hasMore = page.has_more ?? false
            nextOffset = page.next_offset
        } else {
            total = items.count
            hasMore = response.items.count >= 30
            nextOffset = hasMore ? items.count : nil
        }
    }

    @MainActor
    private func fetchWithRetry(query: String, offset: Int) async throws -> SearchResponse {
        let client = APIClient(configuration: configuration)
        var retries = 0
        while true {
            if let last = lastRequestAt {
                let elapsed = Date().timeIntervalSince(last)
                if elapsed < 1.1 {
                    let wait = UInt64(max(0, 1.1 - elapsed) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: wait)
                }
            }
            lastRequestAt = Date()
            do {
                return try await client.searchExplore(query: query, limit: 30, offset: offset)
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

private struct ExploreResultRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let item: SearchItem
    let configuration: ServerConfiguration
    @ObservedObject var preview: ExplorePreviewPlayer
    let onPreview: () -> Void

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared

    private var status: TrackDownloadStatus {
        DownloadStatusResolver.status(for: item, libraryTrack: libraryTrack)
    }

    private var isPreviewing: Bool {
        preview.isActive(item.video_id)
    }

    private var isPreviewLoading: Bool {
        isPreviewing && preview.isLoading
    }

    var body: some View {
        HStack(spacing: 6) {
            info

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

    private var previewAccessibilityLabel: String {
        if isPreviewLoading {
            return "Cargando preescucha de \(item.displayTitle). Tocar para detener"
        }
        if isPreviewing {
            return "Detener preescucha de \(item.displayTitle)"
        }
        return "Escuchar 30 segundos de \(item.displayTitle)"
    }

    private var libraryTrack: Track? {
        exploreLibraryTrack(for: item)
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
            Spacer(minLength: 4)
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

private func exploreLibraryTrack(for item: SearchItem) -> Track? {
    let catalog = LocalCatalog.shared
    if let trackID = item.track_id, let track = catalog.track(id: trackID) {
        return track
    }
    if let track = catalog.track(id: item.video_id) {
        return track
    }
    guard item.in_library == true else { return nil }
    let wantedTitle = exploreNormalize(item.displayTitle)
    let wantedChannel = exploreNormalize(item.displayChannel)
    return catalog.tracks.first { track in
        guard exploreNormalize(track.title) == wantedTitle else { return false }
        if wantedChannel.isEmpty { return true }
        return exploreNormalize(track.displayArtist) == wantedChannel
    } ?? catalog.tracks.first { exploreNormalize($0.title) == wantedTitle }
}

private func exploreNormalize(_ text: String) -> String {
    text
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
}

// MARK: - Tarjetas de mixes y detalle

private struct ExploreMixCard: View {
    let title: String
    let subtitle: String
    let items: [SearchItem]

    private let cardSize: CGFloat = 160

    private var countText: String {
        items.count == 1 ? "1 tema" : "\(items.count) temas"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                MixCollageView(items: items, size: cardSize, cornerRadius: 0)

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.72)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(countText)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(12)
            }
            .frame(width: cardSize, height: cardSize)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.appLine, lineWidth: 1)
            )

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: cardSize, alignment: .leading)
        }
        .frame(width: cardSize, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct MixCollageView: View {
    let items: [SearchItem]
    let size: CGFloat
    let cornerRadius: CGFloat

    private let gap: CGFloat = 2

    var body: some View {
        let tileSize = (size - gap) / 2
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                tile(0, size: tileSize)
                tile(1, size: tileSize)
            }
            HStack(spacing: gap) {
                tile(2, size: tileSize)
                tile(3, size: tileSize)
            }
        }
        .frame(width: size, height: size)
        .background(Color.appSurface)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private func tile(_ index: Int, size: CGFloat) -> some View {
        if index < items.count,
           let raw = items[index].thumbnail_url,
           !raw.isEmpty {
            RemoteArtworkImage(urlString: raw, displaySize: size, cornerRadius: 0)
        } else {
            ZStack {
                Color.appSurface
                Image(systemName: "music.note")
                    .font(.system(size: max(14, size * 0.3), weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: size, height: size)
        }
    }
}

private struct ExploreMixDetailView: View {
    @EnvironmentObject private var theme: ThemeStore
    let title: String
    let subtitle: String
    let items: [SearchItem]
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var preview: ExplorePreviewPlayer

    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []

    private let coverSize: CGFloat = 230

    private var countText: String {
        items.count == 1 ? "1 tema" : "\(items.count) temas"
    }

    private var headerSubtitle: String {
        subtitle.isEmpty ? countText : "\(countText) · \(subtitle)"
    }

    private var allSelected: Bool {
        !items.isEmpty && items.allSatisfy { selectedIDs.contains($0.video_id) }
    }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DetailHeroHeader(title: title, subtitle: headerSubtitle) {
                        MixCollageView(items: items, size: coverSize, cornerRadius: 14)
                            .shadow(color: Color.appShadow, radius: 18, y: 10)
                    } actions: {
                        EmptyView()
                    }

                    if let message = preview.errorMessage {
                        previewErrorBanner(message)
                    }

                    if items.isEmpty {
                        Text("Por ahora no hay temas en esta mezcla.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.appSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.appLine, lineWidth: 1)
                            )
                    } else {
                        trackList
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    toggleSelectionMode()
                } label: {
                    Text(isSelecting ? "Cancelar" : "Seleccionar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent.color)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                selectionBar
            }
        }
        .onDisappear {
            preview.stop()
        }
    }

    private var trackList: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                        .overlay(Color.appLine)
                        .padding(.leading, isSelecting ? 40 : 12)
                }
                ExploreMixTrackRow(
                    item: item,
                    configuration: configuration,
                    preview: preview,
                    isSelecting: isSelecting,
                    isSelected: selectedIDs.contains(item.video_id),
                    onPreview: { togglePreview(item) },
                    onToggleSelect: { toggleSelection(item.video_id) }
                )
                .padding(.horizontal, 12)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            Button {
                toggleAllSelection()
            } label: {
                Text("Todos")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
            .disabled(items.isEmpty)

            Text("\(selectedIDs.count) \(selectedIDs.count == 1 ? "seleccionado" : "seleccionados")")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            Button {
                downloadSelected()
            } label: {
                Text("Descargar (\(selectedIDs.count))")
            }
            .buttonStyle(CompactButtonStyle())
            .disabled(selectedIDs.isEmpty)
            .opacity(selectedIDs.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Color.appSurface
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            Divider().overlay(Color.appLine)
        }
    }

    private func previewErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.appWarning)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.appError.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func toggleSelectionMode() {
        preview.stop()
        isSelecting.toggle()
        if !isSelecting {
            selectedIDs.removeAll()
        }
    }

    private func toggleAllSelection() {
        if allSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(items.map { $0.video_id })
        }
    }

    private func toggleSelection(_ videoID: String) {
        if selectedIDs.contains(videoID) {
            selectedIDs.remove(videoID)
        } else {
            selectedIDs.insert(videoID)
        }
    }

    private func togglePreview(_ item: SearchItem) {
        guard !isSelecting else { return }
        preview.toggle(
            videoID: item.video_id,
            duration: item.duration_seconds,
            configuration: configuration
        ) {
            player.pause()
        }
    }

    private func downloadSelected() {
        let selectedItems = items.filter { selectedIDs.contains($0.video_id) }
        for item in selectedItems {
            let track = exploreLibraryTrack(for: item)
            let status = DownloadStatusResolver.status(for: item, libraryTrack: track)
            DownloadStatusAction.performBatchDownload(
                for: item,
                libraryTrack: track,
                status: status
            )
        }
        preview.stop()
        selectedIDs.removeAll()
        isSelecting = false
    }
}

private struct ExploreMixTrackRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let item: SearchItem
    let configuration: ServerConfiguration
    @ObservedObject var preview: ExplorePreviewPlayer
    let isSelecting: Bool
    let isSelected: Bool
    let onPreview: () -> Void
    let onToggleSelect: () -> Void

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared

    private var libraryTrack: Track? {
        exploreLibraryTrack(for: item)
    }

    private var status: TrackDownloadStatus {
        DownloadStatusResolver.status(for: item, libraryTrack: libraryTrack)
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
        Group {
            if isSelecting {
                Button(action: onToggleSelect) {
                    selectionContent
                }
                .buttonStyle(.plain)
            } else {
                normalContent
            }
        }
        .padding(.vertical, 4)
    }

    private var normalContent: some View {
        HStack(spacing: 8) {
            Button(action: onPreview) {
                HStack(spacing: 12) {
                    thumbnail
                    info
                    Spacer(minLength: 4)
                    previewIcon
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(previewAccessibilityLabel)

            if let track = libraryTrack {
                LikeButton(track: track, iconSize: 18, width: 32, height: 44)
            }

            DownloadStatusControl(status: status, showLabel: true) {
                DownloadStatusAction.perform(for: item, libraryTrack: libraryTrack, status: status)
            }
        }
    }

    private var selectionContent: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? theme.accent.color : Color.secondary)
                .frame(width: 28)
            thumbnail
            info
            Spacer(minLength: 4)
            if let text = statusText {
                Text(text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var previewIcon: some View {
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

    private var info: some View {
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
                .fill(Color.appSurfaceElevated)
            Image(systemName: "music.note")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 48, height: 48)
    }

    private var statusText: String? {
        switch status {
        case .both:
            return "Descargado"
        case .inLibraryOnly:
            return "En la PC"
        case .pending:
            return "Pendiente"
        case .inProgress(let progress):
            if let progress = progress, progress > 0 {
                return "\(Int((min(max(progress, 0), 1) * 100).rounded()))%"
            }
            return "En curso"
        case .error:
            return "Error"
        case .notInLibrary:
            return "Sin descargar"
        }
    }

    private var statusColor: Color {
        switch status {
        case .both:
            return Color.appSuccess
        case .error:
            return Color.appError
        default:
            return .secondary
        }
    }
}
