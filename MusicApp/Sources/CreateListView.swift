import SwiftUI

struct CreateTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var showNamePrompt = false
    @State private var newListName = ""
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var createdList: UserList?
    @State private var navigateToCreated = false

    private var canEdit: Bool { network.isConnected }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(alignment: .leading, spacing: 16) {
                    Text("Cre? una lista para organizar tus temas.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    Button {
                        newListName = ""
                        errorMessage = nil
                        showNamePrompt = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color.appAccent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lista nueva")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text("Eleg? un nombre y agreg? temas.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .background(Color.white.opacity(0.06))
                        .cornerRadius(12)
                        .padding(.horizontal, 16)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEdit || isCreating)
                    .opacity((!canEdit || isCreating) ? 0.5 : 1)

                    if !canEdit {
                        Text("Conectate a la PC para crear o editar listas.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                    }

                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.appError)
                            .padding(.horizontal, 16)
                    }

                    if isCreating {
                        ProgressView("Creando lista?")
                            .tint(Color.appAccent)
                            .padding(.horizontal, 16)
                    }

                    NavigationLink(isActive: $navigateToCreated) {
                        if let list = createdList {
                            ListDetailView(
                                userList: list,
                                configuration: configuration,
                                player: player
                            )
                        } else {
                            EmptyView()
                        }
                    } label: {
                        EmptyView()
                    }
                    .hidden()

                    Spacer()
                }
            }
            .navigationTitle("Crear")
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                TabSettingsButton(action: onOpenSettings)
            }
            .alert("Lista nueva", isPresented: $showNamePrompt) {
                TextField("Nombre de la lista", text: $newListName)
                Button("Cancelar", role: .cancel) {}
                Button("Crear") {
                    createList()
                }
            } message: {
                Text("Escrib? un nombre para la lista.")
            }
        }
        .navigationViewStyle(.stack)
        .tabPlayerInset(player: player, configuration: configuration, onOpenPlayer: onOpenPlayer)
    }

    private func createList() {
        let name = newListName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "El nombre de la lista no puede estar vac?o."
            return
        }
        guard canEdit else {
            errorMessage = "Conectate a la PC para crear listas."
            return
        }
        isCreating = true
        errorMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                let list = try await client.createList(name: name)
                await MainActor.run {
                    isCreating = false
                    createdList = list
                    navigateToCreated = true
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isCreating = false
                    errorMessage = message
                }
            }
        }
    }
}
