import SwiftUI

struct AddToListSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    let tracks: [Track]
    let configuration: ServerConfiguration
    let onAdded: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var showNewListPrompt = false
    @State private var newListName = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?

    init(
        tracks: [Track],
        configuration: ServerConfiguration,
        onAdded: (() -> Void)? = nil
    ) {
        self.tracks = tracks
        self.configuration = configuration
        self.onAdded = onAdded
    }

    init(
        track: Track,
        configuration: ServerConfiguration,
        onAdded: (() -> Void)? = nil
    ) {
        self.init(tracks: [track], configuration: configuration, onAdded: onAdded)
    }

    private var trackIDs: [String] {
        tracks.map { $0.id }
    }

    private var canEdit: Bool { network.isConnected }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                List {
                    Section {
                        Button {
                            newListName = ""
                            showNewListPrompt = true
                        } label: {
                            Label("Playlist nueva", systemImage: "plus")
                        }
                        .disabled(!canEdit || isWorking)
                    }

                    Section("Tus playlists") {
                        if catalog.lists.isEmpty {
                            Text("No hay playlists todavía.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(catalog.lists) { list in
                                Button {
                                    addToExistingList(list)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(list.name)
                                                .foregroundStyle(.white)
                                            Text("\(list.track_count) \(list.track_count == 1 ? "tema" : "temas")")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if isWorking {
                                            ProgressView()
                                                .tint(theme.accent.color)
                                        }
                                    }
                                }
                                .disabled(!canEdit || isWorking)
                            }
                        }
                    }

                    if let errorMessage = errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(Color.appError)
                        }
                    }
                    if let infoMessage = infoMessage {
                        Section {
                            Text(infoMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !canEdit {
                        Section {
                            Text("Sin conexión con la PC. No se pueden modificar playlists.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Agregar a playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                        .disabled(isWorking)
                }
            }
            .alert("Playlist nueva", isPresented: $showNewListPrompt) {
                TextField("Nombre de la playlist", text: $newListName)
                Button("Cancelar", role: .cancel) {}
                Button("Crear y agregar") {
                    createAndAdd()
                }
            } message: {
                if tracks.count == 1, let track = tracks.first {
                    Text("Se va a crear la playlist y se va a agregar \"\(track.title)\".")
                } else {
                    Text("Se va a crear la playlist y se van a agregar \(tracks.count) temas.")
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func addToExistingList(_ list: UserList) {
        guard canEdit, !trackIDs.isEmpty else { return }
        isWorking = true
        errorMessage = nil
        infoMessage = nil
        let ids = trackIDs
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                let result = try await client.addTracks(listID: list.id, trackIDs: ids)
                await MainActor.run {
                    isWorking = false
                    if !result.added.isEmpty {
                        onAdded?()
                        dismiss()
                    } else if ids.count == 1 {
                        infoMessage = "Este tema ya estaba en \"\(list.name)\"."
                    } else {
                        infoMessage = "Los temas ya estaban en \"\(list.name)\"."
                    }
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

    private func createAndAdd() {
        let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "El nombre de la playlist no puede estar vacío."
            return
        }
        guard canEdit, !trackIDs.isEmpty else { return }
        isWorking = true
        errorMessage = nil
        infoMessage = nil
        let ids = trackIDs
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                let list = try await client.createList(name: name)
                _ = try await client.addTracks(listID: list.id, trackIDs: ids)
                await MainActor.run {
                    isWorking = false
                    onAdded?()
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
}
