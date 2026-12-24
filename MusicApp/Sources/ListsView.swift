import SwiftUI

struct ListDetailView: View {
    @EnvironmentObject private var theme: ThemeStore
    let userList: UserList
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @Environment(\.dismiss) private var dismiss

    @State private var showTrackPicker = false
    @State private var showRenamePrompt = false
    @State private var renameText = ""
    @State private var showDeleteConfirmation = false
    @State private var showDownloadAllConfirmation = false
    @State private var showRemoveDownloadsConfirmation = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var artworkColor: Color?

    init(
        userList: UserList,
        configuration: ServerConfiguration,
        player: AudioPlayerModel
    ) {
        self.userList = userList
        self.configuration = configuration
        self.player = player
    }

    private var currentList: UserList {
        catalog.list(id: userList.id) ?? userList
    }

    private var tracks: [Track] {
        catalog.tracks(inList: userList.id)
    }

    private var coverTrack: Track? {
        tracks.first { $0.has_cover != false }
    }

    private var coverKey: String {
        guard let track = coverTrack else { return "none" }
        return "\(configuration.baseURL.absoluteString)|\(track.id)|\(track.revision ?? 0)|\(tracks.count)"
    }

    private var downloadedCount: Int {
        tracks.filter { downloads.isDownloaded($0.id) }.count
    }

    private var allTracksDownloaded: Bool {
        !tracks.isEmpty && downloadedCount == tracks.count
    }

    private var subtitleText: String {
        tracks.count == 1 ? "1 tema" : "\(tracks.count) temas"
    }

    var body: some View {
        ZStack {
            SpotifyDetailBackground(color: artworkColor)

            List {
                heroSection

                if !network.isConnected {
                    offlineNotice
                }

                if let errorMessage = errorMessage {
                    errorNotice(errorMessage)
                }

                if tracks.isEmpty {
                    emptyState
                } else {
                    trackRows
                    footer
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: coverKey) {
            await loadArtworkColor()
        }
        .sheet(isPresented: $showTrackPicker) {
            TrackPickerView(
                listID: userList.id,
                listName: currentList.name,
                configuration: configuration,
                onDone: {}
            )
        }
        .alert("Renombrar playlist", isPresented: $showRenamePrompt) {
            TextField("Nombre de la playlist", text: $renameText)
            Button("Cancelar", role: .cancel) {}
            Button("Guardar") {
                renameList()
            }
        } message: {
            Text("Escribí el nuevo nombre para la playlist.")
        }
        .alert("Borrar playlist", isPresented: $showDeleteConfirmation) {
            Button("Borrar playlist", role: .destructive) {
                deleteList()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se va a borrar la playlist \"\(currentList.name)\". Los temas descargados y la biblioteca no se borran.")
        }
        .alert("Descargar playlist", isPresented: $showDownloadAllConfirmation) {
            Button("Descargar") {
                downloads.downloadAll(tracks: tracks)
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se van a descargar \(tracks.count) \(tracks.count == 1 ? "tema" : "temas") de esta playlist.")
        }
        .alert("Quitar descargas", isPresented: $showRemoveDownloadsConfirmation) {
            Button("Quitar descargas", role: .destructive) {
                downloads.deleteDownloads(for: tracks.map { $0.id })
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se van a quitar las descargas de los temas de esta playlist del dispositivo. La biblioteca del servidor no se modifica.")
        }
    }

    private var heroSection: some View {
        DetailHeroHeader(title: currentList.name, subtitle: subtitleText) {
            PlaylistCoverView(
                tracks: tracks,
                configuration: configuration,
                displaySize: 230,
                cornerRadius: 12
            )
        } actions: {
            actionsRow
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 12, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var actionsRow: some View {
        HStack(spacing: 18) {
            Button {
                showDownloadAllConfirmation = true
            } label: {
                Image(systemName: allTracksDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(allTracksDownloaded ? Color.appSuccess : Color.white.opacity(0.9))
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(tracks.isEmpty || allTracksDownloaded || !network.isConnected)
            .accessibilityLabel("Descargar playlist")

            Menu {
                playlistMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Opciones de la playlist")

            Spacer(minLength: 8)

            DetailShufflePlayButtons(
                player: player,
                canPlay: !tracks.isEmpty,
                onShuffle: {
                    guard !tracks.isEmpty else { return }
                    player.playShuffled(
                        tracks: tracks,
                        configuration: configuration,
                        title: currentList.name
                    )
                },
                onPlay: {
                    guard !tracks.isEmpty else { return }
                    player.play(
                        tracks: tracks,
                        startAt: 0,
                        configuration: configuration,
                        title: currentList.name
                    )
                }
            )
        }
    }

    @ViewBuilder
    private var playlistMenuItems: some View {
        Button {
            showTrackPicker = true
        } label: {
            Label("Agregar temas", systemImage: "text.badge.plus")
        }
        .disabled(!network.isConnected || isWorking)

        Button {
            renameText = currentList.name
            showRenamePrompt = true
        } label: {
            Label("Renombrar", systemImage: "pencil")
        }
        .disabled(!network.isConnected || isWorking)

        Divider()

        Button {
            showDownloadAllConfirmation = true
        } label: {
            Label("Descargar todo", systemImage: "arrow.down.circle")
        }
        .disabled(tracks.isEmpty || allTracksDownloaded || !network.isConnected)

        Button(role: .destructive) {
            showRemoveDownloadsConfirmation = true
        } label: {
            Label("Quitar descargas de esta playlist", systemImage: "trash")
        }
        .disabled(downloadedCount == 0)

        Divider()

        Button(role: .destructive) {
            showDeleteConfirmation = true
        } label: {
            Label("Borrar playlist", systemImage: "trash")
        }
        .disabled(!network.isConnected || isWorking)
    }

    private var offlineNotice: some View {
        Text("Sin conexión con la PC. No se pueden agregar, quitar, renombrar ni borrar playlists.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
    }

    private func errorNotice(_ message: String) -> some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(Color.appError)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text("Esta playlist está vacía.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if network.isConnected {
                Button {
                    showTrackPicker = true
                } label: {
                    Label("Agregar temas", systemImage: "text.badge.plus")
                }
                .buttonStyle(CompactButtonStyle())
                .disabled(isWorking)
            } else {
                Text("Conectate a la PC para agregar temas.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private var trackRows: some View {
        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
            TrackRow(
                track: track,
                configuration: configuration,
                player: player,
                swipeToRemove: swipeRemoveAction(for: track)
            ) {
                player.play(
                    tracks: tracks,
                    startAt: index,
                    configuration: configuration,
                    title: currentList.name
                )
            }
            .listRowBackground(Color.clear)
        }
    }

    private func swipeRemoveAction(for track: Track) -> (() -> Void)? {
        guard network.isConnected && !isWorking else { return nil }
        return { removeTrack(track) }
    }

    @ViewBuilder
    private var footer: some View {
        if !tracks.isEmpty {
            Text(subtitleText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
        }
    }

    @MainActor
    private func loadArtworkColor() async {
        guard let track = coverTrack else {
            artworkColor = nil
            return
        }
        let color = await CoverCache.shared.averageColor(
            for: track,
            size: 300,
            configuration: configuration
        )
        guard !Task.isCancelled else { return }
        artworkColor = color
    }

    private func renameList() {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "El nombre de la playlist no puede estar vacío."
            return
        }
        guard network.isConnected else {
            errorMessage = "Sin conexión con la PC. No se puede renombrar la playlist."
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                _ = try await client.renameList(id: userList.id, name: name)
                await MainActor.run {
                    isWorking = false
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isWorking = false
                    errorMessage = message
                }
            }
        }
    }

    private func deleteList() {
        guard network.isConnected else {
            errorMessage = "Sin conexión con la PC. No se puede borrar la playlist."
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                try await client.deleteList(id: userList.id)
                await MainActor.run {
                    isWorking = false
                    dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isWorking = false
                    errorMessage = message
                }
            }
        }
    }

    private func removeTrack(_ track: Track) {
        guard network.isConnected else {
            errorMessage = "Sin conexión con la PC. No se puede quitar el tema."
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                _ = try await client.removeTrackFromList(listID: userList.id, trackID: track.id)
                await MainActor.run {
                    isWorking = false
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isWorking = false
                    errorMessage = message
                }
            }
        }
    }
}
