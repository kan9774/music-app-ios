import Foundation

final class ListsModel: ObservableObject {
    @Published private(set) var lists: [UserList] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let client: APIClient
    private var requestID = UUID()

    init(configuration: ServerConfiguration) {
        self.client = APIClient(configuration: configuration)
    }

    func loadInitialIfNeeded() async {
        if lists.isEmpty && !isLoading {
            await reload()
        }
    }

    @MainActor
    func reload() async {
        let newRequestID = UUID()
        requestID = newRequestID
        isLoading = true
        errorMessage = nil
        do {
            let response = try await client.fetchLists()
            guard requestID == newRequestID else { return }
            lists = response.items
            isLoading = false
        } catch is CancellationError {
            guard requestID == newRequestID else { return }
            isLoading = false
        } catch {
            guard requestID == newRequestID else { return }
            isLoading = false
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

final class ListDetailModel: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var loadMoreErrorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var total = 0

    private let client: APIClient
    private let listID: Int
    private let pageSize = 100
    private var nextOffset = 0
    private var requestID = UUID()

    init(configuration: ServerConfiguration, listID: Int) {
        self.client = APIClient(configuration: configuration)
        self.listID = listID
    }

    func loadInitialIfNeeded() async {
        if tracks.isEmpty && !isLoading {
            await reload()
        }
    }

    @MainActor
    func reload() async {
        let newRequestID = UUID()
        requestID = newRequestID
        isLoading = true
        errorMessage = nil
        loadMoreErrorMessage = nil
        do {
            let page = try await client.fetchListItems(listID: listID, limit: pageSize, offset: 0)
            guard requestID == newRequestID else { return }
            tracks = page.items.map { $0.track }
            total = page.page.total
            hasMore = page.page.has_more
            nextOffset = page.page.next_offset ?? page.items.count
            isLoading = false
        } catch is CancellationError {
            guard requestID == newRequestID else { return }
            isLoading = false
        } catch {
            guard requestID == newRequestID else { return }
            isLoading = false
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    @MainActor
    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        let activeRequestID = requestID
        isLoadingMore = true
        loadMoreErrorMessage = nil
        do {
            let page = try await client.fetchListItems(listID: listID, limit: pageSize, offset: nextOffset)
            guard requestID == activeRequestID else { return }
            let existingIDs = Set(tracks.map { $0.id })
            let newTracks = page.items.map { $0.track }.filter { !existingIDs.contains($0.id) }
            tracks.append(contentsOf: newTracks)
            total = page.page.total
            hasMore = page.page.has_more
            nextOffset = page.page.next_offset ?? (nextOffset + page.items.count)
            isLoadingMore = false
        } catch is CancellationError {
            guard requestID == activeRequestID else { return }
            isLoadingMore = false
        } catch {
            guard requestID == activeRequestID else { return }
            isLoadingMore = false
            loadMoreErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
