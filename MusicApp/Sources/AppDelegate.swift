import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var backgroundCompletionHandler: (() -> Void)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        _ = LocalCatalog.shared
        _ = NetworkMonitor.shared
        _ = DownloadsManager.shared
        _ = YouTubeDownloadsManager.shared
        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        if identifier == DownloadsManager.sessionIdentifier {
            AppDelegate.backgroundCompletionHandler = completionHandler
            _ = DownloadsManager.shared
        } else {
            completionHandler()
        }
    }
}
