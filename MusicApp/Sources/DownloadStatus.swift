import SwiftUI

/// Estado unificado de un tema combinando la biblioteca de la PC y la copia
/// descargada en el iPhone.
enum TrackDownloadStatus: Equatable {
    /// No está en la PC ni en el iPhone (resultado de YouTube).
    case notInLibrary
    /// Está en la PC pero falta bajarlo al iPhone.
    case inLibraryOnly
    /// Descarga en curso (en la PC o pasando al iPhone). `nil` si no hay porcentaje.
    case inProgress(progress: Double?)
    /// Está en la PC y también descargado en el iPhone.
    case both
    /// En la PC, esperando pasar al iPhone (sin Wi‑Fi o app cerrada).
    case pending
    /// Falló; tocar reintenta.
    case error(String)
}

enum DownloadStatusResolver {
    static func progressValue(_ progress: Double?) -> Double? {
        guard let progress = progress, progress > 0 else { return nil }
        return min(max(progress, 0), 1)
    }

    static func status(for track: Track) -> TrackDownloadStatus {
        let manager = DownloadsManager.shared
        switch manager.state(for: track.id) {
        case .downloaded:
            return .both
        case .downloading(let progress):
            return .inProgress(progress: progressValue(progress))
        case .pending:
            return .pending
        case .failed(let message):
            return .error(message)
        case .notDownloaded:
            break
        }

        if let request = YouTubeDownloadsManager.shared.request(for: track.id) {
            switch request.phase {
            case .error:
                return .error(request.errorMessage ?? "No se pudo descargar.")
            case .queued:
                return .inProgress(progress: nil)
            case .downloading:
                return .inProgress(progress: progressValue(request.progress))
            case .awaitingDevice:
                return YouTubeDownloadsManager.shared.autoPassToIPhone ? .pending : .inLibraryOnly
            }
        }
        return .inLibraryOnly
    }

    static func status(for item: SearchItem, libraryTrack: Track?) -> TrackDownloadStatus {
        let manager = DownloadsManager.shared
        let youTube = YouTubeDownloadsManager.shared
        let videoID = item.video_id
        let catalogTrack = libraryTrack
            ?? item.track_id.flatMap { LocalCatalog.shared.track(id: $0) }
            ?? LocalCatalog.shared.track(id: videoID)
        let request = youTube.request(for: videoID)
        let trackID = item.track_id ?? catalogTrack?.id ?? request?.trackID

        if let trackID = trackID, manager.isDownloaded(trackID) {
            return .both
        }
        if manager.isDownloaded(videoID) {
            return .both
        }

        if let trackID = trackID {
            switch manager.state(for: trackID) {
            case .downloaded:
                return .both
            case .downloading(let progress):
                return .inProgress(progress: progressValue(progress))
            case .pending:
                return .pending
            case .failed(let message):
                return .error(message)
            case .notDownloaded:
                break
            }
        }

        if let request = request {
            let requestTrackID = request.trackID ?? videoID
            if manager.isDownloaded(requestTrackID) {
                return .both
            }
            switch manager.state(for: requestTrackID) {
            case .downloaded:
                return .both
            case .downloading(let progress):
                return .inProgress(progress: progressValue(progress))
            case .pending:
                return .pending
            case .failed(let message):
                return .error(message)
            case .notDownloaded:
                break
            }
            switch request.phase {
            case .error:
                return .error(request.errorMessage ?? "No se pudo descargar.")
            case .queued:
                return .inProgress(progress: nil)
            case .downloading:
                return .inProgress(progress: progressValue(request.progress))
            case .awaitingDevice:
                return youTube.autoPassToIPhone ? .pending : .inLibraryOnly
            }
        }

        let inLibrary = item.in_library == true || item.track_id != nil || catalogTrack != nil
        if inLibrary {
            return .inLibraryOnly
        }
        if item.queued == true {
            return .inProgress(progress: nil)
        }
        return .notInLibrary
    }
}

enum DownloadStatusAction {
    static func perform(for track: Track, status: TrackDownloadStatus) {
        let manager = DownloadsManager.shared
        let youTube = YouTubeDownloadsManager.shared

        switch status {
        case .both:
            return
        case .notInLibrary, .inLibraryOnly:
            manager.startDownload(track: track, manual: true)
        case .pending:
            if let request = youTube.request(for: track.id), request.phase == .awaitingDevice {
                let trackID = request.trackID ?? track.id
                switch manager.state(for: trackID) {
                case .pending:
                    manager.startDownload(track: track, manual: true)
                default:
                    youTube.resumeDeviceTransfer(videoID: request.videoID)
                }
            } else {
                manager.startDownload(track: track, manual: true)
            }
        case .error:
            if let request = youTube.request(for: track.id) {
                if request.phase == .error {
                    youTube.retry(videoID: request.videoID)
                    return
                }
                let trackID = request.trackID ?? track.id
                if case .failed = manager.state(for: trackID) {
                    manager.startDownload(track: track, manual: true)
                    return
                }
                youTube.retry(videoID: request.videoID)
                return
            }
            manager.startDownload(track: track, manual: true)
        case .inProgress:
            switch manager.state(for: track.id) {
            case .downloading, .pending:
                manager.cancelDownload(trackID: track.id)
                return
            default:
                break
            }
            if let request = youTube.request(for: track.id) {
                youTube.cancel(videoID: request.videoID)
            }
        }
    }

    static func perform(for item: SearchItem, libraryTrack: Track?, status: TrackDownloadStatus) {
        let manager = DownloadsManager.shared
        let youTube = YouTubeDownloadsManager.shared
        let videoID = item.video_id
        let request = youTube.request(for: videoID)
        let trackID = item.track_id ?? libraryTrack?.id ?? request?.trackID
        let track: Track = libraryTrack
            ?? trackID.flatMap { LocalCatalog.shared.track(id: $0) }
            ?? item.makeTrack(trackID: trackID ?? videoID)

        switch status {
        case .both:
            return
        case .notInLibrary:
            youTube.enqueue(item: item)
        case .inLibraryOnly:
            manager.startDownload(track: track, manual: true)
        case .pending:
            if let request = request, request.phase == .awaitingDevice {
                let targetID = request.trackID ?? trackID ?? videoID
                switch manager.state(for: targetID) {
                case .pending:
                    manager.startDownload(track: track, manual: true)
                default:
                    youTube.resumeDeviceTransfer(videoID: videoID)
                }
            } else if let request = request {
                youTube.retry(videoID: request.videoID)
            } else {
                manager.startDownload(track: track, manual: true)
            }
        case .error:
            if let request = request, request.phase == .error {
                youTube.retry(videoID: videoID)
                return
            }
            if let targetID = trackID ?? request?.trackID {
                if case .failed = manager.state(for: targetID) {
                    let targetTrack = LocalCatalog.shared.track(id: targetID) ?? track
                    manager.startDownload(track: targetTrack, manual: true)
                    return
                }
            }
            youTube.retry(videoID: videoID)
        case .inProgress:
            if let targetID = trackID ?? request?.trackID {
                switch manager.state(for: targetID) {
                case .downloading, .pending:
                    manager.cancelDownload(trackID: targetID)
                    if let request = request, request.phase == .awaitingDevice {
                        youTube.cancel(videoID: videoID)
                    }
                    return
                default:
                    break
                }
            }
            youTube.cancel(videoID: videoID)
        }
    }

    /// Descarga en lote desde una mezcla de Explorar. Respeta
    /// «Pasar al iPhone automáticamente»: los temas que ya están en la PC solo
    /// se pasan al iPhone si el ajuste está activado; si no, quedan en la PC
    /// esperando que se toque el ícono de sincronizar en cada tema.
    static func performBatchDownload(
        for item: SearchItem,
        libraryTrack: Track?,
        status: TrackDownloadStatus
    ) {
        switch status {
        case .both, .inProgress:
            return
        case .inLibraryOnly:
            guard YouTubeDownloadsManager.shared.autoPassToIPhone else { return }
            perform(for: item, libraryTrack: libraryTrack, status: status)
        case .notInLibrary, .pending, .error:
            perform(for: item, libraryTrack: libraryTrack, status: status)
        }
    }
}

struct DownloadStatusControl: View {
    @EnvironmentObject private var theme: ThemeStore
    let status: TrackDownloadStatus
    var showLabel: Bool = false
    let action: () -> Void

    var body: some View {
        switch status {
        case .both:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.appSuccess)
                .frame(minWidth: 32, minHeight: 44)
                .accessibilityLabel("Descargado en el iPhone y en la PC")
        case .inProgress(let progress):
            Button(action: action) {
                Group {
                    if let progress = progress, progress > 0 {
                        ProgressView(value: min(max(progress, 0), 1))
                            .progressViewStyle(.circular)
                    } else {
                        ProgressView()
                            .progressViewStyle(.circular)
                    }
                }
                .tint(theme.accent.color)
                .frame(minWidth: 32, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Descarga en curso. Tocar para cancelar")
        case .notInLibrary:
            Button(action: action) {
                Image(systemName: "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(minWidth: 32, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Descargar de YouTube")
        case .inLibraryOnly:
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.85))
                    if showLabel {
                        Text("En la PC")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("En la PC. Tocar para pasar al iPhone")
        case .pending:
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.85))
                    if showLabel {
                        Text("Pendiente")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pendiente de pasar al iPhone")
        case .error:
            Button(action: action) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.appWarning)
                    .frame(minWidth: 32, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Error de descarga. Tocar para reintentar")
        }
    }
}
