import Foundation

enum TrackAvailability {
    /// Un tema se puede reproducir si está descargado en el iPhone o si hay
    /// conexión con la PC para transmitirlo.
    static func isPlayable(_ track: Track) -> Bool {
        DownloadsManager.shared.isDownloaded(track.id) || NetworkMonitor.shared.isConnected
    }
}

struct QueueEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let track: Track
    let isManual: Bool

    init(track: Track, isManual: Bool) {
        self.id = UUID()
        self.track = track
        self.isManual = isManual
    }
}

struct PersistedQueueState: Codable {
    let entries: [QueueEntry]
    let contextEntries: [QueueEntry]
    let currentEntryID: UUID?
    let position: Double
    let title: String
    let shuffleEnabled: Bool
    let repeatMode: AudioPlayerModel.RepeatMode
}
