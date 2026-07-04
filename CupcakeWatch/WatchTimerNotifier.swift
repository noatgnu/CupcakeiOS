import Foundation
import UserNotifications
import WatchKit

@MainActor
enum WatchTimerNotifier {
    static func requestAuthorizationIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func schedule(stepClientID: UUID, sectionTitle: String, stepNumber: Int, remainingSeconds: Int) {
        guard remainingSeconds > 0 else { return }
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Step \(stepNumber) Timer Complete"
        content.body = sectionTitle
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(remainingSeconds), repeats: false)
        let request = UNNotificationRequest(
            identifier: notificationID(for: stepClientID),
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }

    static func cancel(stepClientID: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [notificationID(for: stepClientID)]
        )
    }

    static func playHaptic(_ type: WKHapticType) {
        WKInterfaceDevice.current().play(type)
    }

    private static func notificationID(for stepClientID: UUID) -> String {
        "cupcake.watch.timer.\(stepClientID.uuidString)"
    }
}
