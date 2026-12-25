import Combine
import Foundation

/// Arma el resumen de gustos que espera `POST /api/v1/mixes` a partir de lo que
/// el usuario escuchó, marcó con ♥ y salteó en este iPhone.
enum MixesTasteSummaryBuilder {
    static func make(from store: TasteStore = .shared) -> MixesRequest? {
        let entries = Array(store.tracks.values)

        struct ArtistTotals {
            var favorite = false
            var plays = 0
        }

        var artistsByName: [String: ArtistTotals] = [:]
        var genresByPlays: [String: Int] = [:]

        for entry in entries {
            if let artist = clean(entry.artist), entry.isLiked || entry.playCount > 0 {
                var totals = artistsByName[artist] ?? ArtistTotals()
                totals.favorite = totals.favorite || entry.isLiked
                totals.plays += max(0, entry.playCount)
                artistsByName[artist] = totals
            }
            if let genre = clean(entry.genre), entry.playCount > 0 {
                genresByPlays[genre, default: 0] += entry.playCount
            }
        }

        let artists = artistsByName
            .map { name, totals in
                MixArtistInput(name: name, favorite: totals.favorite, plays: totals.plays)
            }
            .sorted { lhs, rhs in
                if lhs.favorite != rhs.favorite {
                    return lhs.favorite && !rhs.favorite
                }
                if lhs.plays != rhs.plays {
                    return lhs.plays > rhs.plays
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            .prefix(10)

        let genres = genresByPlays
            .map { name, plays in
                MixGenreInput(name: name, plays: plays)
            }
            .sorted { lhs, rhs in
                if lhs.plays != rhs.plays {
                    return lhs.plays > rhs.plays
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            .prefix(8)

        let skipped = entries
            .filter { $0.skipCount > 0 }
            .sorted { lhs, rhs in
                let left = lhs.lastSkippedAt ?? .distantPast
                let right = rhs.lastSkippedAt ?? .distantPast
                if left != right {
                    return left > right
                }
                if lhs.skipCount != rhs.skipCount {
                    return lhs.skipCount > rhs.skipCount
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            .prefix(30)
            .map { entry in
                MixSkippedInput(videoID: entry.id, title: entry.title, artist: clean(entry.artist))
            }

        guard !artists.isEmpty || !genres.isEmpty else { return nil }
        return MixesRequest(
            artists: Array(artists),
            genres: Array(genres),
            skipped: Array(skipped)
        )
    }

    private static func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Última respuesta lista de mixes y el estado del pedido en curso.
///
/// La respuesta se guarda en `Application Support/Mixes/mixes.json` para
/// mostrarla apenas se abre Explorar, aunque todavía no haya red. Si la PC
/// responde `generando`, se repite el `POST` en segundo plano sin bloquear la
/// pantalla y se conserva la respuesta anterior hasta que haya una nueva.
final class MixesStore: ObservableObject {
    static let shared = MixesStore()

    @Published private(set) var snapshot: MixesResponse?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isGenerating = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var needsTaste = false

    private let fileURL: URL
    private var loadGeneration = 0

    private static let maxGeneratingAttempts = 80
    private static let retryDelayNanoseconds: UInt64 = 2_500_000_000

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent("Mixes", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("mixes.json")
        loadSnapshot()
    }

    @MainActor
    func load(configuration: ServerConfiguration) async {
        guard !isRefreshing, !isGenerating else { return }

        guard let summary = MixesTasteSummaryBuilder.make() else {
            needsTaste = snapshot == nil
            errorMessage = nil
            return
        }

        needsTaste = false
        errorMessage = nil
        isRefreshing = true
        loadGeneration += 1
        let generation = loadGeneration

        defer {
            if generation == loadGeneration {
                isRefreshing = false
                isGenerating = false
            }
        }

        let client = APIClient(configuration: configuration)
        var attempt = 0

        while !Task.isCancelled {
            do {
                let response = try await client.fetchMixes(summary)
                guard generation == loadGeneration else { return }

                if response.isGenerating {
                    isRefreshing = false
                    isGenerating = true
                    attempt += 1
                    if attempt >= Self.maxGeneratingAttempts {
                        isGenerating = false
                        errorMessage = "Los mixes todavía se están generando en la PC. Probá de nuevo en unos segundos."
                        return
                    }
                    try await Task.sleep(nanoseconds: Self.retryDelayNanoseconds)
                    continue
                }

                isRefreshing = false
                isGenerating = false
                snapshot = response
                saveSnapshot(response)
                return
            } catch is CancellationError {
                return
            } catch {
                guard generation == loadGeneration else { return }
                isRefreshing = false
                isGenerating = false
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                return
            }
        }
    }

    // MARK: - Persistencia

    private func loadSnapshot() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(MixesResponse.self, from: data),
              !decoded.isGenerating else {
            return
        }
        snapshot = decoded
    }

    private func saveSnapshot(_ response: MixesResponse) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(response)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Se conserva la respuesta en memoria aunque falle la escritura.
        }
    }
}
