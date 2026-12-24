import SwiftUI

struct TrackPickerView: View {
    @EnvironmentObject private var theme: ThemeStore
    let listID: Int
    let listName: String
    let configuration: ServerConfiguration
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var query = ""
    @State private var selectedIDs: Set<String> = []
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let maxSelection = 500

    private var existingIDs: Set<String> {
        Set(catalog.trackIDs(inList: listID))
    }

    private var filteredTracks: [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return catalog.tracks
        }
        return catalog.searchTracks(trimmed)
    }

    private var canEdit: Bool { network.isConnected }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(spacing: 0) {
                    if !canEdit {
                        Text("Sin conexi?n con la PC. No se pueden agregar temas.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.appSurface)
                    }

                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.appError)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    List {
                        ForEach(filteredTracks) { track in
                            let already = existingIDs.contains(track.id)
                            let isSelected = selectedIDs.contains(track.id)
                            Button {
                                toggle(trackID: track.id, alreadyInList: already)
                            } label: {
                                HStack(spacing: 12) {
                                    CoverImage(track: track, pixelSize: 96, displaySize: 44, configuration: configuration)
                                        .cornerRadius(4)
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
                                    if already {
                                        Text("Agregado")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isSelected ? theme.accent.color : .secondary)
                                            .font(.title3)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(already || isSaving)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.immediately)

                    BottomSearchBar(text: $query, placeholder: "Buscar en la biblioteca")
                }
            }
            .navigationTitle("Agregar temas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                            .tint(theme.accent.color)
                    } else {
                        Button("Agregar (\(selectedIDs.count))") {
                            addSelected()
                        }
                        .disabled(selectedIDs.isEmpty || !canEdit)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func toggle(trackID: String, alreadyInList: Bool) {
        guard !alreadyInList else { return }
        if selectedIDs.contains(trackID) {
            selectedIDs.remove(trackID)
            errorMessage = nil
        } else {
            guard selectedIDs.count < maxSelection else {
                errorMessage = "Pod?s seleccionar hasta \(maxSelection) temas por vez."
                return
            }
            selectedIDs.insert(trackID)
            errorMessage = nil
        }
    }

    private func addSelected() {
        guard canEdit else {
            errorMessage = "Sin conexi?n con la PC. No se pueden agregar temas."
            return
        }
        let ids = filteredSelectionInCatalogOrder()
        guard !ids.isEmpty else { return }
        guard ids.count <= maxSelection else {
            errorMessage = "Pod?s seleccionar hasta \(maxSelection) temas por vez."
            return
        }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                _ = try await client.addTracks(listID: listID, trackIDs: ids)
                await MainActor.run {
                    isSaving = false
                    onDone()
                    dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isSaving = false
                    errorMessage = message
                }
            }
        }
    }

    private func filteredSelectionInCatalogOrder() -> [String] {
        // Mantener el orden de la biblioteca para que el agregado sea predecible.
        let selected = selectedIDs
        return catalog.tracks.compactMap { selected.contains($0.id) ? $0.id : nil }
    }
}
