import SwiftUI

struct ListDetailView: View {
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
    @State private var isEditingOrder = false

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

    private var downloadedCount: Int {
        tracks.filter { downloads.isDownloaded($0.id) }.count
    }

    private var canEdit: Bool {
        network.isConnected && !isWorking
    }

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                listActions
                if !network.isConnected {
                    offlineNotice
                }
                if let errorMessage = errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                content
            }
        }
        .navigationTitle(currentList.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 12) {
                    if !tracks.isEmpty {
                        Button(isEditingOrder ? "Listo" : "Ordenar") {
                            isEditingOrder.toggle()
                        }
                        .disabled(!network.isConnected || isWorking)
                    }
                    Menu {
                        Button {
                            showTrackPicker = true
                        } label: {
                            Label("Agregar temas", systemImage: "plus")
                        }
                        .disabled(!network.isConnected || isWorking)

                        Button {
                            renameText = currentList.name
                            showRenamePrompt = true
                        } label: {
                            Label("Renombrar", systemImage: "pencil")
                        }
                        .disabled(!network.isConnected || isWorking)

                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("Borrar lista", systemImage: "trash")
                        }
                        .disabled(!network.isConnected || isWorking)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Opciones de la lista")
                }
            }
        }
        .environment(\.editMode, .constant(isEditingOrder ? .active : .inactive))
        .sheet(isPresented: $showTrackPicker) {
            TrackPickerView(
                listID: userList.id,
                listName: currentList.name,
                configuration: configuration,
                onDone: {}
            )
        }
        .alert("Renombrar lista", isPresented: $showRenamePrompt) {
            TextField("Nombre de la lista", text: $renameText)
            Button("Cancelar", role: .cancel) {}
            Button("Guardar") {
                renameList()
            }
        } message: {
            Text("Escrib? el nuevo nombre para la lista.")
        }
        .alert("Borrar lista", isPresented: $showDeleteConfirmation) {
            Button("Borrar lista", role: .destructive) {
                deleteList()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se va a borrar la lista \"\(currentList.name)\". Los temas descargados y la biblioteca no se borran.")
        }
        .alert("Descargar lista", isPresented: $showDownloadAllConfirmation) {
            Button("Descargar") {
                downloads.downloadAll(tracks: tracks)
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se van a descargar \(tracks.count) \(tracks.count == 1 ? "tema" : "temas") de esta lista.")
        }
        .alert("Quitar descargas", isPresented: $showRemoveDownloadsConfirmation) {
            Button("Quitar descargas", role: .destructive) {
                downloads.deleteDownloads(for: tracks.map { $0.id })
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se van a quitar las descargas de los temas de esta lista del dispositivo. La biblioteca del servidor no se modifica.")
        }
    }

    private var listActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(downloadedCount) de \(tracks.count) descargados")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    showDownloadAllConfirmation = true
                } label: {
                    Label("Descargar todo", systemImage: "arrow.down.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(CompactButtonStyle())
                .disabled(tracks.isEmpty)

                Button {
                    showRemoveDownloadsConfirmation = true
                } label: {
                    Text("Quitar descargas")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(downloadedCount > 0 ? Color.appError : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(downloadedCount == 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
    }

    private var offlineNotice: some View {
        Text("Sin conexi?n con la PC. No se pueden agregar, quitar, reordenar, renombrar ni borrar listas.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05))
    }

    @ViewBuilder
    private var content: some View {
        if tracks.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Text("Esta lista est? vac?a.")
                    .foregroundStyle(.secondary)
                if network.isConnected {
                    Button {
                        showTrackPicker = true
                    } label: {
                        Label("Agregar temas", systemImage: "plus")
                    }
                    .buttonStyle(CompactButtonStyle())
                    .disabled(isWorking)
                } else {
                    Text("Conectate a la PC para agregar temas.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .padding()
        } else {
            List {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration) {
                        player.play(
                            tracks: tracks,
                            startAt: index,
                            configuration: configuration,
                            title: currentList.name
                        )
                    }
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if network.isConnected && !isWorking {
                            Button(role: .destructive) {
                                removeTrack(track)
                            } label: {
                                Label("Quitar", systemImage: "trash")
                            }
                        }
                    }
                }
                .onMove { source, destination in
                    moveTracks(from: source, to: destination)
                }
                .moveDisabled(!network.isConnected || isWorking)

                footer
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if !tracks.isEmpty {
            Text("\(tracks.count) temas")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func renameList() {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "El nombre de la lista no puede estar vac?o."
            return
        }
        guard network.isConnected else {
            errorMessage = "Sin conexi?n con la PC. No se puede renombrar la lista."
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
            errorMessage = "Sin conexi?n con la PC. No se puede borrar la lista."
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
            errorMessage = "Sin conexi?n con la PC. No se puede quitar el tema."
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

    private func moveTracks(from source: IndexSet, to destination: Int) {
        guard network.isConnected else {
            errorMessage = "Sin conexi?n con la PC. No se puede reordenar la lista."
            return
        }
        var ids = tracks.map { $0.id }
        ids.move(fromOffsets: source, toOffset: destination)
        // Actualizaci?n optimista local para que el gesto se sienta fluido.
        catalog.setListOrderAndPersist(listID: userList.id, trackIDs: ids)
        isWorking = true
        errorMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                _ = try await client.reorderTracks(listID: userList.id, trackIDs: ids)
                await MainActor.run {
                    isWorking = false
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isWorking = false
                    errorMessage = message
                }
                // Recargar estado real (el cliente ya refresc? en 412; ante otros errores conviene resincronizar).
                _ = try? await ListWriteClient(configuration: configuration).refreshList(listID: userList.id)
            }
        }
    }
}
