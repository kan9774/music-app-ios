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

    enum RepeatMode: String, Codable {
        case off
        case all
        case one
    }

    @Published private(set) var state: PlaybackState = .idle
    @Published private(set) var currentTrack: Track?
    @Published private(set) var entries: [QueueEntry] = []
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

    var upcomingEntries: [QueueEntry] {
        guard let index = currentIndex, entries.indices.contains(index) else { return [] }
        return Array(entries.dropFirst(index + 1))
    }

    /// Temas que siguen después del actual según el orden efectivo (aleatorio incluido).
    var upcomingTracks: [Track] {
        upcomingEntries.map { $0.track }
    }

    var hasManualUpcoming: Bool {
        upcomingEntries.contains { $0.isManual }
    }

    var hasNext: Bool {
        guard let index = currentIndex, entries.indices.contains(index) else { return false }
        if index + 1 < entries.count, firstPlayableIndex(in: (index + 1)..<entries.count) != nil {
            return true
        }
        return repeatMode == .all && firstPlayableIndex(in: 0..<entries.count) != nil
    }

    var hasPrevious: Bool {
        guard let index = currentIndex, entries.indices.contains(index) else { return false }
        if index > 0, lastPlayableIndex(in: 0..<index) != nil {
            return true
        }
        return repeatMode == .all && lastPlayableIndex(in: 0..<entries.count) != nil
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

    /// Orden original del contexto (álbum/playlist) para restaurar el orden al apagar aleatorio.
    private var contextEntries: [QueueEntry] = []
    private var pendingAutoplay = true
    private var pendingRestorePosition: Double = 0
    private var pendingInitialSeek: Double?
    private var didRestorePersistedQueue = false
    private var persistTick = 0

    // Seguimiento local de gustos para la reproducción actual.
    private var listenedSeconds: Double = 0
    private var lastObservedPosition: Double = 0
    private var didCountCurrentPlay = false
    private var currentPlaybackFailed = false
    private var didStartCurrentPlayback = false

    private let persistedQueueKey = "player.queueState"

    init() {
        loadPersistedQueue()
    }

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
        guard TrackAvailability.isPlayable(tracks[index]) else { return }

        if let current = currentTrack, current.id != tracks[index].id {
            recordManualSkipIfNeeded()
        }

        let playableOffsets = tracks.indices.filter { TrackAvailability.isPlayable(tracks[$0]) }
        guard let start = playableOffsets.firstIndex(of: index) else { return }
        let playableTracks = playableOffsets.map { tracks[$0] }

        self.configuration = configuration
        didRestorePersistedQueue = true
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        queueTitle = trimmedTitle.isEmpty ? "Reproduciendo" : trimmedTitle

        let preservedManual = pendingManualEntries()
        let newContextEntries = playableTracks.map { QueueEntry(track: $0, isManual: false) }
        contextEntries = newContextEntries
        let currentEntry = newContextEntries[start]

        let orderedContext: [QueueEntry]
        let newCurrentIndex: Int
        if shuffleEnabled {
            var rest = newContextEntries.filter { $0.id != currentEntry.id }
            rest.shuffle()
            orderedContext = [currentEntry] + rest
            newCurrentIndex = 0
        } else {
            orderedContext = newContextEntries
            newCurrentIndex = start
        }

        var newEntries = orderedContext
        newEntries.insert(contentsOf: preservedManual, at: newCurrentIndex + 1)
        entries = newEntries
        currentIndex = newCurrentIndex
        currentTrack = currentEntry.track
        loadTrack(at: newCurrentIndex)
    }

    func playShuffled(
        tracks: [Track],
        configuration: ServerConfiguration,
        title: String? = nil
    ) {
        let playableIndices = tracks.indices.filter { TrackAvailability.isPlayable(tracks[$0]) }
        guard let randomIndex = playableIndices.randomElement() else { return }
        shuffleEnabled = true
        play(
            tracks: tracks,
            startAt: randomIndex,
            configuration: configuration,
            title: title
        )
    }

    func playNext(_ track: Track, configuration: ServerConfiguration) {
        guard TrackAvailability.isPlayable(track) else { return }
        self.configuration = configuration
        didRestorePersistedQueue = true
        let entry = QueueEntry(track: track, isManual: true)
        guard let index = currentIndex,
              entries.indices.contains(index),
              currentTrack != nil else {
            startSingleManual(entry)
            return
        }
        entries.insert(entry, at: index + 1)
        persistPlaybackState()
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    func addToQueue(_ track: Track, configuration: ServerConfiguration) {
        guard TrackAvailability.isPlayable(track) else { return }
        self.configuration = configuration
        didRestorePersistedQueue = true
        let entry = QueueEntry(track: track, isManual: true)
        guard let index = currentIndex,
              entries.indices.contains(index),
              currentTrack != nil else {
            startSingleManual(entry)
            return
        }
        // Lo agregado a mano va antes que el resto del álbum o playlist.
        var insertion = index + 1
        while insertion < entries.count && entries[insertion].isManual {
            insertion += 1
        }
        entries.insert(entry, at: insertion)
        persistPlaybackState()
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    private func startSingleManual(_ entry: QueueEntry) {
        contextEntries = []
        entries = [entry]
        currentIndex = 0
        currentTrack = entry.track
        queueTitle = "Reproduciendo"
        loadTrack(at: 0)
    }

    func removeEntry(_ entry: QueueEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }),
              let current = currentIndex else { return }
        guard index > current else { return }
        entries.remove(at: index)
        if !entry.isManual {
            contextEntries.removeAll { $0.id == entry.id }
        }
        persistPlaybackState()
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    func clearManualQueue() {
        let currentID = currentEntryID()
        let filtered = entries.filter { !$0.isManual || $0.id == currentID }
        guard filtered.count != entries.count else { return }
        entries = filtered
        if let currentID = currentID,
           let index = entries.firstIndex(where: { $0.id == currentID }) {
            currentIndex = index
        }
        persistPlaybackState()
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    func moveUpcomingEntry(draggingID: UUID, over targetID: UUID) {
        guard let current = currentIndex, entries.indices.contains(current) else { return }
        let upcomingStart = current + 1
        guard upcomingStart < entries.count else { return }
        guard let fromOffset = entries[upcomingStart...].firstIndex(where: { $0.id == draggingID }),
              let targetOffset = entries[upcomingStart...].firstIndex(where: { $0.id == targetID }),
              fromOffset != targetOffset else { return }

        let from = upcomingStart + fromOffset
        let target = upcomingStart + targetOffset
        // Los temas manuales van antes que el resto del contexto en la
        // sección "A continuación".
        let manualEnd = entries[upcomingStart...].prefix(while: { $0.isManual }).count + upcomingStart
        let fromIsManual = from < manualEnd
        let targetIsManual = target < manualEnd
        let destination: Int
        if fromIsManual != targetIsManual {
            destination = fromIsManual ? manualEnd - 1 : manualEnd
        } else {
            destination = target
        }
        guard from != destination else { return }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: destination)
        if !entry.isManual {
            contextEntries = entries.filter { !$0.isManual }
        }
        persistPlaybackState()
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    func playEntry(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        guard index != currentIndex else { return }
        recordManualSkipIfNeeded()
        loadTrack(at: index)
    }

    func playFromUpcoming(at upcomingIndex: Int) {
        guard let current = currentIndex else { return }
        let upcoming = upcomingEntries
        guard upcoming.indices.contains(upcomingIndex) else { return }
        recordManualSkipIfNeeded()
        loadTrack(at: current + 1 + upcomingIndex)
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
        switch state {
        case .playing, .loading:
            pendingAutoplay = false
            state = .paused
            updateNowPlaying(rate: 0)
            persistPlaybackState()
        default:
            break
        }
    }

    func resume() {
        if case .error = state {
            if let index = currentIndex {
                loadTrack(at: index, startPosition: pendingRestorePosition)
            }
            return
        }
        guard let player = player else {
            if let index = currentIndex {
                loadTrack(at: index, startPosition: pendingRestorePosition)
            }
            return
        }
        do {
            try configureAudioSession()
        } catch {
            currentPlaybackFailed = true
            state = .error("No se pudo activar el audio: \(error.localizedDescription)")
            return
        }
        player.play()
        state = .playing
        didStartCurrentPlayback = true
        updateNowPlaying(rate: 1.0)
        persistPlaybackState()
    }

    // MARK: - Aleatorio y repetir

    func toggleShuffle() {
        setShuffleEnabled(!shuffleEnabled)
    }

    func setShuffleEnabled(_ enabled: Bool) {
        guard shuffleEnabled != enabled else { return }
        shuffleEnabled = enabled
        rebuildOrderForShuffle()
        persistPlaybackState()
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
        persistPlaybackState()
        updateNowPlaying(rate: isPlaying ? 1.0 : 0)
    }

    private func rebuildOrderForShuffle() {
        guard let index = currentIndex, entries.indices.contains(index) else { return }
        let currentEntry = entries[index]
        let pendingManual = entries.dropFirst(index + 1).filter { $0.isManual }
        if shuffleEnabled {
            let contextWithoutCurrent = contextEntries.filter { $0.id != currentEntry.id }
            entries = [currentEntry] + pendingManual + contextWithoutCurrent.shuffled()
            currentIndex = 0
            return
        }
        if currentEntry.isManual {
            let before = Array(entries.prefix(index))
            let playedContextIDs = Set(before.filter { !$0.isManual }.map { $0.id })
            let remainingContext = contextEntries.filter {
                !playedContextIDs.contains($0.id) && $0.id != currentEntry.id
            }
            entries = before + [currentEntry] + pendingManual + remainingContext
            currentIndex = before.count
            return
        }
        var rebuilt = contextEntries
        if let currentPosition = rebuilt.firstIndex(where: { $0.id == currentEntry.id }) {
            rebuilt.insert(contentsOf: pendingManual, at: currentPosition + 1)
            entries = rebuilt
            currentIndex = currentPosition
        } else {
            entries = [currentEntry] + pendingManual + contextEntries.filter { $0.id != currentEntry.id }
            currentIndex = 0
        }
    }

    // MARK: - Controles

    func next() {
        guard let index = currentIndex, entries.indices.contains(index) else { return }
        if index + 1 < entries.count,
           let nextIndex = firstPlayableIndex(in: (index + 1)..<entries.count) {
            recordManualSkipIfNeeded()
            loadTrack(at: nextIndex)
        } else if repeatMode == .all,
                  let first = firstPlayableIndex(in: 0..<entries.count) {
            recordManualSkipIfNeeded()
            loadTrack(at: first)
        }
    }

    func previous() {
        guard let index = currentIndex, entries.indices.contains(index) else { return }
        if index > 0, let previousIndex = lastPlayableIndex(in: 0..<index) {
            recordManualSkipIfNeeded()
            loadTrack(at: previousIndex)
        } else if repeatMode == .all,
                  let last = lastPlayableIndex(in: 0..<entries.count) {
            recordManualSkipIfNeeded()
            loadTrack(at: last)
        } else {
            seek(to: 0)
        }
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let upper = playback.duration > 0 ? playback.duration : seconds
        let clamped = min(max(seconds, 0), upper)
        pendingRestorePosition = clamped
        pendingInitialSeek = nil
        lastObservedPosition = clamped
        playback.setTime(clamped)
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.playback.setTime(clamped)
                self.updateNowPlaying(rate: self.isPlaying ? 1.0 : 0)
                self.persistPlaybackState()
            }
        }
    }

    private func firstPlayableIndex(in range: Range<Int>) -> Int? {
        for index in range where entries.indices.contains(index) {
            if TrackAvailability.isPlayable(entries[index].track) {
                return index
            }
        }
        return nil
    }

    private func lastPlayableIndex(in range: Range<Int>) -> Int? {
        for index in range.reversed() where entries.indices.contains(index) {
            if TrackAvailability.isPlayable(entries[index].track) {
                return index
            }
        }
        return nil
    }

    // MARK: - Carga de tema

    private func loadTrack(
        at index: Int,
        startPosition: Double = 0,
        autoplay: Bool = true,
        recordHistory: Bool = true,
        persist: Bool = true
    ) {
        guard entries.indices.contains(index), let configuration = configuration else { return }
        let entry = entries[index]
        let track = entry.track
        guard TrackAvailability.isPlayable(track) else { return }

        cleanupPlayer()
        artworkTask?.cancel()
        artworkTask = nil
        currentArtwork = nil
        currentTrack = track
        if recordHistory {
            PlayHistory.shared.record(track)
        }
        currentIndex = index
        pendingRestorePosition = max(0, startPosition)
        pendingInitialSeek = startPosition > 0 ? startPosition : nil
        pendingAutoplay = autoplay
        resetPlaybackTracking(startPosition: max(0, startPosition))
        playback.reset(time: max(0, startPosition), duration: track.duration_seconds ?? 0)
        state = autoplay ? .loading : .paused

        let url: URL
        if let localURL = DownloadsManager.shared.localAudioURL(for: track.id) {
            url = localURL
        } else if NetworkMonitor.shared.isConnected,
                  let streamURL = APIClient.audioURL(for: track, configuration: configuration) {
            url = streamURL
        } else {
            currentPlaybackFailed = true
            state = .error("Sin conexión. Este tema no está descargado.")
            updateNowPlaying(rate: 0)
            if persist {
                persistPlaybackState()
            }
            return
        }

        if autoplay {
            do {
                try configureAudioSession()
            } catch {
                currentPlaybackFailed = true
                state = .error("No se pudo activar el audio: \(error.localizedDescription)")
                return
            }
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
                    if let seekPosition = self.pendingInitialSeek {
                        self.pendingInitialSeek = nil
                        let time = CMTime(seconds: seekPosition, preferredTimescale: 600)
                        self.player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    if self.pendingAutoplay {
                        self.state = .playing
                        self.didStartCurrentPlayback = true
                        self.updateNowPlaying(rate: 1.0)
                    } else {
                        self.state = .paused
                        self.updateNowPlaying(rate: 0)
                    }
                case .failed:
                    self.currentPlaybackFailed = true
                    let detail = observedItem.error?.localizedDescription ?? "error desconocido"
                    self.state = .error("No se pudo reproducir: \(detail)")
                    self.updateNowPlaying(rate: 0)
                case .unknown:
                    self.state = self.pendingAutoplay ? .loading : .paused
                @unknown default:
                    self.state = self.pendingAutoplay ? .loading : .paused
                }
            }
        }

        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        if startPosition > 0 {
            let time = CMTime(seconds: startPosition, preferredTimescale: 600)
            newPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            if time.seconds.isFinite && time.seconds >= 0 {
                self.accumulateListenedTime(at: time.seconds)
                if self.isPlaying || time.seconds > 0 || self.playback.currentTime == 0 {
                    self.playback.updateTime(time.seconds)
                    self.pendingRestorePosition = time.seconds
                }
            }
            if let itemDuration = self.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
                self.playback.setDuration(itemDuration)
            }
            self.persistTick += 1
            if self.persistTick >= 8 {
                self.persistTick = 0
                self.persistPlaybackState()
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
        if autoplay {
            newPlayer.play()
        }
        updateNowPlaying(rate: autoplay ? 1.0 : 0)
        loadArtwork(for: track, configuration: configuration)
        if persist {
            persistPlaybackState()
        }
    }

    private func handlePlaybackEnded() {
        recordCompletedPlayIfNeeded()
        switch repeatMode {
        case .one:
            replayCurrentTrack()
        case .all:
            guard let index = currentIndex, entries.indices.contains(index) else {
                finishPlayback()
                return
            }
            if index + 1 < entries.count,
               let nextIndex = firstPlayableIndex(in: (index + 1)..<entries.count) {
                loadTrack(at: nextIndex)
            } else if let first = firstPlayableIndex(in: 0..<entries.count) {
                loadTrack(at: first)
            } else {
                finishPlayback()
            }
        case .off:
            guard let index = currentIndex,
                  index + 1 < entries.count,
                  let nextIndex = firstPlayableIndex(in: (index + 1)..<entries.count) else {
                finishPlayback()
                return
            }
            loadTrack(at: nextIndex)
        }
    }

    private func replayCurrentTrack() {
        guard let player = player else { return }
        resetPlaybackTracking(startPosition: 0)
        playback.setTime(0)
        pendingRestorePosition = 0
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if finished {
                    do {
                        try self.configureAudioSession()
                    } catch {
                        self.currentPlaybackFailed = true
                        self.state = .error("No se pudo activar el audio: \(error.localizedDescription)")
                        return
                    }
                    self.player?.play()
                    self.state = .playing
                    self.didStartCurrentPlayback = true
                    self.updateNowPlaying(rate: 1.0)
                    self.persistPlaybackState()
                }
            }
        }
    }

    // MARK: - Gustos y actividad

    private func resetPlaybackTracking(startPosition: Double) {
        listenedSeconds = 0
        lastObservedPosition = max(0, startPosition)
        didCountCurrentPlay = false
        currentPlaybackFailed = false
        didStartCurrentPlayback = false
    }

    /// Suma tiempo real de reproducción. Los saltos grandes (adelantar en la
    /// barra) no suman; además se exige el 70 % de la duración del tema.
    private func accumulateListenedTime(at position: Double) {
        guard let track = currentTrack else { return }
        let delta = position - lastObservedPosition
        lastObservedPosition = position
        guard isPlaying, !currentPlaybackFailed, !didCountCurrentPlay else { return }
        if delta > 0 && delta <= 2.0 {
            listenedSeconds += delta
        }
        let duration = playback.duration > 0 ? playback.duration : (track.duration_seconds ?? 0)
        guard duration > 0 else { return }
        if listenedSeconds >= duration * 0.7 {
            didCountCurrentPlay = true
            TasteStore.shared.recordPlay(track)
        }
    }

    private func recordCompletedPlayIfNeeded() {
        guard let track = currentTrack,
              !didCountCurrentPlay,
              !currentPlaybackFailed else { return }
        let duration = playback.duration > 0 ? playback.duration : (track.duration_seconds ?? 0)
        if duration <= 0 {
            didCountCurrentPlay = true
            TasteStore.shared.recordPlay(track)
        }
    }

    /// Cuenta un salteo manual antes de 30 s. No cuentan errores, fallas de red,
    /// temas que nunca llegaron a sonar ni temas ya escuchados al 70 %.
    private func recordManualSkipIfNeeded() {
        guard let track = currentTrack,
              didStartCurrentPlayback,
              !currentPlaybackFailed,
              !didCountCurrentPlay else { return }
        if case .error = state {
            return
        }
        if !DownloadsManager.shared.isDownloaded(track.id), !NetworkMonitor.shared.isConnected {
            return
        }
        guard playback.currentTime < 30 else { return }
        TasteStore.shared.recordSkip(track)
    }

    private func finishPlayback() {
        if isPlaying {
            state = .paused
        }
        if playback.duration > 0 {
            playback.setTime(playback.duration)
        }
        updateNowPlaying(rate: 0)
        persistPlaybackState()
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
        pendingInitialSeek = nil
        player?.pause()
        player = nil
        currentItem = nil
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true, options: [])
    }

    // MARK: - Persistencia de la cola

    private func pendingManualEntries() -> [QueueEntry] {
        let manual: [QueueEntry]
        if let index = currentIndex, entries.indices.contains(index) {
            manual = Array(entries.dropFirst(index + 1).filter { $0.isManual })
        } else {
            manual = entries.filter { $0.isManual }
        }
        return manual.filter { TrackAvailability.isPlayable($0.track) }
    }

    private func isAvailableForRestore(_ track: Track) -> Bool {
        if DownloadsManager.shared.isDownloaded(track.id) { return true }
        guard NetworkMonitor.shared.isConnected else { return false }
        let catalog = LocalCatalog.shared
        if catalog.hasCatalog && catalog.track(id: track.id) == nil {
            return false
        }
        return true
    }

    private func currentEntryID() -> UUID? {
        guard let index = currentIndex, entries.indices.contains(index) else { return nil }
        return entries[index].id
    }

    func persistPlaybackState() {
        guard let currentID = currentEntryID() else {
            UserDefaults.standard.removeObject(forKey: persistedQueueKey)
            return
        }
        let saved = PersistedQueueState(
            entries: entries,
            contextEntries: contextEntries,
            currentEntryID: currentID,
            position: playback.currentTime,
            title: queueTitle,
            shuffleEnabled: shuffleEnabled,
            repeatMode: repeatMode
        )
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: persistedQueueKey)
    }

    private func loadPersistedQueue() {
        guard let data = UserDefaults.standard.data(forKey: persistedQueueKey),
              let saved = try? JSONDecoder().decode(PersistedQueueState.self, from: data),
              !saved.entries.isEmpty else {
            return
        }
        entries = saved.entries
        contextEntries = saved.contextEntries.isEmpty
            ? entries.filter { !$0.isManual }
            : saved.contextEntries
        if let currentID = saved.currentEntryID,
           let index = entries.firstIndex(where: { $0.id == currentID }) {
            currentIndex = index
            let entry = entries[index]
            currentTrack = entry.track
            let savedPosition = max(0, saved.position)
            pendingRestorePosition = savedPosition
            playback.reset(time: savedPosition, duration: entry.track.duration_seconds ?? 0)
            state = .paused
        } else {
            currentIndex = nil
            currentTrack = nil
            state = .idle
        }
        queueTitle = saved.title.isEmpty ? "Reproduciendo" : saved.title
        shuffleEnabled = saved.shuffleEnabled
        repeatMode = saved.repeatMode
    }

    /// Prepara la cola guardada en pausa y saltea los temas que ya no están disponibles.
    func restorePersistedQueue(configuration: ServerConfiguration) {
        guard !didRestorePersistedQueue else { return }
        didRestorePersistedQueue = true
        self.configuration = configuration
        guard !entries.isEmpty else { return }

        let savedPosition = pendingRestorePosition
        let originalEntries = entries
        let originalIndex = currentIndex
        let originalCurrentID = currentEntryIDWith(entries: originalEntries, index: originalIndex)
        let playableEntries = originalEntries.filter { isAvailableForRestore($0.track) }

        guard !playableEntries.isEmpty else {
            entries = []
            contextEntries = []
            currentIndex = nil
            currentTrack = nil
            state = .idle
            pendingRestorePosition = 0
            persistPlaybackState()
            return
        }

        let playableContext = contextEntries.filter { isAvailableForRestore($0.track) }
        contextEntries = playableContext.isEmpty
            ? playableEntries.filter { !$0.isManual }
            : playableContext

        var targetEntry: QueueEntry?
        if let originalIndex = originalIndex, originalEntries.indices.contains(originalIndex) {
            let same = originalCurrentID.flatMap { currentID in
                playableEntries.first(where: { $0.id == currentID })
            }
            if let same = same {
                targetEntry = same
            } else if let next = originalEntries.dropFirst(originalIndex + 1).first(where: {
                isAvailableForRestore($0.track)
            }) {
                targetEntry = next
            } else if let previous = originalEntries[..<originalIndex].reversed().first(where: {
                isAvailableForRestore($0.track)
            }) {
                targetEntry = previous
            }
        }
        if targetEntry == nil {
            targetEntry = playableEntries.first
        }
        entries = playableEntries
        guard let target = targetEntry,
              let targetIndex = playableEntries.firstIndex(where: { $0.id == target.id }) else {
            return
        }
        let isSameTrack: Bool
        if let originalCurrentID = originalCurrentID {
            isSameTrack = target.id == originalCurrentID
        } else {
            isSameTrack = false
        }
        let startPosition = isSameTrack ? savedPosition : 0
        pendingRestorePosition = startPosition
        loadTrack(
            at: targetIndex,
            startPosition: startPosition,
            autoplay: false,
            recordHistory: false,
            persist: true
        )
        state = .paused
    }

    private func currentEntryIDWith(entries: [QueueEntry], index: Int?) -> UUID? {
        guard let index = index, entries.indices.contains(index) else { return nil }
        return entries[index].id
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
        if let index = currentIndex, entries.indices.contains(index) {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = entries.count
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
