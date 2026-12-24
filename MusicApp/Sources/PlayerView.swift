import SwiftUI
import UniformTypeIdentifiers

struct PlayerView: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss
    @State private var artworkColor: Color?
    @State private var showQueue = false
    @State private var showLyrics = false
    @ObservedObject private var taste = TasteStore.shared
    @StateObject private var lyrics: LyricsLoader

    init(player: AudioPlayerModel, configuration: ServerConfiguration) {
        self.player = player
        self.configuration = configuration
        _lyrics = StateObject(wrappedValue: LyricsLoader(configuration: configuration))
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    artworkColor ?? Color.appBackground,
                    Color.appBackground,
                    Color.appBackground
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.35), value: artworkColor)

            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 18) {
                        topBar

                        if let track = player.currentTrack {
                            let coverSize = max(200, min(geometry.size.width - 48, 380))
                            CoverImage(
                                track: track,
                                pixelSize: 600,
                                displaySize: coverSize,
                                configuration: configuration
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .shadow(color: Color.appShadow, radius: 18, y: 10)
                            .padding(.top, 4)

                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.title)
                                        .font(.title2.bold())
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(track.displayArtist)
                                        .font(.subheadline)
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                LikeButton(track: track, iconSize: 24, width: 40, height: 44)
                                TrackDownloadButton(track: track)
                                    .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            PlaybackProgressSection(playback: player.playback) { seconds in
                                player.seek(to: seconds)
                            }

                            controls

                            if case .error(let message) = player.state {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(Color.appError)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if !lyrics.lines.isEmpty {
                                LyricsCardView(
                                    lines: lyrics.lines,
                                    playback: player.playback,
                                    onSeek: { seconds in player.seek(to: seconds) },
                                    onOpenFullScreen: { showLyrics = true }
                                )
                            }

                            Button {
                                showQueue = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "list.bullet")
                                    Text("Cola")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(
                                    Capsule().fill(Color.appSurfaceElevated)
                                )
                            }
                            .accessibilityLabel("Cola")
                            .padding(.top, 2)
                        } else {
                            Text("No hay ningún tema reproduciéndose.")
                                .foregroundStyle(.secondary)
                                .padding(.top, 80)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
                }
            }
        }
        .task(id: "\(player.currentTrack?.id ?? "")-\(player.currentTrack?.revision ?? 0)") {
            artworkColor = nil
            guard let track = player.currentTrack else { return }
            let color = await CoverCache.shared.averageColor(
                for: track,
                size: 300,
                configuration: configuration
            )
            guard !Task.isCancelled, player.currentTrack?.id == track.id else { return }
            artworkColor = color
        }
        .task(id: "\(player.currentTrack?.id ?? "")-\(player.currentTrack?.revision ?? 0)") {
            guard let track = player.currentTrack else { return }
            await lyrics.load(for: track)
        }
        .sheet(isPresented: $showQueue) {
            QueueSheet(player: player, configuration: configuration)
        }
        .fullScreenCover(isPresented: $showLyrics) {
            LyricsView(
                lines: lyrics.lines,
                title: player.currentTrack?.title ?? "",
                artist: player.currentTrack?.displayArtist ?? "",
                artworkColor: artworkColor,
                playback: player.playback,
                onSeek: { seconds in player.seek(to: seconds) }
            )
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44, alignment: .leading)
            }
            .accessibilityLabel("Cerrar reproductor")

            Spacer(minLength: 4)

            Text(player.queueTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Cola")

            Menu {
                Button {
                    showQueue = true
                } label: {
                    Label("Ver cola", systemImage: "list.bullet")
                }
                if let track = player.currentTrack {
                    Button {
                        taste.toggleLike(track)
                    } label: {
                        Label(
                            taste.isLiked(track.id) ? "Quitar de Me gusta" : "Me gusta",
                            systemImage: taste.isLiked(track.id) ? "heart.fill" : "heart"
                        )
                    }
                    Divider()
                    TrackDownloadMenuItems(track: track)
                }
                Divider()
                Button(role: .cancel) {
                    dismiss()
                } label: {
                    Label("Cerrar", systemImage: "chevron.down")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Más opciones")
        }
    }

    private var controls: some View {
        HStack(spacing: 26) {
            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.title3)
                    .foregroundStyle(player.shuffleEnabled ? theme.accent.color : Color.white.opacity(0.7))
            }
            .accessibilityLabel("Aleatorio")

            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.title2)
                    .foregroundStyle(player.hasPrevious ? Color.white : Color.white.opacity(0.3))
            }
            .disabled(!player.hasPrevious)
            .accessibilityLabel("Anterior")

            Button {
                player.togglePlayPause()
            } label: {
                if case .loading = player.state {
                    ProgressView()
                        .tint(Color.appOnAccent)
                        .frame(width: 68, height: 68)
                        .background(theme.accent.color)
                        .clipShape(Circle())
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.appOnAccent)
                        .frame(width: 68, height: 68)
                        .background(theme.accent.color)
                        .clipShape(Circle())
                }
            }
            .accessibilityLabel(player.isPlaying ? "Pausa" : "Reproducir")

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.title2)
                    .foregroundStyle(player.hasNext ? Color.white : Color.white.opacity(0.3))
            }
            .disabled(!player.hasNext)
            .accessibilityLabel("Siguiente")

            Button {
                player.cycleRepeatMode()
            } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.title3)
                    .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.7) : theme.accent.color)
            }
            .accessibilityLabel("Repetir")
        }
        .padding(.top, 4)
    }
}

struct PlaybackProgressSection: View {
    @ObservedObject var playback: PlaybackClock
    let onSeek: (Double) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ThinProgressBar(
                progress: playback.duration > 0
                    ? min(max(playback.currentTime / playback.duration, 0), 1)
                    : 0
            ) { fraction in
                guard playback.duration > 0 else { return }
                onSeek(fraction * playback.duration)
            }
            .frame(height: 22)

            HStack {
                Text(playback.currentTime.formattedDuration)
                    .monospacedDigit()
                Spacer()
                Text(playback.duration.formattedDuration)
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

struct ThinProgressBar: View {
    @EnvironmentObject private var theme: ThemeStore
    let progress: Double
    let onSeek: (Double) -> Void
    @State private var isDragging = false
    @State private var dragValue: Double = 0

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let value = isDragging ? dragValue : min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.appTrack)
                    .frame(height: 4)
                Capsule()
                    .fill(theme.accent.color)
                    .frame(width: width * CGFloat(value), height: 4)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        dragValue = min(max(Double(gesture.location.x / width), 0), 1)
                    }
                    .onEnded { gesture in
                        let fraction = min(max(Double(gesture.location.x / width), 0), 1)
                        dragValue = fraction
                        isDragging = false
                        onSeek(fraction)
                    }
            )
        }
    }
}

struct QueueSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @State private var draggingID: UUID?

    private func canPlay(_ track: Track) -> Bool {
        downloads.isDownloaded(track.id) || network.isConnected
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                List {
                    Section {
                        if let track = player.currentTrack {
                            currentRow(track)
                                .listRowBackground(Color.clear)
                        } else {
                            Text("No hay ningún tema reproduciendo.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                        }
                    } header: {
                        Text("Sonando")
                    }

                    Section {
                        let upcoming = player.upcomingEntries
                        if upcoming.isEmpty {
                            Text("No hay más temas en la cola.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                        } else {
                            ForEach(upcoming) { entry in
                                upcomingRow(entry)
                                    .listRowBackground(Color.clear)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            player.removeEntry(entry)
                                        } label: {
                                            Label("Quitar", systemImage: "trash")
                                        }
                                    }
                                    .onDrag {
                                        draggingID = entry.id
                                        return NSItemProvider(object: entry.id.uuidString as NSString)
                                    }
                                    .onDrop(
                                        of: [UTType.text],
                                        delegate: QueueEntryDropDelegate(
                                            targetEntry: entry,
                                            player: player,
                                            draggingID: $draggingID
                                        )
                                    )
                            }
                        }
                    } header: {
                        HStack {
                            Text("A continuación")
                            Spacer()
                            if player.hasManualUpcoming {
                                Button(role: .destructive) {
                                    player.clearManualQueue()
                                } label: {
                                    Text("Vaciar cola")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                        }
                        .textCase(nil)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Cola")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Listo") {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
    }

    private func currentRow(_ track: Track) -> some View {
        HStack(spacing: 12) {
            CoverImage(
                track: track,
                pixelSize: 96,
                displaySize: 48,
                configuration: configuration
            )
            .cornerRadius(6)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.displayArtist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "waveform")
                .font(.subheadline)
                .foregroundStyle(theme.accent.color)
        }
        .padding(.vertical, 4)
    }

    private func upcomingRow(_ entry: QueueEntry) -> some View {
        let track = entry.track
        let playable = canPlay(track)
        return Button {
            player.playEntry(id: entry.id)
        } label: {
            HStack(spacing: 12) {
                CoverImage(
                    track: track,
                    pixelSize: 96,
                    displaySize: 48,
                    configuration: configuration
                )
                .cornerRadius(6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(track.displayArtist)
                            .lineLimit(1)
                        if entry.isManual {
                            Text("En cola")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.accent.color)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if downloads.isDownloaded(track.id) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.appSuccess)
                }
                Image(systemName: "line.3.horizontal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!playable)
        .opacity(playable ? 1 : 0.45)
    }
}

private struct QueueEntryDropDelegate: DropDelegate {
    let targetEntry: QueueEntry
    let player: AudioPlayerModel
    @Binding var draggingID: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggingID = draggingID, draggingID != targetEntry.id else { return }
        player.moveUpcomingEntry(draggingID: draggingID, over: targetEntry.id)
    }

    func dropExited(info: DropInfo) {
        // La posición se decide al entrar; al salir solo se limpia el estado.
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func validateDrop(info: DropInfo) -> Bool {
        true
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    let onOpen: () -> Void

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 10) {
                Button(action: onOpen) {
                    HStack(spacing: 10) {
                        CoverImage(track: track, pixelSize: 96, displaySize: 44, configuration: configuration)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text("\(track.title) • \(track.displayArtist)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                LikeButton(track: track, iconSize: 20, width: 36, height: 36)

                Button {
                    player.togglePlayPause()
                } label: {
                    if case .loading = player.state {
                        ProgressView()
                            .tint(theme.accent.color)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .foregroundStyle(theme.accent.color)
                            .frame(width: 36, height: 36)
                    }
                }
                .accessibilityLabel(player.isPlaying ? "Pausa" : "Reproducir")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color.appBackground)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.appLine)
                    .frame(height: 0.5)
            }
        }
    }
}
