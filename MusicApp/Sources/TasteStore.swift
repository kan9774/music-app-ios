import Combine
import Foundation

/// Datos locales de un tema para gustos y sugerencias futuras.
///
/// La clave estable es `track.id` (el `video_id` de la biblioteca): no depende
/// de si el audio viene del servidor o de una descarga local, y tampoco se
/// modifica al quitar la descarga.
struct TrackTaste: Codable, Equatable, Identifiable {
    let id: String
    var title: String
    var artist: String?
    var album: String?
    var genre: String?
    var isLiked: Bool
    var likedAt: Date?
    var playCount: Int
    var skipCount: Int
    var lastActivityAt: Date?
    /// Última reproducción completa contada (70 % del tema). Se separa de
    /// `lastActivityAt` porque un salteo también actualiza la actividad, pero
    /// no debería hacer que un tema parezca escuchado recientemente.
    var lastPlayedAt: Date?
    var lastSkippedAt: Date?

    init(track: Track) {
        id = Self.stableKey(for: track)
        title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        artist = Self.clean(track.artist)
        album = Self.clean(track.album)
        genre = Self.clean(track.genre)
        isLiked = false
        likedAt = nil
        playCount = 0
        skipCount = 0
        lastActivityAt = nil
        lastPlayedAt = nil
        lastSkippedAt = nil
    }

    /// Fecha de la última escucha. Los archivos viejos de `taste.json` no
    /// tienen `lastPlayedAt`: si el tema tiene reproducciones se usa
    /// `lastActivityAt` como aproximación.
    var lastPlayedDate: Date? {
        if let lastPlayedAt = lastPlayedAt {
            return lastPlayedAt
        }
        return playCount > 0 ? lastActivityAt : nil
    }

    static func stableKey(for track: Track) -> String {
        track.id
    }

    private static func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    mutating func updateMetadata(from track: Track) {
        let cleanTitle = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty {
            title = cleanTitle
        }
        if let artist = Self.clean(track.artist) {
            self.artist = artist
        }
        if let album = Self.clean(track.album) {
            self.album = album
        }
        if let genre = Self.clean(track.genre) {
            self.genre = genre
        }
    }

    /// Reconstruye un tema mínimo con los metadatos guardados (sin portada ni duración).
    func asTrack() -> Track {
        Track(
            id: id,
            title: title,
            artist: artist,
            album: album,
            genre: genre,
            track_number: nil,
            disc_number: nil,
            duration_seconds: nil,
            size_bytes: nil,
            added_at: nil,
            favorite: nil,
            has_cover: nil,
            has_lyrics: nil,
            etag: nil,
            revision: nil
        )
    }
}

private struct TasteSnapshot: Codable {
    var version: Int
    var tracks: [String: TrackTaste]
}

/// Archivo local persistente de gustos y actividad (`Application Support/Gustos/taste.json`).
final class TasteStore: ObservableObject {
    static let shared = TasteStore()

    @Published private(set) var tracks: [String: TrackTaste] = [:]

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent("Gustos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("taste.json")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        load()
    }

    // MARK: - Consultas

    func entry(for trackID: String) -> TrackTaste? {
        tracks[trackID]
    }

    func isLiked(_ trackID: String) -> Bool {
        tracks[trackID]?.isLiked == true
    }

    var likedEntries: [TrackTaste] {
        tracks.values
            .filter { $0.isLiked }
            .sorted { lhs, rhs in
                let left = lhs.likedAt ?? .distantPast
                let right = rhs.likedAt ?? .distantPast
                if left != right {
                    return left > right
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
    }

    var activityEntries: [TrackTaste] {
        tracks.values.sorted { lhs, rhs in
            let left = lhs.lastActivityAt ?? .distantPast
            let right = rhs.lastActivityAt ?? .distantPast
            if left != right {
                return left > right
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    var likedCount: Int {
        tracks.values.filter { $0.isLiked }.count
    }

    var totalPlayCount: Int {
        tracks.values.reduce(0) { $0 + $1.playCount }
    }

    var totalSkipCount: Int {
        tracks.values.reduce(0) { $0 + $1.skipCount }
    }

    // MARK: - Acciones

    func toggleLike(_ track: Track) {
        setLiked(!isLiked(track.id), for: track)
    }

    func setLiked(_ liked: Bool, for track: Track) {
        let id = TrackTaste.stableKey(for: track)
        var updated = tracks
        var entry = updated[id] ?? TrackTaste(track: track)
        entry.updateMetadata(from: track)
        if entry.isLiked != liked || (liked && entry.likedAt == nil) {
            entry.isLiked = liked
            entry.likedAt = liked ? Date() : nil
        }
        updated[id] = entry
        apply(updated)
    }

    func recordPlay(_ track: Track, at date: Date = Date()) {
        mutate(track) { entry in
            entry.playCount += 1
            entry.lastActivityAt = date
            entry.lastPlayedAt = date
        }
    }

    func recordSkip(_ track: Track, at date: Date = Date()) {
        mutate(track) { entry in
            entry.skipCount += 1
            entry.lastActivityAt = date
            entry.lastSkippedAt = date
        }
    }

    /// Actualiza artista/álbum/género de los temas ya registrados cuando la
    /// biblioteca sincroniza metadatos nuevos, sin tocar contadores ni ♥.
    func refreshMetadata(from libraryTracks: [Track]) {
        var updated = tracks
        var changed = false
        for track in libraryTracks {
            guard var entry = updated[track.id] else { continue }
            let previous = entry
            entry.updateMetadata(from: track)
            if entry != previous {
                updated[track.id] = entry
                changed = true
            }
        }
        if changed {
            apply(updated)
        }
    }

    // MARK: - Persistencia

    private func mutate(_ track: Track, _ body: (inout TrackTaste) -> Void) {
        let id = TrackTaste.stableKey(for: track)
        var updated = tracks
        var entry = updated[id] ?? TrackTaste(track: track)
        entry.updateMetadata(from: track)
        body(&entry)
        updated[id] = entry
        apply(updated)
    }

    private func apply(_ updated: [String: TrackTaste]) {
        tracks = updated
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? decoder.decode(TasteSnapshot.self, from: data) else {
            return
        }
        tracks = snapshot.tracks
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let snapshot = TasteSnapshot(version: 1, tracks: tracks)
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Se conserva el estado en memoria aunque falle la escritura.
        }
    }
}
