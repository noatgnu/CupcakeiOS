#if os(iOS)
import UIKit

final class UITestingSceneCleaner: NSObject, UIApplicationDelegate {
    private var hasCleanedStaleSessions = false
    private var keyWindowObserver: NSObjectProtocol?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-ax5") {
            keyWindowObserver = NotificationCenter.default.addObserver(
                forName: UIWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { notification in
                if let window = notification.object as? UIWindow {
                    window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                }
            }
            for scene in application.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                for window in scene.windows {
                    window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                }
            }
        }
        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == DeviceDownloadQueue.sessionIdentifier else {
            completionHandler()
            return
        }
        DeviceDownloadQueue.shared.backgroundEventsCompletion = completionHandler
        DeviceDownloadQueue.shared.activate()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        guard ProcessInfo.processInfo.arguments.contains("--ui-testing-reset-state"), !hasCleanedStaleSessions else { return }
        hasCleanedStaleSessions = true
        let activeSessions = Set(application.connectedScenes.map { $0.session })
        for session in application.openSessions where !activeSessions.contains(session) {
            application.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
        }
    }
}
#endif
