import SwiftUI

struct PlayerView: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss
    @State private var artworkColor: Color?
    @State private var showQueue = false
    @State private var showLyrics = false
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
                    Color.black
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
                            .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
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
                                TrackDownloadButton(track: track)
                                    .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(spacing: 6) {
                                ThinProgressBar(
                                    progress: player.duration > 0
                                        ? min(max(player.currentTime / player.duration, 0), 1)
                                        : 0
                                ) { fraction in
                                    guard player.duration > 0 else { return }
                                    player.seek(to: fraction * player.duration)
                                }
                                .frame(height: 22)

                                HStack {
                                    Text(player.currentTime.formattedDuration)
                                        .monospacedDigit()
                                    Spacer()
                                    Text(player.duration.formattedDuration)
                                        .monospacedDigit()
                                }
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.6))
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
                                lyricsCard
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
                                    Capsule().fill(Color.white.opacity(0.12))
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
                artworkColor: artworkColor
            )
        }
    }

    private var lyricsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Vista previa de la letra")
                .font(.headline)
                .foregroundStyle(.white)
            Text(lyrics.lines.prefix(4).joined(separator: "\n"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Mostrar letra") {
                showLyrics = true
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.appAccent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.10))
        )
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

            Menu {
                Button {
                    showQueue = true
                } label: {
                    Label("Ver cola", systemImage: "list.bullet")
                }
                if let track = player.currentTrack {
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
                    .foregroundStyle(player.shuffleEnabled ? Color.appAccent : Color.white.opacity(0.7))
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
                        .tint(Color.appBackground)
                        .frame(width: 68, height: 68)
                        .background(Color.white)
                        .clipShape(Circle())
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.appBackground)
                        .frame(width: 68, height: 68)
                        .background(Color.white)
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
                    .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.7) : Color.appAccent)
            }
            .accessibilityLabel("Repetir")
        }
        .padding(.top, 4)
    }
}

struct ThinProgressBar: View {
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
                    .fill(Color.white.opacity(0.22))
                    .frame(height: 4)
                Capsule()
                    .fill(Color.white)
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
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared

    private func canPlay(_ track: Track) -> Bool {
        downloads.isDownloaded(track.id) || network.isConnected
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                let upcoming = player.upcomingTracks
                if upcoming.isEmpty {
                    Text("No hay más temas en la cola.")
                        .foregroundStyle(.secondary)
                } else {
                    List {
                        ForEach(Array(upcoming.enumerated()), id: \.offset) { index, track in
                            Button {
                                player.playFromUpcoming(at: index)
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
                                        Text(track.displayArtist)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    if downloads.isDownloaded(track.id) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.subheadline)
                                            .foregroundStyle(Color.appAccent)
                                    }
                                    Image(systemName: "line.3.horizontal")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!canPlay(track))
                            .opacity(canPlay(track) ? 1 : 0.45)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Próximos temas")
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
}

struct MiniPlayerBar: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    let onOpen: () -> Void
    @State private var artworkColor: Color?

    var body: some View {
        if let track = player.currentTrack {
            let cardColor = artworkColor ?? Color.appBackground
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

                Button {
                    player.togglePlayPause()
                } label: {
                    if case .loading = player.state {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                    }
                }
                .accessibilityLabel(player.isPlaying ? "Pausa" : "Reproducir")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 6)
            .task(id: "\(track.id)-\(track.revision ?? 0)") {
                artworkColor = nil
                let color = await CoverCache.shared.averageColor(
                    for: track,
                    size: 300,
                    configuration: configuration
                )
                guard !Task.isCancelled, player.currentTrack?.id == track.id else { return }
                artworkColor = color
            }
            .animation(.easeInOut(duration: 0.3), value: artworkColor)
        }
    }
}
