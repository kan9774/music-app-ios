import SwiftUI

enum LibrarySection: String, CaseIterable, Identifiable {
    case music = "Música"
    case liked = "Tus me gusta"
    case playlists = "Playlists"
    case albums = "Álbumes"
    case artists = "Artistas"
    case downloaded = "Descargado"

    var id: String { rawValue }
}

struct LibraryTabView: View {
    @EnvironmentObject private var theme: ThemeStore
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var sync: SyncManager
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var taste = TasteStore.shared
    @State private var section: LibrarySection = .music

    private var likedTracks: [Track] {
        taste.likedEntries.map { entry in
            catalog.track(id: entry.id) ?? entry.asTrack()
        }
    }

    private var albums: [CatalogCollection] {
        CatalogGrouping.albums(from: catalog.tracks)
    }

    private var artists: [CatalogCollection] {
        CatalogGrouping.artists(from: catalog.tracks)
    }

    private var downloadedTracks: [Track] {
        catalog.tracks.filter { downloads.isDownloaded($0.id) }
    }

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

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(spacing: 0) {
                    sectionChips
                    content
                }
            }
            .navigationTitle("Tu biblioteca")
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

    private var sectionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibrarySection.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        Text(item.rawValue)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(section == item ? Color.appOnAccent : Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(section == item ? theme.accent.color : Color.appSurfaceElevated)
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
        switch section {
        case .music:
            musicContent
        case .liked:
            likedContent
        case .playlists:
            playlistsContent
        case .albums:
            albumsContent
        case .artists:
            artistsContent
        case .downloaded:
            downloadedContent
        }
    }

    @ViewBuilder
    private var musicContent: some View {
        if catalog.tracks.isEmpty {
            emptyState(message: "Todavía no hay temas en tu biblioteca.")
        } else {
            List {
                ForEach(Array(catalog.tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration, player: player) {
                        player.play(
                            tracks: catalog.tracks,
                            startAt: index,
                            configuration: configuration,
                            title: "Música"
                        )
                    }
                    .listRowBackground(Color.clear)
                }

                Text("\(catalog.tracks.count) \(catalog.tracks.count == 1 ? "tema" : "temas")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await sync.sync(force: true)
            }
        }
    }

    @ViewBuilder
    private var likedContent: some View {
        if likedTracks.isEmpty {
            emptyState(message: "Todavía no marcaste temas con ♥.", showSyncStatus: false)
        } else {
            List {
                NavigationLink {
                    LikedTracksView(configuration: configuration, player: player)
                } label: {
                    LikedTracksLibraryRow(
                        tracks: likedTracks,
                        subtitle: trackCountText(likedTracks.count),
                        configuration: configuration
                    )
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await sync.sync(force: true)
            }
        }
    }

    @ViewBuilder
    private var playlistsContent: some View {
        if catalog.lists.isEmpty {
            emptyState(message: "Todavía no hay playlists propias.")
        } else {
            List {
                ForEach(catalog.lists) { userList in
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
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await sync.sync(force: true)
            }
        }
    }

    @ViewBuilder
    private var albumsContent: some View {
        if albums.isEmpty {
            emptyState(message: "Todavía no hay álbumes en tu biblioteca.", showSyncStatus: catalog.tracks.isEmpty)
        } else {
            List {
                ForEach(albums) { album in
                    NavigationLink {
                        AlbumDetailView(
                            libraryCollection: album,
                            kind: .album,
                            configuration: configuration,
                            player: player,
                            onRefresh: { await sync.sync(force: true) }
                        )
                    } label: {
                        LibraryRow(
                            track: album.coverTrack,
                            title: album.title,
                            subtitle: trackCountText(album.tracks.count),
                            configuration: configuration
                        )
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await sync.sync(force: true)
            }
        }
    }

    @ViewBuilder
    private var artistsContent: some View {
        if artists.isEmpty {
            emptyState(message: "Todavía no hay artistas en tu biblioteca.", showSyncStatus: catalog.tracks.isEmpty)
        } else {
            List {
                ForEach(artists) { artist in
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
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await sync.sync(force: true)
            }
        }
    }

    @ViewBuilder
    private var downloadedContent: some View {
        if catalog.tracks.isEmpty {
            emptyState(message: "Todavía no hay temas en tu biblioteca.")
        } else if downloadedTracks.isEmpty {
            emptyState(message: "No hay temas descargados.", showSyncStatus: false)
        } else {
            List {
                ForEach(Array(downloadedTracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration, player: player) {
                        player.play(
                            tracks: downloadedTracks,
                            startAt: index,
                            configuration: configuration,
                            title: "Descargado"
                        )
                    }
                    .listRowBackground(Color.clear)
                }

                Text("\(downloadedTracks.count) \(downloadedTracks.count == 1 ? "descargado" : "descargados")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await sync.sync(force: true)
            }
        }
    }

    private func emptyState(message: String, showSyncStatus: Bool = true) -> some View {
        VStack(spacing: 12) {
            if showSyncStatus && sync.isSyncing {
                ProgressView()
                    .tint(theme.accent.color)
            } else if showSyncStatus, let error = sync.lastError {
                Text(error)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await sync.sync(force: true) }
                }
                .buttonStyle(CompactButtonStyle())
            } else {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 28)
        .padding(.horizontal, 24)
    }

    private func trackCountText(_ count: Int) -> String {
        count == 1 ? "1 tema" : "\(count) temas"
    }
}

struct PlaylistLibraryRow: View {
    let userList: UserList
    let tracks: [Track]
    let subtitle: String
    let configuration: ServerConfiguration

    var body: some View {
        HStack(spacing: 12) {
            PlaylistCoverView(
                tracks: tracks,
                configuration: configuration,
                displaySize: 56,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(userList.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct LibraryRow: View {
    let track: Track?
    let title: String
    let subtitle: String
    let configuration: ServerConfiguration

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let track = track {
                    CoverImage(
                        track: track,
                        pixelSize: 150,
                        displaySize: 52,
                        configuration: configuration
                    )
                } else {
                    ZStack {
                        Rectangle()
                            .fill(Color.appSurface)
                        Image(systemName: "music.note")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 52, height: 52)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
