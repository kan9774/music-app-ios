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
                                preview: preview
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
            VStack(alignment: .leading, spacing: 14) {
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

                mixesSection(
                    title: "Novedades para vos",
                    systemImage: "sparkles",
                    items: snapshot.novedades,
                    emptyText: "Por ahora no hay temas nuevos de tus artistas."
                )
                mixesSection(
                    title: "Para descubrir",
                    systemImage: "safari",
                    items: snapshot.descubrir,
                    emptyText: "Por ahora no encontramos artistas nuevos para tus géneros."
                )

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

    private func mixesSection(
        title: String,
        systemImage: String,
        items: [SearchItem],
        emptyText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
            }

            if items.isEmpty {
                Text(emptyText)
                    .font(.footnote)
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
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider()
                                .overlay(Color.appLine)
                                .padding(.leading, 60)
                        }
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
        }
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

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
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
                .padding(16)
            }
        }
        .navigationTitle(genre.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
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
