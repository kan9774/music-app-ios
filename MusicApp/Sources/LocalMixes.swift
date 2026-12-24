import Foundation

/// Una mezcla armada en el iPhone con temas que ya están en la biblioteca
/// local. No necesita red: se recalcula a partir de `LocalCatalog` y
/// `TasteStore` cada vez que cambia alguno de los dos.
struct LocalMix: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    let tracks: [Track]
}

/// Motor local de las mezclas de Inicio.
///
/// - `tu-mix`: ♥ + temas más escuchados, con los salteos como resta.
/// - `genero-…`: el género principal según lo que el usuario escucha, con sus
///   temas mejor rankeados.
/// - `hace-rato`: temas que el usuario ya escuchó alguna vez pero cuya última
///   reproducción fue hace más de `longTimeNoListenDays` días.
enum LocalMixBuilder {
    static let maxTracks = 20
    static let longTimeNoListenDays = 14

    private struct ScoredTrack {
        let track: Track
        let index: Int
        let liked: Bool
        let plays: Int
        let skips: Int
        let score: Double
    }

    private struct GenreStats {
        var displayName: String
        var score: Double = 0
        var trackCount: Int = 0
        var hasTaste: Bool = false
    }

    static func build(
        library: [Track],
        taste: [String: TrackTaste],
        now: Date = Date()
    ) -> [LocalMix] {
        guard !library.isEmpty else { return [] }

        var mixes: [LocalMix] = [makeTuMix(library: library, taste: taste)]
        if let genreMix = makeMainGenreMix(library: library, taste: taste) {
            mixes.append(genreMix)
        }
        if let oldMix = makeLongTimeNoListenMix(library: library, taste: taste, now: now) {
            mixes.append(oldMix)
        }
        return mixes
    }

    // MARK: - Tu mix

    private static func makeTuMix(
        library: [Track],
        taste: [String: TrackTaste]
    ) -> LocalMix {
        let hasTaste = library.contains { track in
            guard let entry = taste[track.id] else { return false }
            return entry.isLiked || entry.playCount > 0 || entry.skipCount > 0
        }

        let tracks: [Track]
        if hasTaste {
            let scored = library.enumerated().map { index, track in
                score(track, index: index, taste: taste)
            }
            let preferred = scored.filter { !isDiscouraged($0) }
            let pool = preferred.isEmpty ? scored : preferred
            tracks = Array(ranked(pool).prefix(maxTracks).map(\.track))
        } else {
            tracks = Array(library.prefix(maxTracks))
        }

        return LocalMix(
            id: "tu-mix",
            title: "Tu mix",
            subtitle: hasTaste ? "Tus ♥ y lo que más escuchás" : "Un poco de tu biblioteca para arrancar",
            systemImage: "heart.fill",
            tracks: tracks
        )
    }

    // MARK: - Género principal

    private static func makeMainGenreMix(
        library: [Track],
        taste: [String: TrackTaste]
    ) -> LocalMix? {
        var stats: [String: GenreStats] = [:]
        for (index, track) in library.enumerated() {
            guard let genre = cleanGenre(track.genre) else { continue }
            let key = fold(genre)
            let item = score(track, index: index, taste: taste)
            var current = stats[key] ?? GenreStats(displayName: genre)
            current.score += 1.0
                + (item.liked ? 12.0 : 0.0)
                + Double(item.plays) * 3.0
                - Double(item.skips) * 2.0
            current.trackCount += 1
            if item.liked || item.plays > 0 || item.skips > 0 {
                current.hasTaste = true
            }
            stats[key] = current
        }

        guard let mainGenre = stats.max(by: { lhs, rhs in
            if lhs.value.score != rhs.value.score {
                return lhs.value.score < rhs.value.score
            }
            if lhs.value.trackCount != rhs.value.trackCount {
                return lhs.value.trackCount < rhs.value.trackCount
            }
            return lhs.value.displayName.localizedStandardCompare(rhs.value.displayName) == .orderedAscending
        }) else {
            return nil
        }

        let genreKey = mainGenre.key
        let genreTracks = library.enumerated().filter { _, track in
            guard let genre = cleanGenre(track.genre) else { return false }
            return fold(genre) == genreKey
        }

        let tracks: [Track]
        if mainGenre.value.hasTaste {
            let scored = genreTracks.map { index, track in
                score(track, index: index, taste: taste)
            }
            let preferred = scored.filter { !isDiscouraged($0) }
            let pool = preferred.isEmpty ? scored : preferred
            tracks = Array(ranked(pool).prefix(maxTracks).map(\.track))
        } else {
            tracks = Array(genreTracks.prefix(maxTracks).map { $0.element })
        }

        guard !tracks.isEmpty else { return nil }
        return LocalMix(
            id: "genero-\(genreKey)",
            title: "Mix de \(mainGenre.value.displayName)",
            subtitle: mainGenre.value.hasTaste
                ? "Tu género principal, según lo que más escuchás"
                : "Tu género principal",
            systemImage: "music.note.list",
            tracks: tracks
        )
    }

    // MARK: - Hace rato que no escuchás

    private static func makeLongTimeNoListenMix(
        library: [Track],
        taste: [String: TrackTaste],
        now: Date
    ) -> LocalMix? {
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -longTimeNoListenDays,
            to: now
        ) ?? now

        var candidates: [(track: Track, lastPlayed: Date, index: Int)] = []
        for (index, track) in library.enumerated() {
            guard let entry = taste[track.id], let lastPlayed = entry.lastPlayedDate else {
                continue
            }
            guard lastPlayed <= cutoff else { continue }
            // Un tema que se salteó mucho más de lo que se escuchó no vuelve
            // a aparecer salvo que el usuario lo haya marcado con ♥.
            if !entry.isLiked, entry.skipCount >= 2, entry.skipCount > entry.playCount {
                continue
            }
            candidates.append((track, lastPlayed, index))
        }

        guard !candidates.isEmpty else { return nil }
        candidates.sort { lhs, rhs in
            if lhs.lastPlayed != rhs.lastPlayed {
                return lhs.lastPlayed < rhs.lastPlayed
            }
            return lhs.index < rhs.index
        }

        return LocalMix(
            id: "hace-rato",
            title: "Hace rato que no escuchás",
            subtitle: "Temas que no aparecen hace más de \(longTimeNoListenDays) días",
            systemImage: "clock.arrow.circlepath",
            tracks: Array(candidates.prefix(maxTracks).map(\.track))
        )
    }

    // MARK: - Gustos

    private static func score(
        _ track: Track,
        index: Int,
        taste: [String: TrackTaste]
    ) -> ScoredTrack {
        let entry = taste[track.id]
        let liked = entry?.isLiked == true
        let plays = entry?.playCount ?? 0
        let skips = entry?.skipCount ?? 0
        let score = (liked ? 30.0 : 0.0)
            + Double(plays) * 5.0
            - Double(skips) * 4.0
        return ScoredTrack(
            track: track,
            index: index,
            liked: liked,
            plays: plays,
            skips: skips,
            score: score
        )
    }

    private static func isDiscouraged(_ item: ScoredTrack) -> Bool {
        !item.liked && item.skips >= 2 && item.skips > item.plays
    }

    private static func ranked(_ items: [ScoredTrack]) -> [ScoredTrack] {
        items.sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.plays != rhs.plays {
                return lhs.plays > rhs.plays
            }
            if lhs.liked != rhs.liked {
                return lhs.liked && !rhs.liked
            }
            return lhs.index < rhs.index
        }
    }

    // MARK: - Texto

    private static func cleanGenre(_ raw: String?) -> String? {
        let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty else { return nil }
        if value.compare("Sin clasificar", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            return nil
        }
        return value
    }

    private static func fold(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }
}
