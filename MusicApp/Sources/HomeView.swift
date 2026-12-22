import SwiftUI

final class HomeModel: ObservableObject {
    @Published private(set) var lists: [UserList] = []
    @Published private(set) var latestTracks: [Track] = []
    @Published private(set) var isLoading = false
    @Published private(set) var listsError: String?
    @Published private(set) var tracksError: String?

    private let client: APIClient
    private var requestID = UUID()

    init(configuration: ServerConfiguration) {
        self.client = APIClient(configuration: configuration)
    }

    func loadInitialIfNeeded() async {
        if lists.isEmpty && latestTracks.isEmpty && !isLoading {
            await reload()
        }
    }

    @MainActor
    func reload() async {
        let newRequestID = UUID()
        requestID = newRequestID
        isLoading = true
        listsError = nil
        tracksError = nil

        do {
            let response = try await client.fetchLists()
            guard requestID == newRequestID else { return }
            lists = response.items
        } catch is CancellationError {
            guard requestID == newRequestID else { return }
            isLoading = false
            return
        } catch {
            guard requestID == newRequestID else { return }
            listsError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }

        do {
            let page = try await client.fetchTracks(limit: 10, offset: 0)
            guard requestID == newRequestID else { return }
            latestTracks = page.items
        } catch is CancellationError {
            guard requestID == newRequestID else { return }
            isLoading = false
            return
        } catch {
            guard requestID == newRequestID else { return }
            tracksError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }

        guard requestID == newRequestID else { return }
        isLoading = false
    }
}

struct HomeTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @StateObject private var model: HomeModel
    @ObservedObject private var history = PlayHistory.shared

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
        _model = StateObject(wrappedValue: HomeModel(configuration: configuration))
    }

    private var listenNowTracks: [Track] {
        history.tracks.isEmpty ? model.latestTracks : history.tracks
    }

    private var isUsingHistory: Bool {
        !history.tracks.isEmpty
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        listenNowSection
                        listsSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    await model.reload()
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
        .task {
            await model.loadInitialIfNeeded()
        }
    }

    @ViewBuilder
    private var listenNowSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Escuchar ahora")
                .font(.title2.bold())
                .foregroundStyle(.white)

            if model.isLoading && listenNowTracks.isEmpty {
                ProgressView()
                    .tint(Color.appAccent)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else if let error = model.tracksError, listenNowTracks.isEmpty {
                VStack(spacing: 10) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .multilineTextAlignment(.center)
                    Button("Reintentar") {
                        Task { await model.reload() }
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
                            onRemove: removeAction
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
            Text("Tus listas")
                .font(.title2.bold())
                .foregroundStyle(.white)

            if model.isLoading && model.lists.isEmpty {
                ProgressView()
                    .tint(Color.appAccent)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else if let error = model.listsError, model.lists.isEmpty {
                VStack(spacing: 10) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .multilineTextAlignment(.center)
                    Button("Reintentar") {
                        Task { await model.reload() }
                    }
                    .buttonStyle(CompactButtonStyle())
                }
                .frame(maxWidth: .infinity)
            } else if model.lists.isEmpty {
                Text("Todavía no hay listas propias.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(model.lists) { userList in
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
}

struct ListenNowRow: View {
    let track: Track
    let configuration: ServerConfiguration
    let onTap: () -> Void
    let onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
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

            Menu {
                Button {
                    onTap()
                } label: {
                    Label("Reproducir", systemImage: "play.fill")
                }
                if let onRemove = onRemove {
                    Button(role: .destructive) {
                        onRemove()
                    } label: {
                        Label("Quitar de Escuchar ahora", systemImage: "minus.circle")
                    }
                }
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
    }
}

struct HomeListCard: View {
    let userList: UserList
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @State private var coverTrack: Track?

    private let cardSize: CGFloat = 150

    var body: some View {
        NavigationLink {
            ListDetailView(
                userList: userList,
                configuration: configuration,
                player: player
            )
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.08))
                    if let coverTrack = coverTrack {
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

                Text(userList.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: cardSize, alignment: .leading)

                Text("\(userList.track_count) \(userList.track_count == 1 ? "tema" : "temas")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .task(id: "\(userList.id)-\(userList.revision ?? 0)") {
            let client = APIClient(configuration: configuration)
            if let page = try? await client.fetchListItems(listID: userList.id, limit: 1, offset: 0) {
                coverTrack = page.items.first?.track
            }
        }
    }
}
