import SwiftUI

struct TrackRow: View {
    let track: Track
    let configuration: ServerConfiguration
    let onTap: () -> Void
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @State private var showAddToList = false

    private var downloaded: Bool {
        downloads.isDownloaded(track.id)
    }

    private var canPlay: Bool {
        downloaded || network.isConnected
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
                    downloadIndicator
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

            Menu {
                Button {
                    showAddToList = true
                } label: {
                    Label("Agregar a lista", systemImage: "text.badge.plus")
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
        .sheet(isPresented: $showAddToList) {
            AddToListSheet(track: track, configuration: configuration)
        }
    }

    @ViewBuilder
    private var downloadIndicator: some View {
        switch downloads.state(for: track.id) {
        case .notDownloaded:
            EmptyView()
        case .downloading(let progress):
            Text("\(Int((progress * 100).rounded()))%")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .monospacedDigit()
        case .downloaded:
            Image(systemName: "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(Color.appAccent)
                .accessibilityLabel("Descargado")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(Color.appError)
                .accessibilityLabel("Error de descarga")
        }
    }
}
