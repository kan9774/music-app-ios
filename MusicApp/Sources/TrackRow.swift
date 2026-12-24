import SwiftUI

struct TrackRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let track: Track
    let configuration: ServerConfiguration
    let player: AudioPlayerModel
    let showDownloadStatusLabel: Bool
    let swipeToRemove: (() -> Void)?
    let onTap: () -> Void
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @ObservedObject private var taste = TasteStore.shared
    @State private var showAddToList = false

    init(
        track: Track,
        configuration: ServerConfiguration,
        player: AudioPlayerModel,
        showDownloadStatusLabel: Bool = true,
        swipeToRemove: (() -> Void)? = nil,
        onTap: @escaping () -> Void
    ) {
        self.track = track
        self.configuration = configuration
        self.player = player
        self.showDownloadStatusLabel = showDownloadStatusLabel
        self.swipeToRemove = swipeToRemove
        self.onTap = onTap
    }

    private var downloaded: Bool {
        downloads.isDownloaded(track.id)
    }

    private var canPlay: Bool {
        downloaded || network.isConnected
    }

    private var downloadStatus: TrackDownloadStatus {
        DownloadStatusResolver.status(for: track)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    CoverImage(track: track, pixelSize: 96, displaySize: 48, configuration: configuration)
                        .cornerRadius(4)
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
                    if let duration = track.duration_seconds {
                        Text(duration.formattedDuration)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .opacity(canPlay ? 1 : 0.45)

            downloadButton

            Menu {
                Button {
                    taste.toggleLike(track)
                } label: {
                    Label(
                        taste.isLiked(track.id) ? "Quitar de Me gusta" : "Me gusta",
                        systemImage: taste.isLiked(track.id) ? "heart.fill" : "heart"
                    )
                }

                Divider()

                Button {
                    player.playNext(track, configuration: configuration)
                } label: {
                    Label("Reproducir a continuación", systemImage: "arrow.right.circle")
                }
                .disabled(!canPlay)

                Button {
                    player.addToQueue(track, configuration: configuration)
                } label: {
                    Label("Agregar a la cola", systemImage: "plus.circle")
                }
                .disabled(!canPlay)

                Divider()

                Button {
                    showAddToList = true
                } label: {
                    Label("Agregar a playlist", systemImage: "text.badge.plus")
                }
                Divider()
                TrackDownloadMenuItems(track: track)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Opciones de \(track.title)")
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if canPlay {
                Button {
                    player.addToQueue(track, configuration: configuration)
                } label: {
                    Label("Agregar a la cola", systemImage: "plus.circle")
                }
                .tint(theme.accent.color)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let swipeToRemove = swipeToRemove {
                Button(role: .destructive) {
                    swipeToRemove()
                } label: {
                    Label("Quitar", systemImage: "trash")
                }
            }
        }
        .sheet(isPresented: $showAddToList) {
            AddToListSheet(track: track, configuration: configuration)
        }
    }

    private var downloadButton: some View {
        DownloadStatusControl(status: downloadStatus, showLabel: showDownloadStatusLabel) {
            DownloadStatusAction.perform(for: track, status: downloadStatus)
        }
    }
}
