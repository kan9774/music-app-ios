import AVFoundation
import Foundation
import MediaPlayer

final class AudioPlayerModel: ObservableObject {
    enum PlaybackState: Equatable {
        case idle
        case loading
        case playing
        case paused
        case error(String)
    }

    @Published private(set) var state: PlaybackState = .idle

    private var player: AVPlayer?
    private var currentItem: AVPlayerItem?
    private var statusObservation: NSKeyValueObservation?
    private var currentURLString = ""

    private var remoteCommandsConfigured = false
    private var playCommandTarget: Any?
    private var pauseCommandTarget: Any?

    init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(playerDidFinish(_:)),
            name: .AVPlayerItemDidPlayToEndTime,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        statusObservation?.invalidate()
        let center = MPRemoteCommandCenter.shared()
        if let playCommandTarget {
            center.playCommand.removeTarget(playCommandTarget)
        }
        if let pauseCommandTarget {
            center.pauseCommand.removeTarget(pauseCommandTarget)
        }
    }

    func toggle(urlString: String) {
        switch state {
        case .playing:
            pause()
        case .paused:
            if urlString.trimmingCharacters(in: .whitespacesAndNewlines) == currentURLString {
                resume()
            } else {
                play(urlString: urlString)
            }
        default:
            play(urlString: urlString)
        }
    }

    func play(urlString: String) {
        let candidate = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty,
              let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            stopAndClear()
            state = .error("Ingresá una URL http o https válida.")
            return
        }

        stopAndClear()
        currentURLString = candidate

        do {
            try configureAudioSession()
        } catch {
            state = .error("No se pudo activar el audio: \(error.localizedDescription)")
            return
        }

        let item = AVPlayerItem(url: url)
        currentItem = item
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard observedItem === self.currentItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.state = .playing
                    self.updateNowPlayingInfo(from: observedItem, rate: 1.0)
                case .failed:
                    let detail = observedItem.error?.localizedDescription ?? "error desconocido"
                    self.state = .error("No se pudo reproducir: \(detail)")
                case .unknown:
                    self.state = .loading
                @unknown default:
                    self.state = .loading
                }
            }
        }

        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        configureRemoteCommandsIfNeeded()
        state = .loading
        newPlayer.play()
    }

    func pause() {
        player?.pause()
        guard case .playing = state else { return }
        state = .paused
        updateNowPlayingInfo(from: currentItem, rate: 0)
    }

    func resume() {
        guard let player = player else {
            state = .error("No hay audio cargado. Pegá una URL y tocá Reproducir.")
            return
        }
        do {
            try configureAudioSession()
        } catch {
            state = .error("No se pudo activar el audio: \(error.localizedDescription)")
            return
        }
        player.play()
        state = .playing
        updateNowPlayingInfo(from: currentItem, rate: 1.0)
    }

    private func stopAndClear() {
        statusObservation?.invalidate()
        statusObservation = nil
        player?.pause()
        player = nil
        currentItem = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true, options: [])
    }

    private func configureRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()
        playCommandTarget = center.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.resume()
            return .success
        }
        pauseCommandTarget = center.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.pause()
            return .success
        }
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
    }

    private func updateNowPlayingInfo(from item: AVPlayerItem?, rate: Double) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "Audio de Music App",
            MPMediaItemPropertyArtist: "Music App",
            MPNowPlayingInfoPropertyPlaybackRate: rate
        ]
        if let item = item {
            let duration = item.duration
            if duration.isValid, duration.seconds.isFinite, duration.seconds > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = duration.seconds
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    @objc private func playerDidFinish(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard let item = self.currentItem,
                  notification.object as? AVPlayerItem === item else { return }
            self.state = .paused
            self.updateNowPlayingInfo(from: item, rate: 0)
        }
    }
}
