import Foundation

final class PlayHistory: ObservableObject {
    static let shared = PlayHistory()

    private let storageKey = "playHistory.tracks"
    private let maxCount = 10

    @Published private(set) var tracks: [Track] = []

    private init() {
        load()
    }

    func record(_ track: Track) {
        var updated = tracks.filter { $0.id != track.id }
        updated.insert(track, at: 0)
        if updated.count > maxCount {
            updated = Array(updated.prefix(maxCount))
        }
        guard updated != tracks else { return }
        tracks = updated
        save()
    }

    func remove(_ track: Track) {
        let updated = tracks.filter { $0.id != track.id }
        guard updated != tracks else { return }
        tracks = updated
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        tracks = Array(decoded.prefix(maxCount))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
