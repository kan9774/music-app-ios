import SwiftUI

struct LibraryView: View {
    let configuration: ServerConfiguration
    @ObservedObject var session: AppSession
    @StateObject private var model: LibraryModel
    @StateObject private var player = AudioPlayerModel()
    @State private var searchText = ""
    @State private var showPlayer = false

    init(configuration: ServerConfiguration, session: AppSession) {
        self.configuration = configuration
        _session = ObservedObject(wrappedValue: session)
        _model = StateObject(wrappedValue: LibraryModel(configuration: configuration))
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                searchBar
                if let error = model.errorMessage, !model.tracks.isEmpty {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
                content
                MiniPlayerBar(player: player, configuration: configuration) {
                    showPlayer = true
                }
            }
            .navigationTitle("Biblioteca")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Conexión") {
                        session.disconnect()
                    }
                }
            }
            .sheet(isPresented: $showPlayer) {
                PlayerView(player: player, configuration: configuration)
            }
        }
        .navigationViewStyle(.stack)
        .task {
            await model.loadInitialIfNeeded()
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("Buscar título, artista…", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    Task { await model.reload(query: searchText) }
                }
            Button("Buscar") {
                Task { await model.reload(query: searchText) }
            }
            .disabled(model.isLoading)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.tracks.isEmpty {
            Spacer()
            ProgressView("Cargando biblioteca…")
            Spacer()
        } else if let error = model.errorMessage, model.tracks.isEmpty {
            Spacer()
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await model.reload(query: searchText) }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            Spacer()
        } else if model.tracks.isEmpty {
            Spacer()
            Text("No hay temas para mostrar.")
                .foregroundStyle(.secondary)
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let info = session.serverInfo, let serverName = info.server_name, !serverName.isEmpty {
                        Text("Servidor: \(serverName)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .padding(.bottom, 4)
                    }
                    ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, configuration: configuration) {
                            player.play(tracks: model.tracks, startAt: index, configuration: configuration)
                        }
                        .onAppear {
                            if index >= model.tracks.count - 3 {
                                Task { await model.loadMore() }
                            }
                        }
                        if index < model.tracks.count - 1 {
                            Divider()
                                .padding(.leading, 76)
                        }
                    }
                    listFooter
                }
            }
        }
    }

    @ViewBuilder
    private var listFooter: some View {
        if model.isLoadingMore {
            ProgressView()
                .padding()
        } else if let loadMoreError = model.loadMoreErrorMessage {
            VStack(spacing: 8) {
                Text(loadMoreError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                Button("Reintentar") {
                    Task { await model.loadMore() }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        } else if model.hasMore {
            Button("Cargar más") {
                Task { await model.loadMore() }
            }
            .padding()
        } else {
            Text("\(model.total) temas")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
        }
    }
}

private struct TrackRow: View {
    let track: Track
    let configuration: ServerConfiguration
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                CoverImage(track: track, pixelSize: 96, displaySize: 56, configuration: configuration)
                    .cornerRadius(6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body)
                        .lineLimit(1)
                    Text(track.displayArtist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let album = track.album, !album.isEmpty {
                        Text(album)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let duration = track.duration_seconds {
                    Text(duration.formattedDuration)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
