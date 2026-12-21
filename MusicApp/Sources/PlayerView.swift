import SwiftUI

struct PlayerView: View {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Spacer()
                    Button("Cerrar") {
                        dismiss()
                    }
                }

                if let track = player.currentTrack {
                    CoverImage(track: track, pixelSize: 600, displaySize: 300, configuration: configuration)
                        .cornerRadius(12)
                        .shadow(radius: 8)

                    VStack(spacing: 6) {
                        Text(track.title)
                            .font(.title2)
                            .bold()
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                        Text(track.displayArtist)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text(track.displayAlbum)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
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
                        .disabled(player.duration <= 0)

                        HStack {
                            Text(player.currentTime.formattedDuration)
                                .monospacedDigit()
                            Spacer()
                            Text(player.duration.formattedDuration)
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 36) {
                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.title)
                        }
                        .disabled(!player.hasPrevious)

                        Button {
                            player.togglePlayPause()
                        } label: {
                            if case .loading = player.state {
                                ProgressView()
                                    .frame(width: 48, height: 48)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 36))
                                    .frame(width: 48, height: 48)
                            }
                        }

                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.title)
                        }
                        .disabled(!player.hasNext)
                    }
                    .padding(.top, 4)

                    if case .error(let message) = player.state {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("No hay ningún tema reproduciéndose.")
                        .foregroundStyle(.secondary)
                        .padding(.top, 80)
                }

                Spacer(minLength: 0)
            }
            .padding()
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
                Divider()
                HStack(spacing: 10) {
                    Button(action: onOpen) {
                        HStack(spacing: 10) {
                            CoverImage(track: track, pixelSize: 96, displaySize: 44, configuration: configuration)
                                .cornerRadius(4)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(track.title)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text(track.displayArtist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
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
                    }
                    .disabled(!player.hasPrevious)

                    Button {
                        player.togglePlayPause()
                    } label: {
                        if case .loading = player.state {
                            ProgressView()
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                        }
                    }

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .disabled(!player.hasNext)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color.gray.opacity(0.15))
        }
    }
}
