import SwiftUI

struct TrackDownloadMenuItems: View {
    let track: Track
    @ObservedObject private var downloads = DownloadsManager.shared

    var body: some View {
        switch downloads.state(for: track.id) {
        case .notDownloaded:
            Button {
                downloads.startDownload(track: track, manual: true)
            } label: {
                Label("Descargar", systemImage: "arrow.down.circle")
            }
        case .downloading(let progress):
            Button(role: .destructive) {
                downloads.cancelDownload(trackID: track.id)
            } label: {
                Label("Cancelar descarga (\(Int((progress * 100).rounded()))%)", systemImage: "xmark.circle")
            }
        case .downloaded:
            Button(role: .destructive) {
                downloads.deleteDownload(trackID: track.id)
            } label: {
                Label("Eliminar descarga", systemImage: "trash")
            }
        case .failed:
            Button {
                downloads.startDownload(track: track, manual: true)
            } label: {
                Label("Reintentar descarga", systemImage: "arrow.clockwise")
            }
        }
    }
}

struct TrackDownloadButton: View {
    let track: Track
    @ObservedObject private var downloads = DownloadsManager.shared

    var body: some View {
        switch downloads.state(for: track.id) {
        case .notDownloaded:
            Button {
                downloads.startDownload(track: track, manual: true)
            } label: {
                Label("Descargar", systemImage: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
            }
            .buttonStyle(.plain)
        case .downloading(let progress):
            Button {
                downloads.cancelDownload(trackID: track.id)
            } label: {
                Label("\(Int((progress * 100).rounded()))%", systemImage: "stop.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .monospacedDigit()
            }
            .buttonStyle(.plain)
        case .downloaded:
            Label("Descargado", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.appAccent)
        case .failed:
            Button {
                downloads.startDownload(track: track, manual: true)
            } label: {
                Label("Reintentar", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appError)
            }
            .buttonStyle(.plain)
        }
    }
}
