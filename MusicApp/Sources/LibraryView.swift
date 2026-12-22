import SwiftUI

enum LibrarySection: Hashable {
    case lists
    case tracks
}

struct LibraryTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @StateObject private var model: LibraryModel
    @StateObject private var listsModel: ListsModel
    @State private var section: LibrarySection = .lists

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
        _model = StateObject(wrappedValue: LibraryModel(configuration: configuration))
        _listsModel = StateObject(wrappedValue: ListsModel(configuration: configuration))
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
        .task {
            await model.loadInitialIfNeeded()
            await listsModel.loadInitialIfNeeded()
        }
    }

    @ViewBuilder
    private var listsContent: some View {
        if listsModel.isLoading && listsModel.lists.isEmpty {
            Spacer()
            ProgressView("Cargando listas…")
                .tint(Color.appAccent)
                .foregroundStyle(.white)
            Spacer()
        } else if let error = listsModel.errorMessage, listsModel.lists.isEmpty {
            Spacer()
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await listsModel.reload() }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
            Spacer()
        } else if listsModel.lists.isEmpty {
            Spacer()
            Text("Todavía no hay listas propias.")
                .foregroundStyle(.secondary)
            Spacer()
        } else {
            List {
                if let error = listsModel.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .listRowBackground(Color.clear)
                }
                ForEach(listsModel.lists) { userList in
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
                await listsModel.reload()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.tracks.isEmpty {
            ProgressView("Cargando biblioteca…")
                .tint(Color.appAccent)
                .foregroundStyle(.white)
        } else if let error = model.errorMessage, model.tracks.isEmpty {
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await model.reload(query: "") }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
        } else if model.tracks.isEmpty {
            Text("No hay temas para mostrar.")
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
                        player.play(
                            tracks: model.tracks,
                            startAt: index,
                            configuration: configuration,
                            title: "Canciones"
                        )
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

struct SearchTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @StateObject private var model: LibraryModel
    @State private var query = ""
    @State private var searchTask: Task<Void, Never>?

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
        _model = StateObject(wrappedValue: LibraryModel(configuration: configuration))
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                content
            }
            .navigationTitle("Buscar")
            .searchable(text: $query, prompt: "Título, artista…")
            .onSubmit(of: .search) {
                runSearch(query)
            }
            .onChange(of: query) { newValue in
                runSearch(newValue)
            }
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

    private func runSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await model.reload(query: trimmed)
        }
    }

    @ViewBuilder
    private var content: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Buscá por título o artista en tu biblioteca.")
                .foregroundStyle(.secondary)
                .padding()
        } else if model.isLoading && model.tracks.isEmpty {
            ProgressView("Buscando…")
                .tint(Color.appAccent)
                .foregroundStyle(.white)
        } else if let error = model.errorMessage, model.tracks.isEmpty {
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appError)
                Button("Reintentar") {
                    runSearch(query)
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
        } else if model.tracks.isEmpty {
            Text("No se encontraron temas.")
                .foregroundStyle(.secondary)
        } else {
            List {
                ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration) {
                        player.play(
                            tracks: model.tracks,
                            startAt: index,
                            configuration: configuration,
                            title: "Buscar"
                        )
                    }
                    .listRowBackground(Color.clear)
                    .onAppear {
                        if index >= model.tracks.count - 3 {
                            Task { await model.loadMore() }
                        }
                    }
                }
                if model.isLoadingMore {
                    ProgressView()
                        .tint(Color.appAccent)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } else if let loadMoreError = model.loadMoreErrorMessage {
                    Text(loadMoreError)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}
