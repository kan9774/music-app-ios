import SwiftUI

struct AddToListSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    let track: Track
    let configuration: ServerConfiguration

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var showNewListPrompt = false
    @State private var newListName = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?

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
                Text("Se va a crear la playlist y se va a agregar \"\(track.title)\".")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func addToExistingList(_ list: UserList) {
        guard canEdit else { return }
        isWorking = true
        errorMessage = nil
        infoMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                let result = try await client.addTracks(listID: list.id, trackIDs: [track.id])
                await MainActor.run {
                    isWorking = false
                    if result.added.contains(track.id) {
                        dismiss()
                    } else {
                        infoMessage = "Este tema ya estaba en \"\(list.name)\"."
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
        guard canEdit else { return }
        isWorking = true
        errorMessage = nil
        infoMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                let list = try await client.createList(name: name)
                _ = try await client.addTracks(listID: list.id, trackIDs: [track.id])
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
}
