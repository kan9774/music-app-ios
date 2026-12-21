import SwiftUI

struct ListsTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @StateObject private var model: ListsModel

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
        _model = StateObject(wrappedValue: ListsModel(configuration: configuration))
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                content
            }
            .navigationTitle("Listas")
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                TabSettingsButton(action: onOpenSettings)
            }
        }
        .navigationViewStyle(.stack)
        .tabPlayerInset(player: player, configuration: configuration, onOpenPlayer: onOpenPlayer)
        .task {
            await model.loadInitialIfNeeded()
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.lists.isEmpty {
            ProgressView("Cargando listas…")
                .tint(Color.appAccent)
                .foregroundStyle(.white)
        } else if let error = model.errorMessage, model.lists.isEmpty {
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await model.reload() }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
        } else if model.lists.isEmpty {
            Text("Todavía no hay listas propias.")
                .foregroundStyle(.secondary)
        } else {
            List {
                if let error = model.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                }
                ForEach(model.lists) { userList in
                    NavigationLink {
                        ListDetailView(
                            userList: userList,
                            configuration: configuration,
                            player: player
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(userList.name)
                                .font(.body)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(userList.track_count) \(userList.track_count == 1 ? "tema" : "temas")")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await model.reload()
            }
        }
    }
}

struct ListDetailView: View {
    let userList: UserList
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @StateObject private var model: ListDetailModel

    init(
        userList: UserList,
        configuration: ServerConfiguration,
        player: AudioPlayerModel
    ) {
        self.userList = userList
        self.configuration = configuration
        self.player = player
        _model = StateObject(
            wrappedValue: ListDetailModel(configuration: configuration, listID: userList.id)
        )
    }

    var body: some View {
        ZStack {
            AppBackground()
            content
        }
        .navigationTitle(userList.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.loadInitialIfNeeded()
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.tracks.isEmpty {
            ProgressView("Cargando temas…")
                .tint(Color.appAccent)
                .foregroundStyle(.white)
        } else if let error = model.errorMessage, model.tracks.isEmpty {
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await model.reload() }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
        } else if model.tracks.isEmpty {
            Text("Esta lista está vacía.")
                .foregroundStyle(.secondary)
        } else {
            List {
                if let error = model.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                }
                ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration) {
                        player.play(tracks: model.tracks, startAt: index, configuration: configuration)
                    }
                    .listRowBackground(Color.clear)
                    .onAppear {
                        if index >= model.tracks.count - 3 {
                            Task { await model.loadMore() }
                        }
                    }
                }
                footer
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.isLoadingMore {
            ProgressView()
                .tint(Color.appAccent)
                .frame(maxWidth: .infinity)
        } else if let loadMoreError = model.loadMoreErrorMessage {
            VStack(spacing: 8) {
                Text(loadMoreError)
                    .font(.footnote)
                    .foregroundStyle(Color.appError)
                    .multilineTextAlignment(.center)
                Button("Reintentar") {
                    Task { await model.loadMore() }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .frame(maxWidth: .infinity)
        } else if model.hasMore {
            Button("Cargar más") {
                Task { await model.loadMore() }
            }
            .buttonStyle(CompactButtonStyle())
            .frame(maxWidth: .infinity)
        } else if model.total > 0 {
            Text("\(model.total) temas")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}
