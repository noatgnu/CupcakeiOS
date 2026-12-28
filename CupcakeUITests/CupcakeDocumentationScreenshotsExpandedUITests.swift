import XCTest

#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class CupcakeDocumentationScreenshotsExpandedUITests: XCTestCase {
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
    func testExpandedCoverageDocumentationScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        signIn(app)
        waitForSignInSyncToFinish(in: app)
        maximizeWindowIfNeeded(in: app)

        documentProtocols(in: app)
        documentSessions(in: app)
        documentJobs(in: app)
        documentInventory(in: app)
    }


    @MainActor
    private func documentProtocols(in app: XCUIApplication) {
        openTab("Protocols", in: app)
        let protocolRow = findStaticText(containing: "Expression and purification of Rab10 (1-181)", in: app)
        XCTAssertTrue(protocolRow.waitForExistence(timeout: 15), "The seeded Rab10 protocol should be listed")
        captureScreenshot(name: "protocols-list", caption: "Protocols: your lab's reusable, versioned procedures.", in: app)

        waitUntilHittableAndTap(protocolRow)
        let sectionRow = findStaticText(containing: "Overnight culture", in: app)
        XCTAssertTrue(sectionRow.waitForExistence(timeout: 15), "The Rab10 protocol's sections should load")
        XCTAssertTrue(waitForTextAppearing("Phosphorylation", in: app, timeout: 15))
        captureScreenshot(name: "protocols-detail", caption: "A protocol's sections and steps.", in: app)

        let manageAccess = app.buttons["manageProtocolAccessButton"]
        if manageAccess.waitForExistence(timeout: 3), manageAccess.isHittable {
            waitUntilHittableAndTap(manageAccess)
        } else {
            tapToolbarButton("manageProtocolAccessButton", label: "Manage Access", in: app)
        }
        if waitForTextAppearing("Manage Access", in: app, timeout: 10) {
            captureScreenshot(name: "protocols-access", caption: "Sharing a protocol with specific editors and viewers.", in: app)
            dismissTopSheet(in: app)
        }

        waitUntilHittableAndTap(sectionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 15), "The Overnight culture steps should appear")
        captureScreenshot(name: "protocols-sections", caption: "Organizing a protocol into sections and steps.", in: app)

        popBackToTabs(in: app)
    }


    @MainActor
    private func documentSessions(in app: XCUIApplication) {
        openTab("Sessions", in: app)
        let sessionRow = findStaticText(containing: "Rab10 Prep, Batch 12", in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 15), "The seeded Rab10 session should be listed")
        captureScreenshot(name: "sessions-list", caption: "Sessions: your lab notebook for running a protocol step by step.", in: app)

        waitUntilHittableAndTap(sessionRow)
        XCTAssertTrue(waitForTextAppearing("Using a 200", in: app, timeout: 15), "The session's steps should appear")
        captureScreenshot(name: "sessions-detail", caption: "Recording notes, photos, and timers while running a session.", in: app)

        popBackToTabs(in: app)
    }


    @MainActor
    private func documentJobs(in app: XCUIApplication) {
        openTab("Jobs", in: app)
        let jobRow = app.descendants(matching: .any).matching(identifier: "jobRow_HEp-3 dormancy (PXD036453)").firstMatch
        XCTAssertTrue(jobRow.waitForExistence(timeout: 15), "The seeded HEp-3 job should be listed")
        captureScreenshot(name: "jobs-list", caption: "Jobs: submitting samples for instrument analysis and tracking metadata.", in: app)

        waitUntilHittableAndTap(jobRow)
        XCTAssertTrue(waitForTextAppearing("Translational Oncology Lab", in: app, timeout: 15))
        captureScreenshot(name: "jobs-detail", caption: "A job's funding, lab group, staff assignment, and metadata table.", in: app)

        let openEditor = app.buttons["openMetadataEditorButton"]
        scrollDownUntilVisible(openEditor, in: app)
        if openEditor.exists, openEditor.isHittable {
            waitUntilHittableAndTap(openEditor)
            let exportMenu = app.descendants(matching: .any).matching(identifier: "exportMenu").firstMatch
            XCTAssertTrue(exportMenu.waitForExistence(timeout: 15), "Metadata table editor should open")
            Thread.sleep(forTimeInterval: 0.8)
            captureScreenshot(name: "jobs-metadata-table", caption: "Reviewing and editing a job's sample metadata table.", wholeScreen: true, in: app)

            waitUntilHittableAndTap(exportMenu)
            Thread.sleep(forTimeInterval: 0.3)
            let annotationToggle = app.descendants(matching: .any).matching(
                NSPredicate(format: "identifier == %@ OR label == %@", "includeAnnotationToolToggle", "Name Cupcake in the SDRF")
            ).firstMatch
            XCTAssertTrue(annotationToggle.waitForExistence(timeout: 5), "The export menu should offer Name Cupcake in the SDRF")
            waitUntilHittableAndTap(annotationToggle)
            Thread.sleep(forTimeInterval: 0.6)
            if !annotationToggle.exists {
                waitUntilHittableAndTap(exportMenu)
                XCTAssertTrue(annotationToggle.waitForExistence(timeout: 5))
            }
            Thread.sleep(forTimeInterval: 0.4)
            captureScreenshot(name: "jobs-metadata-export", caption: "Exporting a metadata table as Excel or SDRF, with the app named in the SDRF file.", wholeScreen: true, in: app)
            #if os(macOS)
            app.typeKey(.escape, modifierFlags: [])
            #else
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).press()
            #endif
            Thread.sleep(forTimeInterval: 0.3)

            #if os(macOS)
            app.typeKey("w", modifierFlags: .command)
            Thread.sleep(forTimeInterval: 0.5)
            #else
            if UIDevice.current.userInterfaceIdiom == .pad {
                let doneButton = app.descendants(matching: .any).matching(identifier: "doneButton_metadata-table-detail").firstMatch
                XCTAssertTrue(doneButton.waitForExistence(timeout: 5), "The Metadata Table editor should offer Done on iPad")
                waitUntilHittableAndTap(doneButton, timeout: 5)
                if !doneButton.waitForNonExistence(timeout: 2) {
                    waitUntilHittableAndTap(doneButton, timeout: 5)
                }
                XCTAssertTrue(doneButton.waitForNonExistence(timeout: 5), "The Metadata Table editor should close")
            } else {
                let backButton = app.navigationBars.buttons.element(boundBy: 0)
                if backButton.waitForExistence(timeout: 3) {
                    waitUntilHittableAndTap(backButton, timeout: 5)
                }
            }
            #endif
        }

        popBackToTabs(in: app)
    }


    @MainActor
    private func documentInventory(in app: XCUIApplication) {
        openTab("Inventory", in: app)
        let storageRow = app.buttons["storageLocationRow_Proteomics Freezer"]
        XCTAssertTrue(storageRow.waitForExistence(timeout: 15), "The seeded freezer should be listed")
        captureScreenshot(name: "inventory-storage", caption: "Storage: a hierarchy of locations and the reagents stored in them.", in: app)

        waitUntilHittableAndTap(storageRow)
        XCTAssertTrue(waitForTextAppearing("Trypsin Gold", in: app, timeout: 15), "The freezer's reagent should appear")
        captureScreenshot(name: "inventory-storage-location", caption: "Browsing a storage location's contents.", in: app)

        let picker = firstExisting(app.segmentedControls["inventorySectionPicker"], app.radioGroups["inventorySectionPicker"], app.otherElements["inventorySectionPicker"])
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let instrumentsSegment = firstExisting(picker.radioButtons["Instruments"], picker.buttons["Instruments"])
        XCTAssertTrue(instrumentsSegment.waitForExistence(timeout: 5))
        waitUntilHittableAndTap(instrumentsSegment)
        let instrumentRow = findStaticText(containing: "LTQ Orbitrap Velos", in: app)
        XCTAssertTrue(instrumentRow.waitForExistence(timeout: 15), "The seeded instrument should be listed")
        captureScreenshot(name: "inventory-instruments", caption: "Instruments available for booking in the lab.", in: app)

        waitUntilHittableAndTap(instrumentRow)
        XCTAssertTrue(waitForTextAppearing("HEp-3 dormancy LC-MS/MS batch 1", in: app, timeout: 15), "The instrument's detail should load")
        captureScreenshot(name: "inventory-instrument-detail", caption: "An instrument's detail and booking.", in: app)
    }


    @MainActor
    private func maximizeWindowIfNeeded(in app: XCUIApplication) {
        #if os(macOS)
        let zoomButton = app.windows.firstMatch.buttons["_XCUI:FullScreenWindow"]
        if zoomButton.waitForExistence(timeout: 5) {
            zoomButton.press()
            Thread.sleep(forTimeInterval: 1)
        }
        #endif
    }

    @MainActor
    private func openTab(_ label: String, in app: XCUIApplication) {
        let tab = app.buttons["tab_\(label)"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Tab \"\(label)\" should exist")
        waitUntilHittableAndTap(tab)
        Thread.sleep(forTimeInterval: 0.3)
    }

    @MainActor
    private func popBackToTabs(in app: XCUIApplication) {
        #if os(macOS)
        return
        #else
        for _ in 0..<6 {
            if app.buttons["tab_Protocols"].exists || app.buttons["tab_Sessions"].exists {
                return
            }
            let backButton = app.navigationBars.buttons.element(boundBy: 0)
            guard backButton.waitForExistence(timeout: 1) else { return }
            waitUntilHittableAndTap(backButton, timeout: 1)
            Thread.sleep(forTimeInterval: 0.4)
        }
        #endif
    }

    @MainActor
    private func dismissKeyboardIfPresent(in app: XCUIApplication) {
        #if os(iOS)
        let continueTip = app.buttons["Continue"]
        if continueTip.waitForExistence(timeout: 1) {
            continueTip.press()
        }
        if app.keyboards.element.waitForExistence(timeout: 1) {
            let returnKey = firstExisting(app.keyboards.buttons["Return"], app.keyboards.buttons["search"], app.keyboards.buttons["Search"], app.keyboards.buttons["Done"])
            if returnKey.exists, returnKey.isHittable {
                returnKey.press()
            }
        }
        #endif
    }

    @MainActor
    private func dismissTopSheet(in app: XCUIApplication) {
        let doneButton = app.buttons["Done"]
        if doneButton.waitForExistence(timeout: 3) {
            doneButton.press()
            return
        }
        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) {
            cancelButton.press()
        }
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
    private func captureScreenshot(lineup: String? = nil, name: String, caption: String, wholeScreen: Bool = false, in app: XCUIApplication) {
        dismissBlockingAlertIfPresent(in: app)
        let resolvedLineup = lineup ?? "gui-\(lineupPrefix)"
        let attachmentName = "\(resolvedLineup)--\(name)"
        #if os(macOS)
        let window = app.windows.firstMatch
        let screenshot = window.exists ? window.screenshot() : XCUIScreen.main.screenshot()
        #else
        let screenshot = wholeScreen ? XCUIScreen.main.screenshot() : app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
        captions[attachmentName] = ManualShotEntry(lineup: resolvedLineup, name: name, caption: caption)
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
    private func findStaticText(containing substring: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", substring, substring)).firstMatch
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
}
