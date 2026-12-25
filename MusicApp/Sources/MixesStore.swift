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

/// Arma el pedido de «Para vos» por género con los gustos locales. El servidor
/// decide si hay ♥ o reproducciones en ese género (y en su familia) y qué
/// artistas consultar; si no hay gustos responde `sin_gustos` sin consultar
/// YouTube.
enum GenreMixTasteBuilder {
    static func make(genreID: String, from store: TasteStore = .shared) -> GenreMixRequest? {
        let entries = Array(store.tracks.values)
        guard entries.contains(where: { $0.isLiked || $0.playCount > 0 }) else {
            return nil
        }

        let tracks = entries
            .compactMap { entry -> GenreMixTrackInput? in
                guard let genre = clean(entry.genre) else { return nil }
                return GenreMixTrackInput(
                    video_id: entry.id,
                    title: clean(entry.title) ?? "",
                    artist: clean(entry.artist) ?? "",
                    genre: genre,
                    favorite: entry.isLiked,
                    plays: max(0, entry.playCount),
                    skips: max(0, entry.skipCount)
                )
            }
            .sorted { lhs, rhs in
                if lhs.favorite != rhs.favorite {
                    return lhs.favorite && !rhs.favorite
                }
                if lhs.plays != rhs.plays {
                    return lhs.plays > rhs.plays
                }
                if lhs.skips != rhs.skips {
                    return lhs.skips < rhs.skips
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }

        guard !tracks.isEmpty else { return nil }
        return GenreMixRequest(genre: genreID, tracks: Array(tracks.prefix(1000)))
    }

    private static func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Estado de «Para vos» para un género del catálogo de Explorar.
struct GenreMixState: Equatable {
    var response: GenreMixResponse?
    var isRefreshing = false
    var isGenerating = false
    var errorMessage: String?
}

/// «Para vos» por género: se carga solo al entrar al género, como máximo una
/// vez por día UTC y género (el servidor además cachea por token y día).
/// La última lista diaria se guarda en `Application Support/Mixes/` para
/// mostrarla al instante; si no hay gustos en ese género no hay ítems y la
/// tarjeta no se muestra.
final class GenreMixesStore: ObservableObject {
    static let shared = GenreMixesStore()

    @Published private(set) var states: [String: GenreMixState] = [:]

    private let directoryURL: URL
    private var generationTokens: [String: Int] = [:]

    private static let maxGeneratingAttempts = 80
    private static let retryDelayNanoseconds: UInt64 = 2_500_000_000

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent("Mixes", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        directoryURL = directory
        loadSnapshots()
    }

    func items(for genreID: String) -> [SearchItem] {
        guard let response = states[genreID]?.response, response.status == "listo" else {
            return []
        }
        return response.items
    }

    func isLoading(_ genreID: String) -> Bool {
        guard let state = states[genreID] else { return false }
        return state.isRefreshing || state.isGenerating
    }

    func errorMessage(for genreID: String) -> String? {
        guard items(for: genreID).isEmpty else { return nil }
        return states[genreID]?.errorMessage
    }

    @MainActor
    func loadIfNeeded(genreID: String, configuration: ServerConfiguration) async {
        let today = Self.utcDay()
        if let state = states[genreID] {
            if state.isRefreshing || state.isGenerating { return }
            if let response = state.response, response.date == today, response.status == "listo" {
                return
            }
        }
        await load(genreID: genreID, configuration: configuration)
    }

    @MainActor
    func load(genreID: String, configuration: ServerConfiguration) async {
        guard let request = GenreMixTasteBuilder.make(genreID: genreID) else {
            // Sin ♥ ni reproducciones: la tarjeta no se muestra ni se consulta.
            var state = states[genreID] ?? GenreMixState()
            state.response = nil
            state.isRefreshing = false
            state.isGenerating = false
            state.errorMessage = nil
            states[genreID] = state
            return
        }

        if let state = states[genreID], state.isRefreshing || state.isGenerating {
            return
        }

        var state = states[genreID] ?? GenreMixState()
        state.errorMessage = nil
        state.isRefreshing = true
        states[genreID] = state

        generationTokens[genreID, default: 0] += 1
        let token = generationTokens[genreID] ?? 0

        let client = APIClient(configuration: configuration)
        var attempt = 0

        defer {
            if generationTokens[genreID] == token {
                var current = states[genreID] ?? GenreMixState()
                current.isRefreshing = false
                current.isGenerating = false
                states[genreID] = current
            }
        }

        while !Task.isCancelled {
            do {
                let response = try await client.fetchGenreMix(request)
                guard generationTokens[genreID] == token else { return }

                if response.isGenerating {
                    var current = states[genreID] ?? GenreMixState()
                    current.isRefreshing = false
                    current.isGenerating = true
                    states[genreID] = current
                    attempt += 1
                    if attempt >= Self.maxGeneratingAttempts {
                        current.isGenerating = false
                        current.errorMessage = "«Para vos» todavía se está generando en la PC. Probá de nuevo en unos segundos."
                        states[genreID] = current
                        return
                    }
                    try await Task.sleep(nanoseconds: Self.retryDelayNanoseconds)
                    continue
                }

                var current = states[genreID] ?? GenreMixState()
                current.response = response
                current.isRefreshing = false
                current.isGenerating = false
                current.errorMessage = nil
                states[genreID] = current
                saveSnapshot(response, genreID: genreID)
                return
            } catch is CancellationError {
                return
            } catch {
                guard generationTokens[genreID] == token else { return }
                var current = states[genreID] ?? GenreMixState()
                current.isRefreshing = false
                current.isGenerating = false
                // Si ya había una lista del género, se conserva visible.
                current.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                states[genreID] = current
                return
            }
        }
    }

    // MARK: - Persistencia

    private func fileURL(for genreID: String) -> URL {
        let safe = genreID.replacingOccurrences(of: "/", with: "_")
        return directoryURL.appendingPathComponent("genre-\(safe).json")
    }

    private func loadSnapshots() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        let prefix = "genre-"
        for file in files
        where file.lastPathComponent.hasPrefix(prefix) && file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let decoded = try? JSONDecoder().decode(GenreMixResponse.self, from: data),
                  decoded.status == "listo" else {
                continue
            }
            let name = file.deletingPathExtension().lastPathComponent
            let genreID = String(name.dropFirst(prefix.count))
            var state = states[genreID] ?? GenreMixState()
            state.response = decoded
            states[genreID] = state
        }
    }

    private func saveSnapshot(_ response: GenreMixResponse, genreID: String) {
        // `sin_gustos` no se guarda: si el usuario marca un ♥ del género más
        // tarde en el día, al volver a entrar la tarjeta puede aparecer.
        guard response.status == "listo" else { return }
        do {
            let data = try JSONEncoder().encode(response)
            try data.write(to: fileURL(for: genreID), options: .atomic)
        } catch {
            // Se conserva la respuesta en memoria aunque falle la escritura.
        }
    }

    private static func utcDay(_ date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
