import SwiftUI

struct LibraryView: View {
    let configuration: ServerConfiguration
    @ObservedObject var session: AppSession
    @StateObject private var model: LibraryModel
    @StateObject private var player = AudioPlayerModel()
    @State private var searchText = ""
    @State private var showPlayer = false
    @State private var showSettings = false

    init(configuration: ServerConfiguration, session: AppSession) {
        self.configuration = configuration
        _session = ObservedObject(wrappedValue: session)
        _model = StateObject(wrappedValue: LibraryModel(configuration: configuration))
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()

                VStack(spacing: 0) {
                    searchBar
                    if let error = model.errorMessage, !model.tracks.isEmpty {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Color.appLine)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .padding(.bottom, 8)
                    }
                    content
                    MiniPlayerBar(player: player, configuration: configuration) {
                        showPlayer = true
                    }
                }
            }
            .navigationTitle("Biblioteca")
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showPlayer) {
                PlayerView(player: player, configuration: configuration)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(session: session)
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
                .textFieldStyle(.plain)
                .appTextFieldStyle()
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    Task { await model.reload(query: searchText) }
                }
            Button("Buscar") {
                Task { await model.reload(query: searchText) }
            }
            .buttonStyle(CompactButtonStyle())
            .disabled(model.isLoading)
            .opacity(model.isLoading ? 0.6 : 1.0)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.tracks.isEmpty {
            Spacer()
            ProgressView("Cargando biblioteca…")
                .tint(Color.appAccent)
                .foregroundStyle(.white)
            Spacer()
        } else if let error = model.errorMessage, model.tracks.isEmpty {
            Spacer()
            VStack(spacing: 12) {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.appLine)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reintentar") {
                    Task { await model.reload(query: searchText) }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
            Spacer()
        } else if model.tracks.isEmpty {
            Spacer()
            Text("No hay temas para mostrar.")
                .foregroundStyle(.white.opacity(0.7))
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let info = session.serverInfo, let serverName = info.server_name, !serverName.isEmpty {
                        Text("Servidor: \(serverName)")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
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
                            Rectangle()
                                .fill(Color.appLine)
                                .frame(height: 1)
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
                .tint(Color.appAccent)
                .padding()
        } else if let loadMoreError = model.loadMoreErrorMessage {
            VStack(spacing: 8) {
                Text(loadMoreError)
                    .font(.footnote)
                    .foregroundStyle(Color.appLine)
                    .multilineTextAlignment(.center)
                Button("Reintentar") {
                    Task { await model.loadMore() }
                }
                .buttonStyle(CompactButtonStyle())
            }
            .padding()
        } else if model.hasMore {
            Button("Cargar más") {
                Task { await model.loadMore() }
            }
            .buttonStyle(CompactButtonStyle())
            .padding()
        } else {
            Text("\(model.total) temas")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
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
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.displayArtist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                    if let album = track.album, !album.isEmpty {
                        Text(album)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let duration = track.duration_seconds {
                    Text(duration.formattedDuration)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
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
