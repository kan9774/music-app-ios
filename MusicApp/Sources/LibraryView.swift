import SwiftUI

enum LibrarySection: Hashable {
    case lists
    case tracks
}

struct LibraryTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var sync: SyncManager
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @State private var section: LibrarySection = .lists
    @State private var onlyDownloaded = false

    private var visibleTracks: [Track] {
        guard onlyDownloaded else { return catalog.tracks }
        return catalog.tracks.filter { downloads.isDownloaded($0.id) }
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
                    Picker("Sección", selection: $section) {
                        Text("Listas").tag(LibrarySection.lists)
                        Text("Canciones").tag(LibrarySection.tracks)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                    if section == .lists {
                        listsContent
                    } else {
                        downloadedFilter
                        content
                    }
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

    private var downloadedFilter: some View {
        HStack {
            Button {
                onlyDownloaded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: onlyDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                    Text("Descargado")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(onlyDownloaded ? Color.appBackground : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(onlyDownloaded ? Color.appAccent : Color.white.opacity(0.12))
                )
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var syncStatusView: some View {
        VStack(spacing: 12) {
            if sync.isSyncing {
                ProgressView()
                    .tint(Color.appAccent)
            } else if let error = sync.lastError {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await sync.sync(force: true) }
                }
                .buttonStyle(CompactButtonStyle())
            }
        }
        .padding()
    }

    @ViewBuilder
    private var listsContent: some View {
        if catalog.lists.isEmpty {
            Spacer()
            if sync.isSyncing || sync.lastError != nil {
                syncStatusView
            } else {
                Text("Todavía no hay listas propias.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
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
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(userList.name)
                                    .font(.body)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("\(userList.track_count) \(userList.track_count == 1 ? "tema" : "temas")")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if downloads.isOfflineList(userList.id) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundStyle(Color.appAccent)
                                    .accessibilityLabel("Disponible sin conexión")
                            }
                        }
                        .padding(.vertical, 4)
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
    private var content: some View {
        if catalog.tracks.isEmpty {
            if sync.isSyncing || sync.lastError != nil {
                syncStatusView
            } else {
                Text("No hay temas para mostrar.")
                    .foregroundStyle(.secondary)
            }
        } else if visibleTracks.isEmpty {
            Text("No hay temas descargados.")
                .foregroundStyle(.secondary)
        } else {
            List {
                ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration) {
                        player.play(
                            tracks: visibleTracks,
                            startAt: index,
                            configuration: configuration,
                            title: onlyDownloaded ? "Descargados" : "Canciones"
                        )
                    }
                    .listRowBackground(Color.clear)
                }
                footer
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
    private var footer: some View {
        if !visibleTracks.isEmpty {
            Text(onlyDownloaded ? "\(visibleTracks.count) descargados" : "\(visibleTracks.count) temas")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}

struct SearchTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @ObservedObject private var catalog = LocalCatalog.shared
    @State private var query = ""

    init(
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        onOpenPlayer: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.configuration = configuration
        self.player = player
        self.onOpenPlayer = onOpenPlayer
        self.onOpenSettings = onOpenSettings
    }

    private var results: [Track] {
        catalog.searchTracks(query)
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                content
            }
            .navigationTitle("Buscar")
            .searchable(text: $query, prompt: "Título, artista…")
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
    private var content: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Buscá por título o artista en tu biblioteca.")
                .foregroundStyle(.secondary)
                .padding()
        } else if results.isEmpty {
            Text("No se encontraron temas.")
                .foregroundStyle(.secondary)
        } else {
            List {
                ForEach(Array(results.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration) {
                        player.play(
                            tracks: results,
                            startAt: index,
                            configuration: configuration,
                            title: "Buscar"
                        )
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}
