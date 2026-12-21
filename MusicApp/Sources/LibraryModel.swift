import Foundation

final class LibraryModel: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var loadMoreErrorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var total = 0

    private let configuration: ServerConfiguration
    private let client: APIClient
    private let pageSize = 50
    private var nextOffset = 0
    private var currentQuery = ""
    private var requestID = UUID()

    init(configuration: ServerConfiguration) {
        self.configuration = configuration
        self.client = APIClient(configuration: configuration)
    }

    func loadInitialIfNeeded() async {
        if tracks.isEmpty && !isLoading {
            await reload(query: currentQuery)
        }
    }

    @MainActor
    func reload(query: String) async {
        let newRequestID = UUID()
        requestID = newRequestID
        currentQuery = query
        isLoading = true
        errorMessage = nil
        loadMoreErrorMessage = nil

        do {
            let page = try await client.fetchTracks(limit: pageSize, offset: 0, query: query)
            guard requestID == newRequestID else { return }
            tracks = page.items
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
            let page = try await client.fetchTracks(limit: pageSize, offset: nextOffset, query: currentQuery)
            guard requestID == activeRequestID else { return }
            let existingIDs = Set(tracks.map { $0.id })
            let newItems = page.items.filter { !existingIDs.contains($0.id) }
            tracks.append(contentsOf: newItems)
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

extension Double {
    var formattedDuration: String {
        guard isFinite, self >= 0 else { return "--:--" }
        let totalSeconds = Int(rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
