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
    @State private var musicQuery = ""
    @State private var isSelectingMusic = false
    @State private var selectedMusicIDs: Set<String> = []
    @State private var showAddTracksToList = false
    @State private var addToPlaylistTracks: [Track] = []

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

    private var trimmedMusicQuery: String {
        musicQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var musicTracks: [Track] {
        trimmedMusicQuery.isEmpty ? catalog.tracks : catalog.searchTracks(trimmedMusicQuery)
    }

    private var selectedMusicTracks: [Track] {
        catalog.tracks.filter { selectedMusicIDs.contains($0.id) }
    }

    private var allVisibleMusicSelected: Bool {
        !musicTracks.isEmpty && musicTracks.allSatisfy { selectedMusicIDs.contains($0.id) }
    }

    private var canAddSelectedToQueue: Bool {
        selectedMusicTracks.contains { TrackAvailability.isPlayable($0) }
    }

    private var canDownloadSelectedToPhone: Bool {
        selectedMusicTracks.contains { !downloads.isDownloaded($0.id) }
    }

    private var musicSelectionCountText: String {
        let count = selectedMusicTracks.count
        return count == 1 ? "1 seleccionado" : "\(count) seleccionados"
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
        .onChange(of: section) { newSection in
            if newSection != .music {
                finishMusicSelection()
            }
        }
        .sheet(isPresented: $showAddTracksToList, onDismiss: {
            addToPlaylistTracks = []
        }) {
            AddToListSheet(tracks: addToPlaylistTracks, configuration: configuration) {
                finishMusicSelection()
            }
        }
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
            VStack(spacing: 0) {
                TopSearchBar(
                    text: $musicQuery,
                    placeholder: "Buscar por título, artista o álbum"
                )
                musicSelectionHeader

                List {
                    if musicTracks.isEmpty {
                        Text("No se encontraron temas en tu biblioteca.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    } else if isSelectingMusic {
                        ForEach(musicTracks) { track in
                            musicSelectionRow(track)
                        }
                    } else {
                        ForEach(Array(musicTracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, configuration: configuration, player: player) {
                                player.play(
                                    tracks: musicTracks,
                                    startAt: index,
                                    configuration: configuration,
                                    title: "Música"
                                )
                            }
                            .listRowBackground(Color.clear)
                        }
                    }

                    if !musicTracks.isEmpty {
                        Text("\(musicTracks.count) \(musicTracks.count == 1 ? "tema" : "temas")")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .refreshable {
                    await sync.sync(force: true)
                }

                if isSelectingMusic {
                    musicSelectionBar
                }
            }
        }
    }

    private var musicSelectionHeader: some View {
        HStack(spacing: 12) {
            if isSelectingMusic {
                Button(allVisibleMusicSelected ? "Deseleccionar todo" : "Seleccionar todo") {
                    toggleSelectAllMusic()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
                .disabled(musicTracks.isEmpty)

                Spacer(minLength: 8)

                Text(musicSelectionCountText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button("Cancelar") {
                    finishMusicSelection()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
            } else {
                Spacer(minLength: 0)

                Button("Seleccionar") {
                    isSelectingMusic = true
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
                .disabled(musicTracks.isEmpty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.appBackground)
    }

    private func musicSelectionRow(_ track: Track) -> some View {
        let isSelected = selectedMusicIDs.contains(track.id)
        return Button {
            toggleMusicSelection(track.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? theme.accent.color : Color.secondary)
                    .frame(width: 28)

                CoverImage(track: track, pixelSize: 96, displaySize: 48, configuration: configuration)
                    .cornerRadius(4)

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

                if let duration = track.duration_seconds {
                    Text(duration.formattedDuration)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .accessibilityLabel("\(track.title). \(isSelected ? "Seleccionado" : "No seleccionado")")
    }

    private var musicSelectionBar: some View {
        HStack(spacing: 0) {
            musicSelectionAction(
                title: "Agregar a la cola",
                systemImage: "plus.circle",
                enabled: canAddSelectedToQueue
            ) {
                addSelectedToQueue()
            }

            musicSelectionAction(
                title: "Descargar al celular",
                systemImage: "arrow.down.circle",
                enabled: canDownloadSelectedToPhone
            ) {
                downloadSelectedToPhone()
            }

            musicSelectionAction(
                title: "Agregar a playlist",
                systemImage: "text.badge.plus",
                enabled: !selectedMusicTracks.isEmpty
            ) {
                addToPlaylistTracks = selectedMusicTracks
                showAddTracksToList = true
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(Color.appSurface)
        .overlay(alignment: .top) {
            Divider()
                .overlay(Color.appLine)
        }
    }

    private func musicSelectionAction(
        title: String,
        systemImage: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(enabled ? theme.accent.color : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    private func toggleMusicSelection(_ id: String) {
        if selectedMusicIDs.contains(id) {
            selectedMusicIDs.remove(id)
        } else {
            selectedMusicIDs.insert(id)
        }
    }

    private func toggleSelectAllMusic() {
        let visibleIDs = Set(musicTracks.map { $0.id })
        if allVisibleMusicSelected {
            selectedMusicIDs.subtract(visibleIDs)
        } else {
            selectedMusicIDs.formUnion(visibleIDs)
        }
    }

    private func finishMusicSelection() {
        isSelectingMusic = false
        selectedMusicIDs.removeAll()
    }

    private func addSelectedToQueue() {
        let tracks = selectedMusicTracks
        guard !tracks.isEmpty else { return }
        for track in tracks {
            player.addToQueue(track, configuration: configuration)
        }
        finishMusicSelection()
    }

    private func downloadSelectedToPhone() {
        let tracks = selectedMusicTracks
        guard !tracks.isEmpty else { return }
        downloads.downloadAll(tracks: tracks)
        finishMusicSelection()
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
