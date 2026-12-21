import AVFoundation
import Foundation
import MediaPlayer
import UIKit

final class AudioPlayerModel: ObservableObject {
    enum PlaybackState: Equatable {
        case idle
        case loading
        case playing
        case paused
        case error(String)
    }

    enum RepeatMode: Equatable {
        case off
        case all
        case one
    }

    @Published private(set) var state: PlaybackState = .idle
    @Published private(set) var currentTrack: Track?
    @Published private(set) var queue: [Track] = []
    @Published private(set) var currentIndex: Int?
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var shuffleEnabled = false
    @Published private(set) var repeatMode: RepeatMode = .off

    var isPlaying: Bool {
        if case .playing = state {
            return true
        }
        return false
    }

    var hasNext: Bool {
        guard let index = currentIndex else { return false }
        return index + 1 < queue.count
    }

    var hasPrevious: Bool {
        guard let index = currentIndex else { return false }
        return index > 0
    }

    private var configuration: ServerConfiguration?
    private var player: AVPlayer?
    private var currentItem: AVPlayerItem?
    private var statusObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var remoteTargets: [(command: MPRemoteCommand, target: Any)] = []
    private var remoteCommandsConfigured = false
    private var currentArtwork: UIImage?
    private var artworkTask: Task<Void, Never>?

    init() {}

    deinit {
        artworkTask?.cancel()
        cleanupPlayer()
        for entry in remoteTargets {
            entry.command.removeTarget(entry.target)
        }
    }

    func play(tracks: [Track], startAt index: Int, configuration: ServerConfiguration) {
        guard tracks.indices.contains(index) else { return }
        self.configuration = configuration
        queue = tracks
        loadTrack(at: index)
    }

    func togglePlayPause() {
        switch state {
        case .playing:
            pause()
        case .paused, .idle, .error:
            resume()
        case .loading:
            break
        }
    }

    func pause() {
        player?.pause()
        guard isPlaying else { return }
        state = .paused
        updateNowPlaying(rate: 0)
    }

    func resume() {
        if case .error = state {
            if let index = currentIndex {
                loadTrack(at: index)
            }
            return
        }
        guard let player = player else {
            if let index = currentIndex {
                loadTrack(at: index)
            }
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
        updateNowPlaying(rate: 1.0)
    }

    func toggleShuffle() {
        shuffleEnabled.toggle()
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off:
            repeatMode = .all
        case .all:
            repeatMode = .one
        case .one:
            repeatMode = .off
        }
    }

    func next() {
        guard let index = currentIndex, index + 1 < queue.count else { return }
        loadTrack(at: index + 1)
    }

    func previous() {
        guard let index = currentIndex else { return }
        if index > 0 {
            loadTrack(at: index - 1)
        } else {
            seek(to: 0)
        }
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let upper = duration > 0 ? duration : seconds
        let clamped = min(max(seconds, 0), upper)
        currentTime = clamped
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.currentTime = clamped
                self.updateNowPlaying(rate: self.isPlaying ? 1.0 : 0)
            }
        }
    }

    private func loadTrack(at index: Int) {
        guard queue.indices.contains(index), let configuration = configuration else { return }
        let track = queue[index]
        guard let url = APIClient.audioURL(for: track, configuration: configuration) else {
            state = .error("No se pudo armar la dirección del audio.")
            return
        }

        cleanupPlayer()
        artworkTask?.cancel()
        artworkTask = nil
        currentArtwork = nil
        currentTrack = track
        currentIndex = index
        currentTime = 0
        duration = track.duration_seconds ?? 0
        state = .loading

        do {
            try configureAudioSession()
        } catch {
            state = .error("No se pudo activar el audio: \(error.localizedDescription)")
            return
        }

        let item = AVPlayerItem(url: url)
        currentItem = item
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            DispatchQueue.main.async {
                guard let self = self, observedItem === self.currentItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    let itemDuration = observedItem.duration.seconds
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                    self.state = .playing
                    self.updateNowPlaying(rate: 1.0)
                case .failed:
                    let detail = observedItem.error?.localizedDescription ?? "error desconocido"
                    self.state = .error("No se pudo reproducir: \(detail)")
                    self.updateNowPlaying(rate: 0)
                case .unknown:
                    self.state = .loading
                @unknown default:
                    self.state = .loading
                }
            }
        }

        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer

        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            if time.seconds.isFinite && time.seconds >= 0 {
                self.currentTime = time.seconds
            }
            if let itemDuration = self.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
                self.duration = itemDuration
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.handlePlaybackEnded()
        }

        configureRemoteCommandsIfNeeded()
        newPlayer.play()
        updateNowPlaying(rate: 1.0)
        loadArtwork(for: track, configuration: configuration)
    }

    private func handlePlaybackEnded() {
        if hasNext {
            next()
        } else {
            if isPlaying {
                state = .paused
            }
            if duration > 0 {
                currentTime = duration
            }
            updateNowPlaying(rate: 0)
        }
    }

    private func loadArtwork(for track: Track, configuration: ServerConfiguration) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let image = await CoverCache.shared.image(for: track, size: 600, configuration: configuration)
            guard !Task.isCancelled else { return }
            DispatchQueue.main.async {
                guard let self = self, self.currentTrack?.id == track.id else { return }
                self.currentArtwork = image
                self.updateNowPlaying(rate: self.isPlaying ? 1.0 : 0)
            }
        }
    }

    private func cleanupPlayer() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver = endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let timeObserver = timeObserver, let player = player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        player = nil
        currentItem = nil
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

        let playTarget = center.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            DispatchQueue.main.async { self.resume() }
            return .success
        }
        remoteTargets.append((command: center.playCommand, target: playTarget))

        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            DispatchQueue.main.async { self.pause() }
            return .success
        }
        remoteTargets.append((command: center.pauseCommand, target: pauseTarget))

        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            DispatchQueue.main.async { self.togglePlayPause() }
            return .success
        }
        remoteTargets.append((command: center.togglePlayPauseCommand, target: toggleTarget))

        let nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            DispatchQueue.main.async { self.next() }
            return .success
        }
        remoteTargets.append((command: center.nextTrackCommand, target: nextTarget))

        let previousTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            DispatchQueue.main.async { self.previous() }
            return .success
        }
        remoteTargets.append((command: center.previousTrackCommand, target: previousTarget))

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
    }

    private func updateNowPlaying(rate: Double) {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.displayArtist,
            MPMediaItemPropertyAlbumTitle: track.displayAlbum,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artwork = currentArtwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
