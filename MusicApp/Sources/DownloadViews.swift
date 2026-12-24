import SwiftUI

struct TrackDownloadMenuItems: View {
    let track: Track
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared

    private var status: TrackDownloadStatus {
        DownloadStatusResolver.status(for: track)
    }

    var body: some View {
        switch status {
        case .both:
            Button(role: .destructive) {
                downloads.deleteDownload(trackID: track.id)
            } label: {
                Label("Eliminar descarga", systemImage: "trash")
            }
        case .inLibraryOnly:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("En la PC · Pasar al iPhone", systemImage: "arrow.triangle.2.circlepath")
            }
        case .notInLibrary:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("Descargar de YouTube", systemImage: "arrow.down.circle")
            }
        case .pending:
            Button {
                DownloadStatusAction.perform(for: track, status: .pending)
            } label: {
                Label("Pendiente · Reintentar", systemImage: "clock")
            }
            Button(role: .destructive) {
                downloads.cancelDownload(trackID: track.id)
                youTubeDownloads.cancelRequests(forTrackID: track.id)
            } label: {
                Label("Quitar de pendientes", systemImage: "xmark.circle")
            }
        case .inProgress:
            Button(role: .destructive) {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("Cancelar descarga", systemImage: "xmark.circle")
            }
        case .error:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("Reintentar descarga", systemImage: "arrow.clockwise")
            }
        }
    }
}

struct TrackDownloadButton: View {
    @EnvironmentObject private var theme: ThemeStore
    let track: Track
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared

    private var status: TrackDownloadStatus {
        DownloadStatusResolver.status(for: track)
    }

    var body: some View {
        switch status {
        case .both:
            Label("Descargado", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.appSuccess)
        case .inLibraryOnly:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("En la PC · Pasar al iPhone", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
            }
            .buttonStyle(.plain)
        case .notInLibrary:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("Descargar de YouTube", systemImage: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent.color)
            }
            .buttonStyle(.plain)
        case .pending:
            Button {
                DownloadStatusAction.perform(for: track, status: .pending)
            } label: {
                Label("Pendiente", systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        case .inProgress:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("Descargando", systemImage: "stop.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        case .error:
            Button {
                DownloadStatusAction.perform(for: track, status: status)
            } label: {
                Label("Reintentar", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appWarning)
            }
            .buttonStyle(.plain)
        }
    }
}
