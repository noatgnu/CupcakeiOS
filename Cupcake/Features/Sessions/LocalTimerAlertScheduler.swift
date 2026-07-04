import Foundation
import UserNotifications

enum LocalTimerAlertScheduler {
    private static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-reset-state")
    }

    private static func identifier(for timerClientID: UUID) -> String {
        "cupcake.timer.\(timerClientID.uuidString)"
    }

    static func schedule(timerClientID: UUID, stepDescription: String?, remainingSeconds: Int) {
        guard !isUITesting, remainingSeconds > 0 else { return }
        let id = identifier(for: timerClientID)
        let excerpt = stepDescription?
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let body = (excerpt?.isEmpty == false) ? String(excerpt!.prefix(120)) : "Step timer completed."
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Timer Finished"
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(remainingSeconds), repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.add(request)
        }
    }

    static func cancel(timerClientID: UUID) {
        guard !isUITesting else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: timerClientID)])
    }
}
