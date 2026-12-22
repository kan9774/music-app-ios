import Foundation

/// Tiempo de reproducción separado del reproductor principal para que solo
/// la barra de progreso y la letra se actualicen durante la reproducción.
final class PlaybackClock: ObservableObject {
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0

    private let minimumPublishInterval: TimeInterval = 0.25
    private var lastTimePublish: TimeInterval = 0

    /// Actualiza el tiempo durante la reproducción como máximo 4 veces por segundo.
    func updateTime(_ value: Double) {
        guard value != currentTime else { return }
        let now = Date().timeIntervalSinceReferenceDate
        guard now - lastTimePublish >= minimumPublishInterval else { return }
        lastTimePublish = now
        currentTime = value
    }

    /// Actualiza el tiempo de forma inmediata (seek, reinicio o fin de tema).
    func setTime(_ value: Double) {
        lastTimePublish = Date().timeIntervalSinceReferenceDate
        guard value != currentTime else { return }
        currentTime = value
    }

    func setDuration(_ value: Double) {
        guard value != duration else { return }
        duration = value
    }

    func reset(time: Double = 0, duration: Double) {
        lastTimePublish = Date().timeIntervalSinceReferenceDate
        if currentTime != time {
            currentTime = time
        }
        setDuration(duration)
    }
}
