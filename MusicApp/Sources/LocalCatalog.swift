import Foundation

/// Copia local de la biblioteca y las listas del servidor.
///
/// Se guarda como un único archivo JSON en Application Support para que la UI
/// pueda navegar sin red. El orden de `tracks` es el de la biblioteca y
/// `listOrders` conserva el orden de los temas dentro de cada lista.
struct CatalogSnapshot: Codable {
    var libraryRevision: Int?
    var lastSyncAt: Date?
    var tracks: [Track] = []
    var lists: [UserList] = []
    var listOrders: [String: [String]] = [:]

    mutating func upsertTrack(_ track: Track) {
        if let index = tracks.firstIndex(where: { $0.id == track.id }) {
            tracks[index] = track
        } else {
            tracks.append(track)
        }
    }

    mutating func removeTrack(id: String) {
        tracks.removeAll { $0.id == id }
        for (key, order) in listOrders {
            listOrders[key] = order.filter { $0 != id }
        }
    }

    mutating func upsertList(_ list: UserList) {
        if let index = lists.firstIndex(where: { $0.id == list.id }) {
            lists[index] = list
        } else {
            lists.append(list)
        }
    }

    mutating func removeList(id: Int) {
        lists.removeAll { $0.id == id }
        listOrders.removeValue(forKey: String(id))
    }

    mutating func setListOrder(listID: Int, trackIDs: [String]) {
        listOrders[String(listID)] = trackIDs
    }

    mutating func sortTracks() {
        tracks.sort { lhs, rhs in
            let left = lhs.added_at ?? ""
            let right = rhs.added_at ?? ""
            if left == right { return lhs.id < rhs.id }
            return left > right
        }
    }
}

final class LocalCatalog: ObservableObject {
    static let shared = LocalCatalog()

    @Published private(set) var tracks: [Track] = []
    @Published private(set) var lists: [UserList] = []
    @Published private(set) var listOrders: [String: [String]] = [:]
    @Published private(set) var libraryRevision: Int?
    @Published private(set) var lastSyncAt: Date?

    private(set) var hasCatalog = false
    private var trackIndex: [String: Track] = [:]
    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent("Catalog", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("catalog.json")
        loadFromDisk()
    }

    // MARK: - Consultas

    func track(id: String) -> Track? {
        trackIndex[id]
    }

    func list(id: Int) -> UserList? {
        lists.first { $0.id == id }
    }

    func trackIDs(inList listID: Int) -> [String] {
        listOrders[String(listID)] ?? []
    }

    func tracks(inList listID: Int) -> [Track] {
        trackIDs(inList: listID).compactMap { trackIndex[$0] }
    }

    func searchTracks(_ query: String) -> [Track] {
        let tokens = fold(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return [] }
        return tracks.filter { track in
            let haystack = fold(
                [track.title, track.artist ?? "", track.album ?? "", track.genre ?? ""]
                    .joined(separator: " ")
            )
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    // MARK: - Persistencia

    func snapshot() -> CatalogSnapshot {
        CatalogSnapshot(
            libraryRevision: libraryRevision,
            lastSyncAt: lastSyncAt,
            tracks: tracks,
            lists: lists,
            listOrders: listOrders
        )
    }

    func apply(_ snapshot: CatalogSnapshot) {
        applyToMemory(snapshot)
        hasCatalog = true
        persist(snapshot)
    }

    func setLibraryRevision(_ revision: Int) {
        guard libraryRevision != revision else { return }
        libraryRevision = revision
        persist(snapshot())
    }

    func upsertList(_ list: UserList) {
        if let index = lists.firstIndex(where: { $0.id == list.id }) {
            lists[index] = list
        } else {
            lists.append(list)
        }
    }

    func removeList(id: Int) {
        lists.removeAll { $0.id == id }
        listOrders.removeValue(forKey: String(id))
    }

    func setListOrder(listID: Int, trackIDs: [String]) {
        listOrders[String(listID)] = trackIDs
    }

    func persistCurrent() {
        persist(snapshot())
    }

    func upsertListAndPersist(_ list: UserList) {
        upsertList(list)
        persist(snapshot())
    }

    func removeListAndPersist(id: Int) {
        removeList(id: id)
        persist(snapshot())
    }

    func setListOrderAndPersist(listID: Int, trackIDs: [String]) {
        setListOrder(listID: listID, trackIDs: trackIDs)
        persist(snapshot())
    }

    private func applyToMemory(_ snapshot: CatalogSnapshot) {
        tracks = snapshot.tracks
        lists = snapshot.lists
        listOrders = snapshot.listOrders
        libraryRevision = snapshot.libraryRevision
        lastSyncAt = snapshot.lastSyncAt
        var index: [String: Track] = [:]
        index.reserveCapacity(snapshot.tracks.count)
        for track in snapshot.tracks {
            index[track.id] = track
        }
        trackIndex = index
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(CatalogSnapshot.self, from: data) else {
            return
        }
        applyToMemory(snapshot)
        hasCatalog = true
    }

    private func persist(_ snapshot: CatalogSnapshot) {
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Si falla la escritura se conserva la copia anterior en memoria.
        }
    }
}
