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
        .sheet(isPresented: $showAddToList) {
            AddToListSheet(track: track, configuration: configuration)
        }
    }

    @ViewBuilder
    private var downloadButton: some View {
        switch downloads.state(for: track.id) {
        case .notDownloaded:
            Button {
                downloads.startDownload(track: track, manual: true)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Descargar")
        case .downloading(let progress):
            Button {
                downloads.cancelDownload(trackID: track.id)
            } label: {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.2), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: max(0.02, progress))
                        .stroke(Color.appAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "stop.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 22, height: 22)
                .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancelar descarga")
        case .downloaded:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.appAccent)
                .frame(width: 32, height: 44)
                .accessibilityLabel("Descargado")
        case .failed:
            Button {
                downloads.startDownload(track: track, manual: true)
            } label: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.appError)
                    .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reintentar descarga")
        }
    }
}
