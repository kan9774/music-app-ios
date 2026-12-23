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
    @Published private(set) var shuffleEnabled = false
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var queueTitle = "Reproduciendo"

    /// Tiempo de reproducción aislado para no recalcular las vistas que no lo muestran.
    let playback = PlaybackClock()

    var isPlaying: Bool {
        if case .playing = state {
            return true
        }
        return false
    }

    var hasNext: Bool {
        guard let position = orderPosition, !order.isEmpty else { return false }
        if position + 1 < order.count { return true }
        return repeatMode == .all
    }

    var hasPrevious: Bool {
        guard let position = orderPosition, !order.isEmpty else { return false }
        if position > 0 { return true }
        return repeatMode == .all
    }

    /// Temas que siguen después del actual según el orden efectivo (aleatorio incluido).
    var upcomingTracks: [Track] {
        upcomingIndices.compactMap { queue.indices.contains($0) ? queue[$0] : nil }
    }

    private var upcomingIndices: [Int] {
        guard let position = orderPosition, !order.isEmpty else { return [] }
        return Array(order.dropFirst(position + 1))
    }

    func playFromUpcoming(at upcomingIndex: Int) {
        let indices = upcomingIndices
        guard indices.indices.contains(upcomingIndex) else { return }
        loadTrack(at: indices[upcomingIndex])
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

    /// Índices de `queue` en el orden efectivo (normal o aleatorio).
    private var order: [Int] = []
    private var orderPosition: Int?

    init() {}

    deinit {
        artworkTask?.cancel()
        cleanupPlayer()
        for entry in remoteTargets {
            entry.command.removeTarget(entry.target)
        }
    }

    // MARK: - Reproducción

    func play(
        tracks: [Track],
        startAt index: Int,
        configuration: ServerConfiguration,
        title: String? = nil
    ) {
        guard tracks.indices.contains(index) else { return }
        self.configuration = configuration
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        queueTitle = trimmedTitle.isEmpty ? "Reproduciendo" : trimmedTitle
        queue = tracks
        currentIndex = index
        rebuildOrder(keepingCurrent: true)
        loadTrack(at: index)
    }

    func playShuffled(
        tracks: [Track],
        configuration: ServerConfiguration,
        title: String? = nil
    ) {
        guard !tracks.isEmpty else { return }
        shuffleEnabled = true
        let randomIndex = Int.random(in: tracks.indices)
        play(
            tracks: tracks,
            startAt: randomIndex,
            configuration: configuration,
            title: title
        )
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

    // MARK: - Aleatorio y repetir

    func toggleShuffle() {
        setShuffleEnabled(!shuffleEnabled)
    }

    func setShuffleEnabled(_ enabled: Bool) {
        guard shuffleEnabled != enabled else { return }
        shuffleEnabled = enabled
        rebuildOrder(keepingCurrent: true)
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off:
            setRepeatMode(.all)
        case .all:
            setRepeatMode(.one)
        case .one:
            setRepeatMode(.off)
        }
    }

    func setRepeatMode(_ mode: RepeatMode) {
        guard repeatMode != mode else { return }
        repeatMode = mode
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    private func rebuildOrder(keepingCurrent: Bool) {
        guard !queue.isEmpty else {
            order = []
            orderPosition = nil
            return
        }
        let allIndices = Array(queue.indices)
        if shuffleEnabled {
            if keepingCurrent,
               let current = currentIndex,
               allIndices.contains(current) {
                var rest = allIndices.filter { $0 != current }
                rest.shuffle()
                order = [current] + rest
                orderPosition = 0
            } else {
                order = allIndices.shuffled()
                if let current = currentIndex {
                    orderPosition = order.firstIndex(of: current)
                } else {
                    orderPosition = nil
                }
            }
        } else {
            order = allIndices
            if let current = currentIndex {
                orderPosition = order.firstIndex(of: current)
            } else {
                orderPosition = nil
            }
        }
    }

    // MARK: - Controles

    func next() {
        guard let position = orderPosition, order.indices.contains(position) else { return }
        if position + 1 < order.count {
            loadTrack(at: order[position + 1])
        } else if repeatMode == .all, let first = order.first {
            loadTrack(at: first)
        }
    }

    func previous() {
        guard let position = orderPosition, order.indices.contains(position) else { return }
        if position > 0 {
            loadTrack(at: order[position - 1])
        } else if repeatMode == .all, let last = order.last {
            loadTrack(at: last)
        } else {
            seek(to: 0)
        }
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let upper = playback.duration > 0 ? playback.duration : seconds
        let clamped = min(max(seconds, 0), upper)
        playback.setTime(clamped)
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.playback.setTime(clamped)
                self.updateNowPlaying(rate: self.isPlaying ? 1.0 : 0)
            }
        }
    }

    // MARK: - Carga de tema

    private func loadTrack(at index: Int) {
        guard queue.indices.contains(index), let configuration = configuration else { return }
        let track = queue[index]

        cleanupPlayer()
        artworkTask?.cancel()
        artworkTask = nil
        currentArtwork = nil
        currentTrack = track
        PlayHistory.shared.record(track)
        currentIndex = index
        if let position = order.firstIndex(of: index) {
            orderPosition = position
        }
        playback.reset(time: 0, duration: track.duration_seconds ?? 0)
        state = .loading

        let url: URL
        if let localURL = DownloadsManager.shared.localAudioURL(for: track.id) {
            url = localURL
        } else if NetworkMonitor.shared.isConnected,
                  let streamURL = APIClient.audioURL(for: track, configuration: configuration) {
            url = streamURL
        } else {
            state = .error("Sin conexión. Este tema no está descargado.")
            updateNowPlaying(rate: 0)
            return
        }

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
                        self.playback.setDuration(itemDuration)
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
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            if time.seconds.isFinite && time.seconds >= 0 {
                self.playback.updateTime(time.seconds)
            }
            if let itemDuration = self.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
                self.playback.setDuration(itemDuration)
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
        switch repeatMode {
        case .one:
            replayCurrentTrack()
        case .all:
            guard let position = orderPosition, !order.isEmpty else {
                finishPlayback()
                return
            }
            let nextPosition = position + 1 < order.count ? position + 1 : 0
            loadTrack(at: order[nextPosition])
        case .off:
            guard let position = orderPosition, position + 1 < order.count else {
                finishPlayback()
                return
            }
            loadTrack(at: order[position + 1])
        }
    }

    private func replayCurrentTrack() {
        guard let player = player else { return }
        playback.setTime(0)
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if finished {
                    do {
                        try self.configureAudioSession()
                    } catch {
                        self.state = .error("No se pudo activar el audio: \(error.localizedDescription)")
                        return
                    }
                    self.player?.play()
                    self.state = .playing
                    self.updateNowPlaying(rate: 1.0)
                }
            }
        }
    }

    private func finishPlayback() {
        if isPlaying {
            state = .paused
        }
        if playback.duration > 0 {
            playback.setTime(playback.duration)
        }
        updateNowPlaying(rate: 0)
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

    // MARK: - Pantalla bloqueada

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

        let positionTarget = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self = self,
                  let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let time = positionEvent.positionTime
            DispatchQueue.main.async { self.seek(to: time) }
            return .success
        }
        remoteTargets.append((command: center.changePlaybackPositionCommand, target: positionTarget))

        let shuffleTarget = center.changeShuffleModeCommand.addTarget { [weak self] event in
            guard let self = self,
                  let shuffleEvent = event as? MPChangeShuffleModeCommandEvent else {
                return .commandFailed
            }
            let enabled = shuffleEvent.shuffleType != .off
            DispatchQueue.main.async { self.setShuffleEnabled(enabled) }
            return .success
        }
        remoteTargets.append((command: center.changeShuffleModeCommand, target: shuffleTarget))

        let repeatTarget = center.changeRepeatModeCommand.addTarget { [weak self] event in
            guard let self = self,
                  let repeatEvent = event as? MPChangeRepeatModeCommandEvent else {
                return .commandFailed
            }
            let mode: RepeatMode
            switch repeatEvent.repeatType {
            case .all:
                mode = .all
            case .one:
                mode = .one
            default:
                mode = .off
            }
            DispatchQueue.main.async { self.setRepeatMode(mode) }
            return .success
        }
        remoteTargets.append((command: center.changeRepeatModeCommand, target: repeatTarget))

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.changeShuffleModeCommand.isEnabled = true
        center.changeRepeatModeCommand.isEnabled = true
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
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.currentTime
        ]
        if playback.duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = playback.duration
        }
        if let artwork = currentArtwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }
        if let position = orderPosition, !order.isEmpty {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = position
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = order.count
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
