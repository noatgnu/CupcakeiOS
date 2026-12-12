import XCTest

func dismissSavePasswordPrompt(waitingUpTo timeout: TimeInterval = 0) {
    #if !os(macOS)
    let candidates = [
        XCUIApplication().buttons["Not Now"],
        XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Not Now"]
    ]
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
        if let notNow = candidates.first(where: { $0.exists }) {
            notNow.press()
            return
        }
        if timeout > 0 { Thread.sleep(forTimeInterval: 0.3) }
    } while Date() < deadline
    #endif
}
