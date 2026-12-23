import AVFoundation
import Combine
import Foundation

/// Reproductor independiente para la preescucha de Explorar. No conoce la cola
/// ni el reproductor principal: pausa la música antes de empezar y reproduce
/// 30 segundos a partir del segundo 30 (o desde 0 si el tema es corto).
final class ExplorePreviewPlayer: ObservableObject {
    @Published private(set) var activeVideoID: String?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var player: AVPlayer?
    private var item: AVPlayerItem?
    private var statusObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var startSeconds: Double = 0
    private var didStartPlayback = false

    deinit {
        cleanup()
    }

    func isActive(_ videoID: String) -> Bool {
        activeVideoID == videoID
    }

    func toggle(
        videoID: String,
        duration: Double?,
        configuration: ServerConfiguration,
        pauseMain: () -> Void
    ) {
        if activeVideoID == videoID {
            stop()
            return
        }

        stop()
        pauseMain()
        errorMessage = nil

        guard let url = APIClient.explorePreviewURL(videoID: videoID, configuration: configuration) else {
            errorMessage = "No se pudo preparar la preescucha."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true, options: [])
        } catch {
            errorMessage = "No se pudo activar el audio: \(error.localizedDescription)"
            return
        }

        let start = Self.previewStartSeconds(for: duration)
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.item = item
        self.player = player
        startSeconds = start
        didStartPlayback = false
        activeVideoID = videoID
        isLoading = true

        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak item] observed, _ in
            DispatchQueue.main.async { [weak self, weak item] in
                guard let self = self, let item = item, self.item === item, observed === item else { return }
                switch observed.status {
                case .readyToPlay:
                    self.seekAndPlay(player: player, item: item)
                case .failed:
                    self.fail(with: "No se pudo reproducir la preescucha.")
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self, weak item] time in
            guard let self = self, !self.isLoading else { return }
            let seconds = time.seconds
            guard seconds.isFinite, seconds >= self.startSeconds + 30.0 else { return }
            DispatchQueue.main.async { [weak self, weak item] in
                guard let self = self, let item = item, self.item === item else { return }
                self.stop()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            guard let self = self, let item = item, self.item === item else { return }
            self.stop()
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            guard let self = self, let item = item, self.item === item else { return }
            self.fail(with: "No se pudo reproducir la preescucha.")
        }
    }

    func stop() {
        cleanup()
        activeVideoID = nil
        isLoading = false
        errorMessage = nil
    }

    static func previewStartSeconds(for duration: Double?) -> Double {
        guard let duration = duration, duration.isFinite, duration > 0 else {
            return 30
        }
        return duration < 60 ? 0 : 30
    }

    private func seekAndPlay(player: AVPlayer, item: AVPlayerItem) {
        guard !didStartPlayback, activeVideoID != nil, self.item === item, self.player === player else {
            return
        }
        didStartPlayback = true
        let time = CMTime(seconds: startSeconds, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak item] finished in
            DispatchQueue.main.async {
                guard let self = self,
                      let item = item,
                      self.item === item,
                      self.activeVideoID != nil,
                      finished else {
                    return
                }
                self.isLoading = false
                self.player?.play()
            }
        }
    }

    private func fail(with message: String) {
        cleanup()
        activeVideoID = nil
        isLoading = false
        errorMessage = message
    }

    private func cleanup() {
        statusObservation?.invalidate()
        statusObservation = nil

        if let endObserver = endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failedObserver = failedObserver {
            NotificationCenter.default.removeObserver(failedObserver)
            self.failedObserver = nil
        }
        if let timeObserver = timeObserver, let player = player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        player = nil
        item = nil
    }
}
