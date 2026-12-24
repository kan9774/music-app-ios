import SwiftUI

struct HomeTabView: View {
    @EnvironmentObject private var theme: ThemeStore
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var sync: SyncManager
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var history = PlayHistory.shared
    @ObservedObject private var taste = TasteStore.shared

    init(
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        sync: SyncManager,
        onOpenPlayer: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.configuration = configuration
        self.player = player
        self.sync = sync
        self.onOpenPlayer = onOpenPlayer
        self.onOpenSettings = onOpenSettings
    }

    private var listenNowTracks: [Track] {
        history.tracks.isEmpty ? Array(catalog.tracks.prefix(10)) : history.tracks
    }

    private var isUsingHistory: Bool {
        !history.tracks.isEmpty
    }

    private var localMixes: [LocalMix] {
        LocalMixBuilder.build(library: catalog.tracks, taste: taste.tracks)
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        mixesSection
                        listenNowSection
                        listsSection
                        albumsSection
                        genresSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    await sync.sync(force: true)
                }
            }
            .navigationTitle("Inicio")
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                TabSettingsButton(action: onOpenSettings)
            }
        }
        .navigationViewStyle(.stack)
        .tabPlayerInset(player: player, configuration: configuration, onOpenPlayer: onOpenPlayer)
    }

    @ViewBuilder
    private var mixesSection: some View {
        let mixes = localMixes
        if !mixes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Tus mezclas")
                    .font(.title2.bold())
                    .foregroundStyle(.white)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(mixes) { mix in
                            NavigationLink {
                                LocalMixDetailView(
                                    mix: mix,
                                    configuration: configuration,
                                    player: player
                                )
                            } label: {
                                LocalMixCard(mix: mix)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    @ViewBuilder
    private var listenNowSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Escuchar ahora")
                .font(.title2.bold())
                .foregroundStyle(.white)

            if listenNowTracks.isEmpty && sync.isSyncing {
                ProgressView()
                    .tint(theme.accent.color)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else if let error = sync.lastError, listenNowTracks.isEmpty {
                VStack(spacing: 10) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .multilineTextAlignment(.center)
                    Button("Reintentar") {
                        Task { await sync.sync(force: true) }
                    }
                    .buttonStyle(CompactButtonStyle())
                }
                .frame(maxWidth: .infinity)
            } else if listenNowTracks.isEmpty {
                Text("Todavía no agregaste temas a tu biblioteca.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(listenNowTracks.enumerated()), id: \.element.id) { index, track in
                        let removeAction: (() -> Void)? = isUsingHistory
                            ? { PlayHistory.shared.remove(track) }
                            : nil
                        ListenNowRow(
                            track: track,
                            configuration: configuration,
                            onTap: {
                                player.play(
                                    tracks: listenNowTracks,
                                    startAt: index,
                                    configuration: configuration,
                                    title: "Escuchar ahora"
                                )
                            },
                            onRemove: removeAction,
                            onPlayNext: {
                                player.playNext(track, configuration: configuration)
                            },
                            onAddToQueue: {
                                player.addToQueue(track, configuration: configuration)
                            }
                        )
                        if index < listenNowTracks.count - 1 {
                            Divider()
                                .overlay(Color.appLine)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var listsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tus playlists")
                .font(.title2.bold())
                .foregroundStyle(.white)

            if catalog.lists.isEmpty && sync.isSyncing {
                ProgressView()
                    .tint(theme.accent.color)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else if let error = sync.lastError, catalog.lists.isEmpty {
                VStack(spacing: 10) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .multilineTextAlignment(.center)
                    Button("Reintentar") {
                        Task { await sync.sync(force: true) }
                    }
                    .buttonStyle(CompactButtonStyle())
                }
                .frame(maxWidth: .infinity)
            } else if catalog.lists.isEmpty {
                Text("Todavía no hay playlists propias.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(catalog.lists) { userList in
                            HomeListCard(
                                userList: userList,
                                configuration: configuration,
                                player: player
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    @ViewBuilder
    private var albumsSection: some View {
        collectionSection(
            title: "Álbumes",
            collections: CatalogGrouping.albums(from: catalog.tracks),
            kind: .album,
            emptyMessage: "Todavía no hay álbumes en tu biblioteca."
        )
    }

    @ViewBuilder
    private var genresSection: some View {
        collectionSection(
            title: "Géneros",
            collections: CatalogGrouping.genres(from: catalog.tracks),
            kind: .genre,
            emptyMessage: "Todavía no hay géneros en tu biblioteca."
        )
    }

    private func collectionSection(
        title: String,
        collections: [CatalogCollection],
        kind: LibraryCollectionKind,
        emptyMessage: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.white)

            if collections.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(collections) { collection in
                            HomeCollectionCard(
                                collection: collection,
                                kind: kind,
                                configuration: configuration,
                                player: player,
                                onRefresh: { await sync.sync(force: true) }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

struct ListenNowRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let track: Track
    let configuration: ServerConfiguration
    let onTap: () -> Void
    let onRemove: (() -> Void)?
    let onPlayNext: () -> Void
    let onAddToQueue: () -> Void
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @ObservedObject private var taste = TasteStore.shared
    @State private var showAddToList = false
    @State private var dragOffset: CGFloat = 0

    private var canPlay: Bool {
        downloads.isDownloaded(track.id) || network.isConnected
    }

    private var downloadStatus: TrackDownloadStatus {
        DownloadStatusResolver.status(for: track)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if dragOffset > 0 {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(theme.accent.color)
                    .padding(.leading, 10)
                    .opacity(min(Double(dragOffset / 64), 1))
            }

            HStack(spacing: 8) {
                Button(action: onTap) {
                    HStack(spacing: 12) {
                        CoverImage(track: track, pixelSize: 96, displaySize: 48, configuration: configuration)
                            .cornerRadius(6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.body)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track.displayArtist)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canPlay)
                .opacity(canPlay ? 1 : 0.45)

                DownloadStatusControl(status: downloadStatus, showLabel: false) {
                    DownloadStatusAction.perform(for: track, status: downloadStatus)
                }

                Menu {
                    Button {
                        taste.toggleLike(track)
                    } label: {
                        Label(
                            taste.isLiked(track.id) ? "Quitar de Me gusta" : "Me gusta",
                            systemImage: taste.isLiked(track.id) ? "heart.fill" : "heart"
                        )
                    }
                    Divider()
                    Button {
                        onPlayNext()
                    } label: {
                        Label("Reproducir a continuación", systemImage: "arrow.right.circle")
                    }
                    .disabled(!canPlay)
                    Button {
                        onAddToQueue()
                    } label: {
                        Label("Agregar a la cola", systemImage: "plus.circle")
                    }
                    .disabled(!canPlay)
                    Divider()
                    Button {
                        onTap()
                    } label: {
                        Label("Reproducir", systemImage: "play.fill")
                    }
                    Button {
                        showAddToList = true
                    } label: {
                        Label("Agregar a playlist", systemImage: "text.badge.plus")
                    }
                    if let onRemove = onRemove {
                        Button(role: .destructive) {
                            onRemove()
                        } label: {
                            Label("Quitar de Escuchar ahora", systemImage: "minus.circle")
                        }
                    }
                    Divider()
                    TrackDownloadMenuItems(track: track)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Opciones de \(track.title)")
            }
            .padding(.vertical, 4)
            .offset(x: dragOffset)
        }
        .simultaneousGesture(swipeGesture)
        .sheet(isPresented: $showAddToList) {
            AddToListSheet(track: track, configuration: configuration)
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onChanged { value in
                guard canPlay else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                guard dx > 0, abs(dx) > abs(dy) * 1.4 else { return }
                dragOffset = min(dx, 96)
            }
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                let shouldQueue = canPlay
                    && dragOffset >= 64
                    && dx > 0
                    && abs(dx) > abs(dy)
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                    dragOffset = 0
                }
                if shouldQueue {
                    onAddToQueue()
                }
            }
    }
}

struct HomeCollectionCard: View {
    let collection: CatalogCollection
    let kind: LibraryCollectionKind
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onRefresh: () async -> Void

    private let cardSize: CGFloat = 150

    var body: some View {
        NavigationLink {
            AlbumDetailView(
                libraryCollection: collection,
                kind: kind,
                configuration: configuration,
                player: player,
                onRefresh: onRefresh
            )
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.appSurface)
                    if kind == .genre {
                        PlaylistCoverView(
                            tracks: collection.tracks,
                            configuration: configuration,
                            displaySize: cardSize,
                            cornerRadius: 8
                        )
                    } else if let coverTrack = collection.coverTrack {
                        CoverImage(
                            track: coverTrack,
                            pixelSize: 300,
                            displaySize: cardSize,
                            configuration: configuration
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "music.note")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: cardSize, height: cardSize)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                Text(collection.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: cardSize, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

struct HomeListCard: View {
    let userList: UserList
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject private var catalog = LocalCatalog.shared

    private var tracks: [Track] {
        catalog.tracks(inList: userList.id)
    }

    var body: some View {
        NavigationLink {
            ListDetailView(
                userList: userList,
                configuration: configuration,
                player: player
            )
        } label: {
            HStack(spacing: 10) {
                PlaylistCoverView(
                    tracks: tracks,
                    configuration: configuration,
                    displaySize: 56,
                    cornerRadius: 6
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(userList.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text("\(userList.track_count) \(userList.track_count == 1 ? "tema" : "temas")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .frame(width: 220, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Mezclas de Inicio

struct LocalMixCard: View {
    let mix: LocalMix

    private let cardSize: CGFloat = 160

    private var colors: [Color] {
        if mix.id.hasPrefix("genero-") {
            return [Color(hex: 0x2E83FF), Color(hex: 0x0D2B57)]
        }
        if mix.id == "hace-rato" {
            return [Color(hex: 0x7A3FC7), Color(hex: 0x2A114A)]
        }
        return [Color(hex: 0xFF5522), Color(hex: 0x5A1600)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)

                Image(systemName: mix.systemImage)
                    .font(.system(size: 58, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.16))
                    .padding(14)

                VStack(alignment: .leading, spacing: 4) {
                    Spacer(minLength: 0)
                    Text(mix.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(mix.tracks.count) \(mix.tracks.count == 1 ? "tema" : "temas")")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(width: cardSize, height: cardSize)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.appLine, lineWidth: 1)
            )

            Text(mix.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: cardSize, alignment: .leading)
        }
        .contentShape(Rectangle())
    }
}

struct LocalMixDetailView: View {
    @EnvironmentObject private var theme: ThemeStore
    let mix: LocalMix
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject private var catalog = LocalCatalog.shared

    private var tracks: [Track] {
        mix.tracks.map { catalog.track(id: $0.id) ?? $0 }
    }

    private var colors: [Color] {
        if mix.id.hasPrefix("genero-") {
            return [Color(hex: 0x2E83FF), Color(hex: 0x0D2B57)]
        }
        if mix.id == "hace-rato" {
            return [Color(hex: 0x7A3FC7), Color(hex: 0x2A114A)]
        }
        return [Color(hex: 0xFF5522), Color(hex: 0x5A1600)]
    }

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    playButton

                    VStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            ListenNowRow(
                                track: track,
                                configuration: configuration,
                                onTap: {
                                    player.play(
                                        tracks: tracks,
                                        startAt: index,
                                        configuration: configuration,
                                        title: mix.title
                                    )
                                },
                                onRemove: nil,
                                onPlayNext: {
                                    player.playNext(track, configuration: configuration)
                                },
                                onAddToQueue: {
                                    player.addToQueue(track, configuration: configuration)
                                }
                            )
                            if index < tracks.count - 1 {
                                Divider()
                                    .overlay(Color.appLine)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle(mix.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var header: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)

            Image(systemName: mix.systemImage)
                .font(.system(size: 96, weight: .semibold))
                .foregroundStyle(.white.opacity(0.15))
                .padding(18)

            VStack(alignment: .leading, spacing: 6) {
                Spacer(minLength: 0)
                Text(mix.title)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .lineLimit(3)
                Text(mix.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(3)
                Text("\(tracks.count) \(tracks.count == 1 ? "tema" : "temas")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 170, alignment: .bottomLeading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }

    private var playButton: some View {
        Button {
            guard !tracks.isEmpty else { return }
            player.play(
                tracks: tracks,
                startAt: 0,
                configuration: configuration,
                title: mix.title
            )
        } label: {
            Label("Reproducir", systemImage: "play.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(CompactButtonStyle())
        .disabled(tracks.isEmpty)
    }
}
