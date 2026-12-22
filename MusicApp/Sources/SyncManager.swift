import Foundation

/// Sincroniza la biblioteca y las listas del servidor con el catálogo local.
///
/// - Sin catálogo (o con `full_resync`) hace una carga completa paginada.
/// - Con catálogo consulta `GET /api/v1/changes` desde la revisión guardada y
///   sigue `next_since` mientras `has_more` sea verdadero.
final class SyncManager: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published private(set) var lastError: String?

    private let configuration: ServerConfiguration
    private let catalog: LocalCatalog
    private var lastAttemptAt: Date?

    init(configuration: ServerConfiguration, catalog: LocalCatalog = .shared) {
        self.configuration = configuration
        self.catalog = catalog
    }

    @MainActor
    func sync(force: Bool = false) async {
        guard NetworkMonitor.shared.isConnected else { return }
        guard !isSyncing else { return }
        if !force, let last = lastAttemptAt, Date().timeIntervalSince(last) < 2 {
            return
        }
        lastAttemptAt = Date()
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        do {
            let client = APIClient(configuration: configuration)
            if !catalog.hasCatalog || catalog.libraryRevision == nil {
                try await fullSync(client: client)
            } else {
                try await incrementalSync(client: client)
            }
            DownloadsManager.shared.syncOfflineLists(catalog: catalog)
        } catch is CancellationError {
            return
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Sincronización completa

    @MainActor
    private func fullSync(client: APIClient) async throws {
        let oldTrackIDs = Set(catalog.tracks.map { $0.id })
        let oldListIDs = Set(catalog.lists.map { $0.id })
        var allTracks: [Track] = []
        var seenTracks = Set<String>()
        var offset = 0
        var revision: Int?

        while true {
            let page = try await client.fetchTracks(limit: 200, offset: offset)
            if let pageRevision = page.library_revision {
                revision = pageRevision
            }
            for track in page.items where seenTracks.insert(track.id).inserted {
                allTracks.append(track)
            }
            guard page.page.has_more else { break }
            let next = page.page.next_offset ?? (offset + page.items.count)
            if next <= offset || page.items.isEmpty { break }
            offset = next
        }

        let listsResponse = try await client.fetchLists()
        if revision == nil {
            revision = listsResponse.library_revision
        }

        var orders: [String: [String]] = [:]
        for list in listsResponse.items {
            let items = try await fetchAllListItems(client: client, listID: list.id)
            orders[String(list.id)] = items.map { $0.track.id }
        }

        var snapshot = CatalogSnapshot()
        snapshot.libraryRevision = revision ?? 0
        snapshot.lastSyncAt = Date()
        snapshot.tracks = allTracks
        snapshot.lists = listsResponse.items
        snapshot.listOrders = orders
        catalog.apply(snapshot)

        let newTrackIDs = Set(allTracks.map { $0.id })
        let removedTracks = oldTrackIDs.subtracting(newTrackIDs)
        if !removedTracks.isEmpty {
            DownloadsManager.shared.handleServerDeletedTracks(removedTracks)
        }
        let newListIDs = Set(listsResponse.items.map { $0.id })
        let removedLists = oldListIDs.subtracting(newListIDs)
        if !removedLists.isEmpty {
            DownloadsManager.shared.handleDeletedLists(removedLists)
        }
    }

    // MARK: - Sincronización incremental

    @MainActor
    private func incrementalSync(client: APIClient) async throws {
        guard let startRevision = catalog.libraryRevision else {
            try await fullSync(client: client)
            return
        }

        var snapshot = catalog.snapshot()
        var since = startRevision
        var finalRevision = startRevision
        var pages = 0
        var deletedTrackIDs = Set<String>()
        var deletedListIDs = Set<Int>()

        while true {
            pages += 1
            if pages > 500 { break }

            let page = try await client.fetchChanges(since: since, limit: 200)
            if page.full_resync == true {
                try await fullSync(client: client)
                return
            }

            for track in page.tracks ?? [] {
                snapshot.upsertTrack(track)
            }
            for id in page.deleted_track_ids ?? [] {
                snapshot.removeTrack(id: id)
                deletedTrackIDs.insert(id)
            }

            for change in page.lists ?? [] {
                let existing = snapshot.lists.first { $0.id == change.id }
                let etagChanged = existing == nil || (change.etag != nil && existing?.etag != change.etag)
                guard etagChanged else { continue }
                if let list = try await client.fetchList(id: change.id) {
                    snapshot.upsertList(list)
                    let items = try await fetchAllListItems(client: client, listID: change.id)
                    snapshot.setListOrder(listID: change.id, trackIDs: items.map { $0.track.id })
                } else {
                    snapshot.removeList(id: change.id)
                    deletedListIDs.insert(change.id)
                }
            }
            for id in page.deleted_list_ids ?? [] {
                snapshot.removeList(id: id)
                deletedListIDs.insert(id)
            }

            if let pageRevision = page.library_revision {
                finalRevision = pageRevision
            }
            let hasMore = page.has_more ?? false
            let nextSince = page.next_since ?? finalRevision
            if !hasMore { break }
            if nextSince <= since { break }
            since = nextSince
        }

        snapshot.libraryRevision = finalRevision
        snapshot.lastSyncAt = Date()
        snapshot.sortTracks()
        catalog.apply(snapshot)

        if !deletedTrackIDs.isEmpty {
            DownloadsManager.shared.handleServerDeletedTracks(deletedTrackIDs)
        }
        if !deletedListIDs.isEmpty {
            DownloadsManager.shared.handleDeletedLists(deletedListIDs)
        }
    }

    @MainActor
    private func fetchAllListItems(client: APIClient, listID: Int) async throws -> [ListItem] {
        var result: [ListItem] = []
        var seen = Set<String>()
        var offset = 0

        while true {
            let page = try await client.fetchListItems(listID: listID, limit: 500, offset: offset)
            for item in page.items where seen.insert(item.track.id).inserted {
                result.append(item)
            }
            guard page.page.has_more else { break }
            let next = page.page.next_offset ?? (offset + page.items.count)
            if next <= offset || page.items.isEmpty { break }
            offset = next
        }
        return result
    }
}
