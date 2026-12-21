import SwiftUI

struct PlayerView: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        Spacer()
                        Button("Cerrar") {
                            dismiss()
                        }
                        .foregroundStyle(Color.appAccent)
                    }

                    if let track = player.currentTrack {
                        CoverImage(track: track, pixelSize: 600, displaySize: 300, configuration: configuration)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.appLine, lineWidth: 1)
                            )
                            .shadow(radius: 8)

                        VStack(spacing: 6) {
                            Text(track.title)
                                .font(.title2)
                                .bold()
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                            Text(track.displayArtist)
                                .font(.headline)
                                .foregroundStyle(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                            Text(track.displayAlbum)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.55))
                                .multilineTextAlignment(.center)
                        }

                        VStack(spacing: 6) {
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
                            .tint(Color.appLine)
                            .disabled(player.duration <= 0)

                            HStack {
                                Text(player.currentTime.formattedDuration)
                                    .monospacedDigit()
                                Spacer()
                                Text(player.duration.formattedDuration)
                                    .monospacedDigit()
                            }
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                        }

                        HStack(spacing: 36) {
                            Button {
                                player.previous()
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.title)
                                    .foregroundStyle(player.hasPrevious ? Color.appAccent : Color.appAccent.opacity(0.35))
                            }
                            .disabled(!player.hasPrevious)

                            Button {
                                player.togglePlayPause()
                            } label: {
                                if case .loading = player.state {
                                    ProgressView()
                                        .tint(Color.appAccent)
                                        .frame(width: 52, height: 52)
                                } else {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 36))
                                        .foregroundStyle(Color.appBackgroundDark)
                                        .frame(width: 52, height: 52)
                                        .background(Color.appAccent)
                                        .clipShape(Circle())
                                }
                            }

                            Button {
                                player.next()
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.title)
                                    .foregroundStyle(player.hasNext ? Color.appAccent : Color.appAccent.opacity(0.35))
                            }
                            .disabled(!player.hasNext)
                        }
                        .padding(.top, 4)

                        if case .error(let message) = player.state {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(Color.appLine)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text("No hay ningún tema reproduciéndose.")
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.top, 80)
                    }

                    Spacer(minLength: 0)
                }
                .padding()
            }
        }
    }
}

struct MiniPlayerBar: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    let onOpen: () -> Void

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.appLine)
                    .frame(height: 1)
                HStack(spacing: 10) {
                    Button(action: onOpen) {
                        HStack(spacing: 10) {
                            CoverImage(track: track, pixelSize: 96, displaySize: 44, configuration: configuration)
                                .cornerRadius(4)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(track.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(track.displayArtist)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    Button {
                        player.previous()
                    } label: {
                        Image(systemName: "backward.fill")
                            .foregroundStyle(player.hasPrevious ? Color.appAccent : Color.appAccent.opacity(0.35))
                    }
                    .disabled(!player.hasPrevious)

                    Button {
                        player.togglePlayPause()
                    } label: {
                        if case .loading = player.state {
                            ProgressView()
                                .tint(Color.appAccent)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundStyle(Color.appAccent)
                        }
                    }

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .foregroundStyle(player.hasNext ? Color.appAccent : Color.appAccent.opacity(0.35))
                    }
                    .disabled(!player.hasNext)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color.appBackgroundDark.opacity(0.95))
        }
    }
}
