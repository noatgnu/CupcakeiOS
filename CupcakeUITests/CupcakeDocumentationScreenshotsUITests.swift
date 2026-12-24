import XCTest

#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class CupcakeDocumentationScreenshotsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        if !captions.isEmpty {
            let data = try! JSONEncoder().encode(captions)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
            attachment.name = "captions"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        super.tearDown()
    }

    #if os(macOS)
    private let lineupPrefix = "macos"
    #elseif os(iOS)
    private let lineupPrefix = UIDevice.current.userInterfaceIdiom == .pad ? "ipados" : "ios"
    #endif

    private struct ManualShotEntry: Encodable {
        let lineup: String
        let name: String
        let caption: String
    }

    private var captions: [String: ManualShotEntry] = [:]

    @MainActor
    func testSettingsScreensDocumentationScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        #if os(macOS)
        app.launchEnvironment["CUPCAKE_UI_TEST_DEVICE_LABEL"] = "Cupcake Mac (lab-mac)"
        #else
        app.launchEnvironment["CUPCAKE_UI_TEST_DEVICE_LABEL"] = "Cupcake iOS (lab-iphone)"
        #endif
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)

        openSettings(in: app)

        openSettingsSection("settingsSidebarItem_appearance", verifyText: "Appearance", in: app)
        captureScreenshot(name: "settings-appearance", caption: "Appearance settings: light, dark or follow the system, and per-step text size.", in: app)

        openSettingsSection("settingsSidebarItem_account", verifyText: "Account", in: app)
        captureScreenshot(name: "settings-account", caption: "Account settings: your profile and password.", in: app)

        openSettingsSection("settingsSidebarItem_deviceTokens", verifyText: "API Tokens", in: app)
        captureScreenshot(name: "settings-api-tokens", caption: "API Tokens: long-lived tokens for scripts and other devices to call the API directly.", in: app)

        openSettingsSection("settingsSidebarItem_connection", verifyText: "Connection", in: app)
        captureScreenshot(name: "settings-connection", caption: "Connection settings, including Work Offline.", in: app)

        openSettingsSection("settingsSidebarItem_protocolsIOAccount", verifyText: "protocols.io", in: app)
        captureScreenshot(name: "settings-protocols-io", caption: "Connecting a protocols.io account to import and export protocols.", in: app)

        openSettingsSection("settingsSidebarItem_metadata", verifyText: "Metadata", in: app)
        captureScreenshot(name: "settings-metadata", caption: "Metadata settings, including the default SDRF schema.", in: app)

        openSettingsSection("settingsSidebarItem_offlineOntologyData", verifyText: "Offline Ontology Data", in: app)
        captureScreenshot(name: "settings-offline-ontology-data", caption: "Downloading ontology data for offline use.", in: app)

        openSettingsSection("settingsSidebarItem_ontologyBrowser", verifyText: "Ontology Browser", in: app)
        captureScreenshot(name: "settings-ontology-browser", caption: "Browsing and searching ontology terms, offline or online.", in: app)

        openSettingsSection("settingsSidebarItem_vocabularyBrowser", verifyText: "Vocabularies", in: app)
        captureScreenshot(name: "settings-vocabularies", caption: "Browsing the vocabularies available to metadata columns.", in: app)

        openSettingsSection("settingsSidebarItem_transcription", verifyText: "Transcription", in: app)
        captureScreenshot(name: "settings-transcription", caption: "Transcription settings for audio and video annotations.", in: app)
    }

    @MainActor
    private func dismissBlockingAlertIfPresent(in app: XCUIApplication) {
        let okInAlert = app.alerts.buttons["OK"]
        let okInSheet = app.sheets.buttons["OK"]
        let okButton = firstExisting(okInAlert, okInSheet)
        guard okButton.exists else { return }
        okButton.press()
        Thread.sleep(forTimeInterval: 0.5)
    }

    @MainActor
    private func captureScreenshot(lineup: String? = nil, name: String, caption: String, in app: XCUIApplication) {
        dismissBlockingAlertIfPresent(in: app)
        let resolvedLineup = lineup ?? "gui-\(lineupPrefix)"
        let attachmentName = "\(resolvedLineup)--\(name)"
        #if os(macOS)
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        #else
        let screenshot = app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
        captions[attachmentName] = ManualShotEntry(lineup: resolvedLineup, name: name, caption: caption)
    }

    @MainActor
    private func openSettings(in app: XCUIApplication) {
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(waitForTextAppearing("Appearance", in: app, timeout: 10), "The Settings window should open via Cmd+,")
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app, verify: { self.waitForTextAppearing("Appearance", in: app, timeout: 3) })
        #endif
    }

    @MainActor
    private func openSettingsSection(_ identifier: String, verifyText: String, in app: XCUIApplication) {
        #if !os(macOS)
        let sidebarList = firstExisting(
            app.collectionViews["settingsSidebarList"],
            app.tables["settingsSidebarList"],
            app.otherElements["settingsSidebarList"]
        )
        if !sidebarList.exists {
            let doneButton = app.buttons["doneButton"]
            if doneButton.exists, doneButton.isHittable {
                doneButton.press()
            }
            openSettings(in: app)
        }
        #endif
        let sidebarItem = firstExisting(
            app.buttons[identifier],
            app.staticTexts[identifier],
            app.cells[identifier]
        )
        scrollDownUntilVisible(sidebarItem, within: "settingsSidebarList", in: app)
        XCTAssertTrue(sidebarItem.waitForExistence(timeout: 10), "Settings sidebar item \"\(identifier)\" should exist")
        waitUntilHittableAndTap(sidebarItem, timeout: 10)
        XCTAssertTrue(waitForTextAppearing(verifyText, in: app, timeout: 10), "\"\(verifyText)\" should appear after opening \"\(identifier)\"")
    }

    @MainActor
    private func signIn(_ app: XCUIApplication, baseURL: String = "http://127.0.0.1:8003/api/v1/", username: String = "testuser", password: String = "testuser123") {
        ensureSignedOut(in: app)
        let serverURLField = app.textFields["serverURLField"]
        XCTAssertTrue(serverURLField.waitForExistence(timeout: 10))
        replaceText(in: serverURLField, with: baseURL, in: app)

        let usernameField = app.textFields["usernameField"]
        usernameField.press()
        usernameField.typeText(username)

        let passwordField = app.secureTextFields["passwordField"]
        passwordField.press()
        passwordField.typeText(password)

        app.buttons["signInButton"].press()
        dismissSavePasswordPromptIfPresent()
    }

    @MainActor
    private func ensureSignedOut(in app: XCUIApplication, timeout: TimeInterval = 20) {
        let serverURLField = app.textFields["serverURLField"]
        if serverURLField.waitForExistence(timeout: 5) {
            return
        }

        #if os(macOS)
        let accountMenu = app.buttons["accountMenu"]
        guard accountMenu.waitForExistence(timeout: 5) else { return }
        accountMenu.press()
        let signOutMenuItem = firstExisting(app.menuItems["signOutButton"], app.buttons["signOutButton"])
        guard signOutMenuItem.waitForExistence(timeout: 5) else { return }
        signOutMenuItem.press()
        #else
        tapToolbarButton("settingsButton", label: "Settings", in: app, verify: { self.waitForTextAppearing("Account", in: app, timeout: 3) })
        let accountSidebarItem = firstExisting(app.buttons["settingsSidebarItem_account"], app.staticTexts["settingsSidebarItem_account"], app.cells["settingsSidebarItem_account"])
        scrollDownUntilVisible(accountSidebarItem, in: app)
        guard accountSidebarItem.waitForExistence(timeout: 5) else { return }
        accountSidebarItem.press()
        let signOutButton = app.buttons["signOutButton"]
        guard signOutButton.waitForExistence(timeout: 5) else { return }
        signOutButton.press()
        #endif

        XCTAssertTrue(serverURLField.waitForExistence(timeout: timeout), "Should return to the sign-in screen after signing out a pre-existing session")
        #if os(iOS)
        let doneButton = app.buttons["doneButton"]
        if doneButton.exists { doneButton.press() }
        #endif
    }

    @MainActor
    private func dismissSavePasswordPromptIfPresent() {
        dismissSavePasswordPrompt(waitingUpTo: 3)
    }

    @MainActor
    private func waitForSignInSyncToFinish(in app: XCUIApplication, timeout: TimeInterval = 30, stallTimeout: TimeInterval = 15) {
        let bannerQuery = app.staticTexts.matching(NSPredicate(format: "identifier == %@", "syncProgressBanner"))
        let deadline = Date().addingTimeInterval(timeout)
        var consecutiveAbsences = 0
        var lastText: String?
        var lastChangeTime = Date()
        while Date() < deadline {
            if let snapshot = try? bannerQuery.firstMatch.snapshot() {
                consecutiveAbsences = 0
                let valueText = (snapshot.value as? String) ?? ""
                let text = !valueText.isEmpty ? valueText : snapshot.label
                if text != lastText {
                    lastText = text
                    lastChangeTime = Date()
                } else if Date().timeIntervalSince(lastChangeTime) > stallTimeout {
                    XCTFail("Sign-in sync appears stalled: the sync banner has shown \"\(text)\" unchanged for more than \(Int(stallTimeout))s")
                    return
                }
            } else {
                if lastText != nil {
                    lastText = nil
                    lastChangeTime = Date()
                }
                consecutiveAbsences += 1
                if consecutiveAbsences >= 40 { return }
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    @MainActor
    private func replaceText(in field: XCUIElement, with newText: String, in app: XCUIApplication) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(newText, forType: .string)
        for _ in 0..<3 {
            field.press()
            field.typeKey("a", modifierFlags: .command)
            field.typeKey("v", modifierFlags: .command)
            if field.value as? String == newText { return }
        }
        XCTAssertEqual(field.value as? String, newText, "Failed to replace field text after multiple attempts")
        #else
        let placeholder = field.placeholderValue
        func matchesTarget() -> Bool {
            let current = field.value as? String
            if newText.isEmpty { return current == nil || current == "" || current == placeholder }
            return current == newText
        }
        let priorValue = field.value as? String
        let hasRealPriorContent = priorValue.map { !$0.isEmpty && $0 != newText && $0 != placeholder } ?? false
        if !hasRealPriorContent {
            waitUntilHittableAndTap(field)
            field.typeText(newText)
            if matchesTarget() { return }
        }

        for _ in 0..<5 {
            if matchesTarget() { return }
            waitUntilHittableAndTap(field)
            Thread.sleep(forTimeInterval: 0.5)
            waitUntilHittableAndTap(field)
            Thread.sleep(forTimeInterval: 0.3)
            waitUntilHittableAndTap(field)
            let selectAllItem = app.menuItems["Select All"]
            let cutItem = app.menuItems["Cut"]
            let alreadySelected = firstExisting(selectAllItem, cutItem)
            guard alreadySelected.waitForExistence(timeout: 3) else { continue }
            if selectAllItem.exists { selectAllItem.press() }
            if newText.isEmpty {
                field.typeText("\u{8}")
            } else {
                field.typeText(newText)
            }
            if matchesTarget() { return }
        }
        XCTAssertTrue(matchesTarget(), "Failed to replace field text after multiple attempts")
        #endif
    }

    @MainActor
    private func firstExisting(_ candidates: XCUIElement...) -> XCUIElement {
        for candidate in candidates where candidate.exists {
            return candidate
        }
        return candidates[0]
    }

    @MainActor
    private func waitUntilHittableAndTap(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !element.isHittable {
            Thread.sleep(forTimeInterval: 0.1)
        }
        Thread.sleep(forTimeInterval: 0.3)
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press()
    }

    @MainActor
    private func waitForTextAppearing(_ substring: String, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", substring, substring)
        if app.staticTexts.matching(predicate).firstMatch.waitForExistence(timeout: timeout) {
            return true
        }
        return app.buttons.matching(predicate).firstMatch.exists
    }

    @MainActor
    private func frontmostWindow(in app: XCUIApplication, matching identifierSubstring: String? = nil) -> XCUIElement {
        #if os(macOS)
        if let identifierSubstring {
            return app.windows.matching(NSPredicate(format: "identifier CONTAINS %@", identifierSubstring)).firstMatch
        }
        return app.windows.firstMatch
        #elseif os(iOS)
        if let identifierSubstring, UIDevice.current.userInterfaceIdiom == .pad {
            let match = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@", identifierSubstring)).firstMatch
            if match.exists { return match }
        }
        return app
        #else
        return app
        #endif
    }

    @MainActor
    private func directToolbarElement(_ identifier: String, in window: XCUIElement, timeout: TimeInterval) -> XCUIElement? {
        let asButton = window.buttons[identifier]
        if asButton.waitForExistence(timeout: timeout) { return asButton }
        let asMenuButton = window.menuButtons[identifier]
        if asMenuButton.waitForExistence(timeout: 1) { return asMenuButton }
        return nil
    }

    @MainActor
    private func overflowItem(labeled label: String, overflowIndex: Int? = nil, in overflow: XCUIElement, timeout: TimeInterval) -> XCUIElement {
        #if os(macOS)
        if let overflowIndex {
            let element = overflow.menuItems.element(boundBy: overflowIndex)
            _ = element.waitForExistence(timeout: timeout)
            return element
        }
        #endif
        let predicate = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", label, label)
        let menuItem = overflow.menuItems.matching(predicate).firstMatch
        if menuItem.waitForExistence(timeout: timeout) {
            return menuItem
        }
        let button = overflow.buttons.matching(predicate).firstMatch
        _ = button.waitForExistence(timeout: 1)
        return button
    }

    @MainActor
    private func tapToolbarButton(_ identifier: String, label: String, in app: XCUIApplication, window windowIdentifierSubstring: String? = nil, overflowIndex: Int? = nil, timeout: TimeInterval = 5, verify: (() -> Bool)? = nil) {
        let window = frontmostWindow(in: app, matching: windowIdentifierSubstring)
        if let direct = directToolbarElement(identifier, in: window, timeout: timeout) {
            if let verify {
                for _ in 0..<4 {
                    waitUntilHittableAndTap(direct, timeout: timeout)
                    if verify() { return }
                }
                return
            }
            waitUntilHittableAndTap(direct, timeout: timeout)
            return
        }

        let overflow = firstExisting(
            window.popUpButtons["more toolbar items"],
            window.buttons["more toolbar items"],
            window.buttons["More"]
        )
        guard overflow.waitForExistence(timeout: timeout) else {
            XCTFail("Neither \"\(identifier)\" nor a toolbar overflow menu was found")
            return
        }
        waitUntilHittableAndTap(overflow, timeout: timeout)

        #if os(macOS)
        let overflowSearchRoot = overflow
        #else
        let overflowSearchRoot = window
        #endif
        let itemInOverflow = overflowItem(labeled: label, overflowIndex: overflowIndex, in: overflowSearchRoot, timeout: timeout)
        XCTAssertTrue(itemInOverflow.exists, "\"\(label)\" was not found inside the toolbar overflow menu")
        itemInOverflow.press()
    }

    @MainActor
    private func scrollDownUntilVisible(_ element: XCUIElement, in app: XCUIApplication, window windowIdentifierSubstring: String? = nil, maxAttempts: Int = 15) {
        #if os(macOS)
        let window = frontmostWindow(in: app, matching: windowIdentifierSubstring)
        var attempts = 0
        while attempts < 6 {
            if element.exists, element.isHittable, element.frame.width > 0, element.frame.height > 0, window.frame.contains(element.frame) {
                return
            }
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.15))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.95))
            start.press(forDuration: 0.05, thenDragTo: end)
            attempts += 1
        }
        #else
        var scopedWindow: XCUIElement?
        if let windowIdentifierSubstring, UIDevice.current.userInterfaceIdiom == .pad {
            let match = app.windows.matching(NSPredicate(format: "identifier CONTAINS %@", windowIdentifierSubstring)).firstMatch
            if match.exists { scopedWindow = match }
        }
        var attempts = 0
        while attempts < maxAttempts {
            if element.exists, element.isHittable, element.frame.width > 0, element.frame.height > 0, app.frame.contains(element.frame) {
                return
            }
            if let scopedWindow {
                scopedWindow.swipeUp(velocity: .fast)
            } else {
                app.swipeUp(velocity: .fast)
            }
            attempts += 1
            Thread.sleep(forTimeInterval: 0.3)
        }
        #endif
    }

    @MainActor
    private func scrollDownUntilVisible(_ element: XCUIElement, within containerIdentifier: String, in app: XCUIApplication, maxAttempts: Int = 15) {
        func container() -> XCUIElement {
            firstExisting(app.collectionViews[containerIdentifier], app.tables[containerIdentifier], app.otherElements[containerIdentifier], app.scrollViews[containerIdentifier])
        }
        #if os(macOS)
        return
        #else
        var attempts = 0
        while attempts < maxAttempts {
            if element.exists, element.isHittable, element.frame.width > 0, element.frame.height > 0 {
                return
            }
            container().swipeUp(velocity: .fast)
            attempts += 1
        }
        #endif
    }
}
