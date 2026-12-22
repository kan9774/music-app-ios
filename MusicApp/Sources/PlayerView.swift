import SwiftUI

struct PlayerView: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss
    @State private var artworkColor: Color?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [artworkColor ?? Color.appBackground, Color.appBackground],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.35), value: artworkColor)

            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 18) {
                        HStack {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44, alignment: .leading)
                            }
                            Spacer()
                            Text("Reproduciendo")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Color.clear.frame(width: 44, height: 44)
                        }

                        if let track = player.currentTrack {
                            let coverSize = max(220, geometry.size.width - 40)
                            CoverImage(
                                track: track,
                                pixelSize: 600,
                                displaySize: coverSize,
                                configuration: configuration
                            )
                            .cornerRadius(10)
                            .shadow(color: .black.opacity(0.45), radius: 16, y: 8)

                            VStack(spacing: 4) {
                                Text(track.title)
                                    .font(.title3.bold())
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                Text(track.displayArtist)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 4)

                            VStack(spacing: 4) {
                                Slider(
                                    value: Binding(
                                        get: {
                                            let upper = max(player.duration, 0.01)
                                            return min(max(player.currentTime, 0), upper)
                                        },
                                        set: { newValue in
                                            player.seek(to: newValue)
                                        }
                                    ),
                                    in: 0...max(player.duration, 0.01)
                                )
                                .tint(Color.appAccent)
                                .disabled(player.duration <= 0)

                                HStack {
                                    Text(player.currentTime.formattedDuration)
                                        .monospacedDigit()
                                    Spacer()
                                    Text(player.duration.formattedDuration)
                                        .monospacedDigit()
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 24) {
                                Button {
                                    player.toggleShuffle()
                                } label: {
                                    Image(systemName: "shuffle")
                                        .font(.title3)
                                        .foregroundStyle(player.shuffleEnabled ? Color.appAccent : Color.secondary)
                                }
                                .accessibilityLabel("Aleatorio")

                                Button {
                                    player.previous()
                                } label: {
                                    Image(systemName: "backward.fill")
                                        .font(.title2)
                                        .foregroundStyle(player.hasPrevious ? Color.white : Color.secondary)
                                }
                                .disabled(!player.hasPrevious)
                                .accessibilityLabel("Anterior")

                                Button {
                                    player.togglePlayPause()
                                } label: {
                                    if case .loading = player.state {
                                        ProgressView()
                                            .tint(Color.appBackgroundDark)
                                            .frame(width: 64, height: 64)
                                            .background(Color.appAccent)
                                            .clipShape(Circle())
                                    } else {
                                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                            .font(.system(size: 28))
                                            .foregroundStyle(Color.appBackgroundDark)
                                            .frame(width: 64, height: 64)
                                            .background(Color.appAccent)
                                            .clipShape(Circle())
                                    }
                                }
                                .accessibilityLabel(player.isPlaying ? "Pausa" : "Reproducir")

                                Button {
                                    player.next()
                                } label: {
                                    Image(systemName: "forward.fill")
                                        .font(.title2)
                                        .foregroundStyle(player.hasNext ? Color.white : Color.secondary)
                                }
                                .disabled(!player.hasNext)
                                .accessibilityLabel("Siguiente")

                                Button {
                                    player.cycleRepeatMode()
                                } label: {
                                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                        .font(.title3)
                                        .foregroundStyle(player.repeatMode == .off ? Color.secondary : Color.appAccent)
                                }
                                .accessibilityLabel("Repetir")
                            }
                            .padding(.top, 6)

                            if case .error(let message) = player.state {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(Color.appError)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            Text("No hay ningún tema reproduciéndose.")
                                .foregroundStyle(.secondary)
                                .padding(.top, 80)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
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
    }
}

struct MiniPlayerBar: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    let onOpen: () -> Void
    @State private var artworkColor: Color?

    var body: some View {
        if let track = player.currentTrack {
            let cardColor = artworkColor ?? Color(white: 0.16)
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
