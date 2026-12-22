import SwiftUI
import UIKit

struct CreatePlaylistFlow: View {
    let configuration: ServerConfiguration
    let onCreated: (UserList) -> Void
    @State private var showNameSheet = false

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                Button {
                    showNameSheet = true
                } label: {
                    HStack(spacing: 12) {
                        Text("Crear playlist")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Spacer()
                        Image(systemName: "music.note")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
        }
        .presentationDetents([.fraction(0.25)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showNameSheet) {
            NamePlaylistSheet(configuration: configuration) { list in
                showNameSheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    onCreated(list)
                }
            }
        }
    }
}

struct NamePlaylistSheet: View {
    let configuration: ServerConfiguration
    let onCreated: (UserList) -> Void
    @ObservedObject private var network = NetworkMonitor.shared
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var isCreating = false
    @State private var errorMessage: String?

    init(configuration: ServerConfiguration, onCreated: @escaping (UserList) -> Void) {
        self.configuration = configuration
        self.onCreated = onCreated
        let suggested = Self.firstFreeName(existing: LocalCatalog.shared.lists.map { $0.name })
        _name = State(initialValue: suggested)
    }

    private static func firstFreeName(existing: [String]) -> String {
        let taken = Set(existing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        var number = 1
        while taken.contains("mi playlist \(number)") {
            number += 1
        }
        return "Mi playlist \(number)"
    }

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 18) {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isCreating)
                    .accessibilityLabel("Cerrar")
                }

                Text("Ponle un nombre a tu playlist")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)

                SelectAllTextField(text: $name, placeholder: "Nombre de la playlist")
                    .frame(height: 24)
                    .appTextFieldStyle()
                    .disabled(isCreating)

                if let errorMessage = errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.appError)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    create()
                } label: {
                    ZStack {
                        if isCreating {
                            ProgressView()
                                .tint(.black)
                        } else {
                            Text("Crear")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.black)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.appAccent)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isCreating || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "El nombre de la playlist no puede estar vacío."
            return
        }
        guard network.isConnected else {
            errorMessage = "Sin conexión con la PC. No se puede crear la playlist."
            return
        }
        isCreating = true
        errorMessage = nil
        Task {
            do {
                let list = try await ListWriteClient(configuration: configuration).createList(name: trimmed)
                await MainActor.run {
                    isCreating = false
                    onCreated(list)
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

struct SelectAllTextField: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String = ""

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.text = text
        field.placeholder = placeholder
        field.textAlignment = .center
        field.textColor = .white
        field.tintColor = UIColor(Color.appAccent)
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.autocorrectionType = .no
        field.autocapitalizationType = .sentences
        field.returnKeyType = .done
        field.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textChanged(_:)),
            for: .editingChanged
        )
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        if uiView.text != text {
            uiView.text = text
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: SelectAllTextField

        init(_ parent: SelectAllTextField) {
            self.parent = parent
        }

        @objc func textChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            DispatchQueue.main.async {
                textField.selectAll(nil)
            }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
}

struct CreatedPlaylistView: View {
    let initialList: UserList
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showAddTracks = false
    @State private var showRenamePrompt = false
    @State private var renameText = ""
    @State private var isRenaming = false
    @State private var errorMessage: String?

    init(initialList: UserList, configuration: ServerConfiguration, player: AudioPlayerModel) {
        self.initialList = initialList
        self.configuration = configuration
        self.player = player
    }

    private var currentList: UserList {
        catalog.list(id: initialList.id) ?? initialList
    }

    private var tracks: [Track] {
        catalog.tracks(inList: initialList.id)
    }

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 0) {
                header
                addButton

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
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showAddTracks) {
            AddTracksToPlaylistSheet(listID: initialList.id, configuration: configuration)
        }
        .alert("Renombrar playlist", isPresented: $showRenamePrompt) {
            TextField("Nombre de la playlist", text: $renameText)
            Button("Cancelar", role: .cancel) {}
            Button("Guardar") {
                rename()
            }
        } message: {
            Text("Escribí el nuevo nombre para la playlist.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(currentList.name)
                .font(.title2.bold())
                .foregroundStyle(.white)
                .lineLimit(2)

            Button {
                renameText = currentList.name
                showRenamePrompt = true
            } label: {
                Image(systemName: "pencil")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!network.isConnected || isRenaming)
            .accessibilityLabel("Renombrar playlist")

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cerrar")
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }

    private var addButton: some View {
        Button {
            showAddTracks = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                Text("Agregar a esta playlist")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var content: some View {
        if tracks.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Text("Esta playlist está vacía.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Tocá \"Agregar a esta playlist\" para sumar temas.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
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
                }

                Text(tracks.count == 1 ? "1 tema" : "\(tracks.count) temas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func rename() {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "El nombre de la playlist no puede estar vacío."
            return
        }
        guard network.isConnected else {
            errorMessage = "Sin conexión con la PC. No se puede renombrar la playlist."
            return
        }
        isRenaming = true
        errorMessage = nil
        Task {
            do {
                _ = try await ListWriteClient(configuration: configuration)
                    .renameList(id: initialList.id, name: trimmed)
                await MainActor.run {
                    isRenaming = false
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isRenaming = false
                    errorMessage = message
                }
            }
        }
    }
}

struct AddTracksToPlaylistSheet: View {
    let listID: Int
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var query = ""
    @State private var pendingIDs: Set<String> = []
    @State private var alertMessage: String?
    @State private var showAlert = false

    private var filteredTracks: [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return catalog.tracks
        }
        return catalog.searchTracks(trimmed)
    }

    private var memberIDs: Set<String> {
        Set(catalog.trackIDs(inList: listID))
    }

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 0) {
                header

                if !network.isConnected {
                    Text("Sin conexión con la PC. No se pueden modificar playlists.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05))
                }

                List {
                    ForEach(filteredTracks) { track in
                        let isAdded = memberIDs.contains(track.id)
                        let isPending = pendingIDs.contains(track.id)
                        HStack(spacing: 12) {
                            CoverImage(
                                track: track,
                                pixelSize: 96,
                                displaySize: 44,
                                configuration: configuration
                            )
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

                            Button {
                                toggle(track)
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(isAdded ? Color.appAccent : Color.white.opacity(0.14))
                                    Image(systemName: isAdded ? "checkmark" : "plus")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(isAdded ? Color.black : Color.white)
                                }
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isPending || !network.isConnected)
                            .accessibilityLabel(isAdded ? "Quitar de la playlist" : "Agregar a la playlist")
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)

                searchBar
            }
        }
        .preferredColorScheme(.dark)
        .alert("No se pudo actualizar la playlist", isPresented: $showAlert) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "Intentá de nuevo.")
        }
    }

    private var header: some View {
        HStack {
            Text("Agregar a esta playlist")
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
            Button("Listo") {
                dismiss()
            }
            .foregroundStyle(Color.appAccent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Buscar canciones", text: $query)
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Limpiar búsqueda")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.appBackground)
    }

    private func toggle(_ track: Track) {
        guard network.isConnected else {
            alertMessage = "Sin conexión con la PC. No se puede modificar la playlist."
            showAlert = true
            return
        }
        guard !pendingIDs.contains(track.id) else { return }

        let wasAdded = memberIDs.contains(track.id)
        let previousOrder = catalog.trackIDs(inList: listID)
        let previousList = catalog.list(id: listID)
        let previousCount = previousList?.track_count ?? previousOrder.count
        let newCount = wasAdded ? max(0, previousCount - 1) : previousCount + 1
        let newOrder: [String]
        if wasAdded {
            newOrder = previousOrder.filter { $0 != track.id }
        } else if previousOrder.contains(track.id) {
            newOrder = previousOrder
        } else {
            newOrder = previousOrder + [track.id]
        }

        // Actualización optimista: la fila cambia antes de esperar al servidor.
        applyLocal(order: newOrder, trackCount: newCount)
        pendingIDs.insert(track.id)

        Task {
            do {
                let client = ListWriteClient(configuration: configuration)
                if wasAdded {
                    _ = try await client.removeTrackFromList(listID: listID, trackID: track.id)
                } else {
                    _ = try await client.addTracks(listID: listID, trackIDs: [track.id])
                }
                await MainActor.run {
                    pendingIDs.remove(track.id)
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    pendingIDs.remove(track.id)
                    if !isPreconditionFailure(error) {
                        rollback(
                            trackID: track.id,
                            wasAdded: wasAdded,
                            previousOrder: previousOrder,
                            previousCount: previousCount,
                            previousETag: previousList?.etag
                        )
                    }
                    alertMessage = message
                    showAlert = true
                }
            }
        }
    }

    private func isPreconditionFailure(_ error: Error) -> Bool {
        guard let writeError = error as? ListWriteError else { return false }
        if case .preconditionFailed(_) = writeError {
            return true
        }
        return false
    }

    private func applyLocal(order: [String], trackCount: Int) {
        catalog.setListOrder(listID: listID, trackIDs: order)
        if let current = catalog.list(id: listID) {
            let updated = UserList(
                id: current.id,
                name: current.name,
                track_count: max(0, trackCount),
                revision: current.revision,
                etag: current.etag,
                created_at: current.created_at,
                updated_at: current.updated_at
            )
            catalog.upsertList(updated)
        }
        catalog.persistCurrent()
    }

    private func rollback(
        trackID: String,
        wasAdded: Bool,
        previousOrder: [String],
        previousCount: Int,
        previousETag: String?
    ) {
        let currentList = catalog.list(id: listID)
        let sameRevision = (currentList?.etag ?? "") == (previousETag ?? "")
        var order = catalog.trackIDs(inList: listID)
        var count = currentList?.track_count ?? previousCount

        if wasAdded {
            order.removeAll { $0 == trackID }
            if sameRevision {
                count = previousCount
            }
        } else {
            if !order.contains(trackID) {
                if let index = previousOrder.firstIndex(of: trackID), index <= order.count {
                    order.insert(trackID, at: index)
                } else {
                    order.append(trackID)
                }
            }
            if sameRevision {
                count = previousCount
            }
        }

        applyLocal(order: order, trackCount: count)
    }
}
