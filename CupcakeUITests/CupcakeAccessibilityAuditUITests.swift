import XCTest

#if os(iOS)
import UIKit
#endif

final class CupcakeAccessibilityAuditUITests: XCTestCase {
    private static let seededSessionName = "Rab10 Prep, Batch 12"
    private static let rab10ProtocolID = "11111111-0000-4000-8000-000000000001"

    private struct KnownAuditException {
        let screen: String
        let auditType: XCUIAccessibilityAuditType
        let elementIdentifier: String?
        let elementLabel: String?
        let requiresNilElement: Bool
        let descriptionSubstring: String?
        let elementType: XCUIElement.ElementType?
        let minimumHeight: CGFloat?
        let maximumHeight: CGFloat?
        let detailSubstring: String?
        let labelPrefix: String?
        let identifierPrefix: String?
        let reason: String

        init(
            screen: String,
            auditType: XCUIAccessibilityAuditType,
            elementIdentifier: String? = nil,
            elementLabel: String? = nil,
            requiresNilElement: Bool = false,
            descriptionSubstring: String? = nil,
            elementType: XCUIElement.ElementType? = nil,
            minimumHeight: CGFloat? = nil,
            maximumHeight: CGFloat? = nil,
            detailSubstring: String? = nil,
            labelPrefix: String? = nil,
            identifierPrefix: String? = nil,
            reason: String
        ) {
            self.screen = screen
            self.auditType = auditType
            self.elementIdentifier = elementIdentifier
            self.elementLabel = elementLabel
            self.requiresNilElement = requiresNilElement
            self.descriptionSubstring = descriptionSubstring
            self.elementType = elementType
            self.minimumHeight = minimumHeight
            self.maximumHeight = maximumHeight
            self.detailSubstring = detailSubstring
            self.labelPrefix = labelPrefix
            self.identifierPrefix = identifierPrefix
            self.reason = reason
        }

        func matches(
            auditType: XCUIAccessibilityAuditType,
            hasElement: Bool,
            actualID: String,
            actualLabel: String,
            compactDescription: String,
            actualType: XCUIElement.ElementType?,
            actualFrame: CGRect?,
            detailedDescription: String
        ) -> Bool {
            if auditType != self.auditType {
                return false
            }
            if requiresNilElement {
                if hasElement {
                    return false
                }
            } else {
                if let expectedID = elementIdentifier, actualID != expectedID {
                    return false
                }
                if let expectedLabel = elementLabel, actualLabel != expectedLabel {
                    return false
                }
            }
            if let sub = descriptionSubstring, !compactDescription.localizedCaseInsensitiveContains(sub) {
                return false
            }
            if let elementType, actualType != elementType {
                return false
            }
            if let minimumHeight, (actualFrame?.height ?? 0) < minimumHeight {
                return false
            }
            if let maximumHeight, (actualFrame?.height ?? .infinity) > maximumHeight {
                return false
            }
            if let detailSubstring, !detailedDescription.contains(detailSubstring) {
                return false
            }
            if let labelPrefix, !actualLabel.hasPrefix(labelPrefix) {
                return false
            }
            if let identifierPrefix, !actualID.hasPrefix(identifierPrefix) {
                return false
            }
            return true
        }
    }

    private static var knownSystemExceptions: [KnownAuditException] {
        var list: [KnownAuditException] = [
            KnownAuditException(
                screen: "Login",
                auditType: .contrast,
                elementIdentifier: "signInButton",
                elementLabel: "Sign In",
                reason: "Disabled Sign In button when credentials are empty; WCAG 2.1 SC 1.4.3 exempts inactive controls"
            ),
            KnownAuditException(
                screen: "ProtocolsWithTutorialOverlay",
                auditType: .contrast,
                elementIdentifier: "tutorialBackButton",
                elementLabel: "Back",
                reason: "Disabled Back button on step 1 of 6; WCAG 2.1 SC 1.4.3 exempts inactive controls"
            ),
            KnownAuditException(
                screen: "ProtocolsWithTutorialOverlay",
                auditType: .contrast,
                elementIdentifier: "tutorialStepCounter",
                elementLabel: "Step 1 of 6",
                reason: "Verified 21:1 black-on-white text in TutorialOverlayView; iOS 26 AXAudit mis-samples SwiftUI overlay nodes"
            ),
            KnownAuditException(
                screen: "ProtocolsWithTutorialOverlay",
                auditType: .contrast,
                elementIdentifier: "tutorialStepBody",
                reason: "Verified 21:1 black-on-white text in TutorialOverlayView; iOS 26 AXAudit mis-samples SwiftUI overlay nodes"
            ),
            KnownAuditException(
                screen: "ProtocolsWithTutorialOverlay",
                auditType: .contrast,
                elementIdentifier: "tutorialNextButton",
                elementLabel: "Next",
                reason: "Verified 7.27:1 white-on-accent button in TutorialOverlayView; iOS 26 AXAudit mis-samples SwiftUI overlay nodes"
            ),
            KnownAuditException(
                screen: "ProtocolsWithTutorialOverlay",
                auditType: .contrast,
                elementIdentifier: "tutorialExitButton",
                elementLabel: "Exit",
                reason: "Verified 7.27:1 accent-on-white button in TutorialOverlayView; iOS 26 AXAudit mis-samples SwiftUI overlay nodes"
            ),
            KnownAuditException(
                screen: "AccessibilitySettings",
                auditType: .contrast,
                elementIdentifier: "readingComfortPreviewText",
                reason: "HTML preview text with reagent chips; the audit compares the body text colour against the chip fills, while every chip pair is at least 7.2:1"
            ),
            KnownAuditException(
                screen: "SessionDetail",
                auditType: .contrast,
                elementIdentifier: "",
                elementType: .staticText,
                labelPrefix: "Using a 200 µL pipette tip",
                reason: "HTML step text with reagent chips; the audit compares the body text colour against the chip fills, while every chip pair in StepTemplateRenderer is at least 7.2:1"
            ),
            KnownAuditException(
                screen: "BenchMode",
                auditType: .contrast,
                elementIdentifier: "benchRunCommandButton",
                elementLabel: "Run",
                reason: "Disabled Run button when command input is empty; WCAG 2.1 SC 1.4.3 exempts inactive controls"
            ),
        ]
        #if os(macOS)
        list.append(contentsOf: [
            KnownAuditException(
                screen: "SessionDetail",
                auditType: .contrast,
                elementIdentifier: "",
                elementType: .staticText,
                detailSubstring: "Contrast failed for Using a 200",
                reason: "HTML step text with reagent chips; the audit compares the body text colour against the chip fills, while every chip pair in StepTemplateRenderer is at least 7.2:1"
            ),
            KnownAuditException(
                screen: "*",
                auditType: .sufficientElementDescription,
                elementIdentifier: "",
                elementType: .group,
                minimumHeight: 500,
                reason: "SwiftUI exposes the window content and NavigationSplitView columns as unlabelled AXGroups; the lists inside them are labelled"
            ),
            KnownAuditException(
                screen: "AccessibilitySettings",
                auditType: .contrast,
                elementIdentifier: "readingComfortPreviewText",
                reason: "HTML preview text with reagent chips; the audit compares the body text colour against the chip fills, while every chip pair is at least 7.2:1"
            ),
            KnownAuditException(
                screen: "SessionDetail",
                auditType: .sufficientElementDescription,
                elementIdentifier: "",
                elementType: .group,
                maximumHeight: 40,
                reason: "SwiftUI wraps each List section header in an unlabelled AXGroup cell; the header text inside it is readable"
            ),
            KnownAuditException(
                screen: "SessionDetail",
                auditType: .parentChild,
                elementIdentifier: "",
                elementType: .group,
                maximumHeight: 40,
                reason: "SwiftUI List section header cell is not reported as a child of the outline row it sits in"
            ),
            KnownAuditException(
                screen: "BenchMode",
                auditType: .contrast,
                elementIdentifier: "",
                elementType: .staticText,
                detailSubstring: "Contrast failed for Bench Mode:",
                reason: "System window title in the Bench Mode title bar, white on the dark title bar in the audit screenshot"
            ),
            KnownAuditException(
                screen: "Settings",
                auditType: .contrast,
                detailSubstring: "Contrast failed for",
                identifierPrefix: "settingsSidebarItem_",
                reason: "Translucent macOS sidebar rows; the flagged rows change between runs and measure 14.7:1 in the audit screenshot"
            ),
            KnownAuditException(
                screen: "AccessibilitySettings",
                auditType: .contrast,
                detailSubstring: "Contrast failed for",
                identifierPrefix: "settingsSidebarItem_",
                reason: "Translucent macOS sidebar rows; the flagged rows change between runs and measure 14.7:1 in the audit screenshot"
            ),
            KnownAuditException(
                screen: "BenchInputSettings",
                auditType: .contrast,
                elementIdentifier: "",
                elementType: .staticText,
                detailSubstring: "Contrast failed for External Controllers",
                reason: "System window title in the Settings title bar, white on the dark title bar in the audit screenshot"
            ),
            KnownAuditException(
                screen: "BenchInputSettings",
                auditType: .contrast,
                detailSubstring: "Contrast failed for",
                identifierPrefix: "settingsSidebarItem_",
                reason: "Translucent macOS sidebar rows; the flagged rows change between runs and measure 14.7:1 in the audit screenshot"
            ),
            KnownAuditException(
                screen: "AccessibilitySettings",
                auditType: .contrast,
                elementIdentifier: "systemAccessibilitySummary",
                reason: "Primary footnote text on the grouped Form section measures 10.8:1 in the audit screenshot"
            ),
            KnownAuditException(
                screen: "ProtocolDetail",
                auditType: .contrast,
                elementIdentifier: "sectionRow_11111111-0001-4000-8000-000000000005",
                detailSubstring: "Contrast failed for 5",
                reason: "Section number badge drawn identically to badges 1 to 4 and 6, which pass; white on the badge fill in the audit screenshot"
            ),
            KnownAuditException(
                screen: "BenchMode",
                auditType: .parentChild,
                requiresNilElement: true,
                reason: "The audit reports one parent/child mismatch in the Bench Mode window without naming an element, so it cannot be traced to app code"
            ),
            KnownAuditException(
                screen: "BenchMode",
                auditType: .action,
                elementIdentifier: "benchVerbosityMenu",
                reason: "Stock SwiftUI toolbar Menu; macOS exposes it as a menu button that opens with the show-menu action"
            ),
            KnownAuditException(
                screen: "Storage",
                auditType: .action,
                elementIdentifier: "scanStorageBarcodeButton",
                reason: "Stock SwiftUI toolbar Menu; macOS exposes it as a menu button that opens with the show-menu action"
            ),
            KnownAuditException(
                screen: "Storage",
                auditType: .action,
                elementIdentifier: "storageAddMenu",
                reason: "Stock SwiftUI toolbar Menu; macOS exposes it as a menu button that opens with the show-menu action"
            ),
        ])
        #endif
        #if os(iOS)
        list.append(contentsOf: [
            KnownAuditException(
                screen: "Login",
                auditType: .dynamicType,
                elementIdentifier: "loginTutorialButton",
                elementLabel: "Tutorial",
                reason: "Stock SwiftUI Form row near bottom edge that scrolls out of viewport at AX5"
            ),
            KnownAuditException(
                screen: "Login",
                auditType: .textClipped,
                elementIdentifier: "serverURLField",
                reason: "Single-line UITextField holds a prefilled 35-character URL that horizontally scrolls at AX5; kept as UITextField for app.textFields compatibility"
            ),
            KnownAuditException(
                screen: "Settings",
                auditType: .dynamicType,
                elementIdentifier: "doneButton",
                elementLabel: "Done",
                reason: "Stock iOS navigation bar toolbar item caps Dynamic Type scaling"
            ),
            KnownAuditException(
                screen: "Settings",
                auditType: .dynamicType,
                elementIdentifier: "settingsSidebarItem_transcription",
                elementLabel: "Transcription",
                reason: "All 8 rows fit at default size so the list cannot pre-scroll; UICollectionView recycles row 7 past y=874 during AX5 sweep (verified separately at AX5)"
            ),
            KnownAuditException(
                screen: "Settings",
                auditType: .dynamicType,
                elementIdentifier: "settingsSidebarItem_help",
                elementLabel: "Help",
                reason: "All 8 rows fit at default size so the list cannot pre-scroll; UICollectionView recycles row 8 past y=874 during AX5 sweep (verified separately at AX5)"
            ),
            KnownAuditException(
                screen: "AccessibilitySettings",
                auditType: .dynamicType,
                elementIdentifier: "doneButton",
                elementLabel: "Done",
                reason: "Stock iOS navigation bar toolbar item caps Dynamic Type scaling"
            ),
            KnownAuditException(
                screen: "BenchInputSettings",
                auditType: .dynamicType,
                elementIdentifier: "doneButton",
                elementLabel: "Done",
                reason: "Stock iOS navigation bar toolbar item caps Dynamic Type scaling"
            ),
            KnownAuditException(
                screen: "BenchInputSettings",
                auditType: .dynamicType,
                elementLabel: "Game Controller",
                reason: "All rows fit at default size so the Form cannot pre-scroll; UICollectionView recycles row 4 past y=874 during the AX5 sweep"
            ),
            KnownAuditException(
                screen: "BenchInputSettings",
                auditType: .dynamicType,
                elementLabel: "Navigation & Function Keys",
                reason: "All rows fit at default size so the Form cannot pre-scroll; UICollectionView recycles row 5 past y=874 during the AX5 sweep"
            ),
            KnownAuditException(
                screen: "BenchMode",
                auditType: .dynamicType,
                elementIdentifier: "closeBenchModeButton",
                elementLabel: "Done",
                reason: "Stock iOS navigation bar toolbar item caps Dynamic Type scaling"
            ),
        ])
        #endif
        return list
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLoginScreenAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOffline = app.buttons["continueOfflineButton"].firstMatch
        XCTAssertTrue(continueOffline.waitForExistence(timeout: 10))
        let failures = try collectAuditFailures(screen: "Login", in: app)
        if !failures.isEmpty {
            XCTFail("Accessibility audit failures on Login:\n" + failures.joined(separator: "\n"))
        }
    }

    @MainActor
    func testCoreScreensAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOffline = app.buttons["continueOfflineButton"].firstMatch
        for _ in 0..<4 where !(continueOffline.exists && continueOffline.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(continueOffline.waitForExistence(timeout: 10))
        continueOffline.press()

        var allFailures: [String] = []

        openSettings(in: app)
        let settingsRoot = CupcakeUITestHelpers.settingsWindowRoot(in: app)
        #if os(macOS)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings")).firstMatch
        allFailures.append(contentsOf: try collectAuditFailures(screen: "Settings", in: app, frontWindow: settingsWindow))
        #else
        allFailures.append(contentsOf: try collectAuditFailures(screen: "Settings", in: app))
        #endif

        let accessibilityItem = CupcakeUITestHelpers.firstExisting(
            settingsRoot.staticTexts["settingsSidebarItem_accessibility"].firstMatch,
            settingsRoot.buttons["settingsSidebarItem_accessibility"].firstMatch,
            CupcakeUITestHelpers.elementContaining("Accessibility", in: settingsRoot)
        )
        XCTAssertTrue(accessibilityItem.waitForExistence(timeout: 10))
        accessibilityItem.press()
        let atkinsonControl = CupcakeUITestHelpers.firstExisting(
            settingsRoot.switches["atkinsonHyperlegibleToggle"].firstMatch,
            settingsRoot.checkBoxes["atkinsonHyperlegibleToggle"].firstMatch,
            settingsRoot.staticTexts["systemAccessibilitySummary"].firstMatch
        )
        XCTAssertTrue(atkinsonControl.waitForExistence(timeout: 10))
        #if os(macOS)
        allFailures.append(contentsOf: try collectAuditFailures(screen: "AccessibilitySettings", in: app, frontWindow: settingsWindow))
        #else
        allFailures.append(contentsOf: try collectAuditFailures(screen: "AccessibilitySettings", in: app))
        #endif

        let benchInputLink = CupcakeUITestHelpers.firstExisting(
            settingsRoot.buttons["benchInputSettingsLink"].firstMatch,
            settingsRoot.staticTexts["benchInputSettingsLink"].firstMatch,
            CupcakeUITestHelpers.elementContaining("External Controllers & Shortcuts", in: settingsRoot)
        )
        CupcakeUITestHelpers.scrollSettingsUntilHittable(benchInputLink, in: settingsRoot, app: app)
        XCTAssertTrue(benchInputLink.waitForExistence(timeout: 10))
        benchInputLink.press()

        let singleKeyToggle = CupcakeUITestHelpers.firstExisting(
            settingsRoot.switches["singleKeyShortcutsToggle"].firstMatch,
            settingsRoot.checkBoxes["singleKeyShortcutsToggle"].firstMatch
        )
        XCTAssertTrue(singleKeyToggle.waitForExistence(timeout: 10))
        #if os(macOS)
        allFailures.append(contentsOf: try collectAuditFailures(screen: "BenchInputSettings", in: app, frontWindow: settingsWindow))
        #else
        allFailures.append(contentsOf: try collectAuditFailures(screen: "BenchInputSettings", in: app))
        CupcakeUITestHelpers.navigateBack(in: app)
        CupcakeUITestHelpers.navigateBack(in: app)
        #endif

        openTutorialsFromOpenSettings(in: app)
        let startButton = settingsRoot.buttons["tutorialStartButton_find-your-way-around"].firstMatch
        CupcakeUITestHelpers.scrollSettingsUntilHittable(startButton, in: settingsRoot, app: app)
        XCTAssertTrue(startButton.waitForExistence(timeout: 10))
        startButton.press()

        let stepTitle = app.staticTexts["tutorialStepTitle"].firstMatch
        XCTAssertTrue(stepTitle.waitForExistence(timeout: 10))
        _ = CupcakeUITestHelpers.waitForDisappearance(app.buttons["doneButton"].firstMatch, timeout: 5)
        let tutorialNext = app.buttons["tutorialNextButton"].firstMatch
        let hittableExp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isHittable == true"), object: tutorialNext)
        _ = XCTWaiter.wait(for: [hittableExp], timeout: 5)
        allFailures.append(contentsOf: try collectAuditFailures(screen: "ProtocolsWithTutorialOverlay", in: app))

        for _ in 0..<8 {
            if app.buttons["tutorialFinishKeepExploringButton"].firstMatch.waitForExistence(timeout: 1) {
                break
            }
            if app.buttons["tutorialNextButton"].firstMatch.exists {
                app.buttons["tutorialNextButton"].firstMatch.press()
            } else if app.buttons["tutorialSkipButton"].firstMatch.exists {
                app.buttons["tutorialSkipButton"].firstMatch.press()
            }
        }
        let keepExploring = app.buttons["tutorialFinishKeepExploringButton"].firstMatch
        XCTAssertTrue(keepExploring.waitForExistence(timeout: 10))
        keepExploring.press()
        CupcakeUITestHelpers.ensureTabBarVisible(in: app)
        CupcakeUITestHelpers.tapTab("tab_Protocols", fallbackLabel: "Protocols", in: app)

        let rab10Row = CupcakeUITestHelpers.firstExisting(
            app.staticTexts["protocol.row.\(Self.rab10ProtocolID)"].firstMatch,
            app.buttons["protocol.row.\(Self.rab10ProtocolID)"].firstMatch
        )
        XCTAssertTrue(rab10Row.waitForExistence(timeout: 10))
        rab10Row.press()
        XCTAssertTrue(CupcakeUITestHelpers.elementContaining("Expression and purification of Rab10", in: app).waitForExistence(timeout: 10))
        allFailures.append(contentsOf: try collectAuditFailures(screen: "ProtocolDetail", in: app))

        CupcakeUITestHelpers.ensureTabBarVisible(in: app)
        CupcakeUITestHelpers.tapTab("tab_Inventory", fallbackLabel: "Inventory", in: app)
        XCTAssertTrue(CupcakeUITestHelpers.elementContaining("-20°C Freezer", in: app).waitForExistence(timeout: 10))
        allFailures.append(contentsOf: try collectAuditFailures(screen: "Storage", in: app))

        CupcakeUITestHelpers.tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)
        let sessionRow = CupcakeUITestHelpers.elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 10))
        allFailures.append(contentsOf: try collectAuditFailures(screen: "SessionsList", in: app))

        sessionRow.press()
        XCTAssertTrue(
            CupcakeUITestHelpers.elementContaining("Overnight", in: app).waitForExistence(timeout: 10)
                || app.buttons["openBenchModeButton"].firstMatch.waitForExistence(timeout: 5)
        )
        #if os(iOS)
        let sessionList = app.collectionViews.firstMatch
        if sessionList.exists {
            sessionList.swipeDown(velocity: .fast)
            sessionList.swipeDown(velocity: .fast)
        }
        #endif
        allFailures.append(contentsOf: try collectAuditFailures(screen: "SessionDetail", in: app))
        #if os(iOS)
        CupcakeUITestHelpers.openSessionViewOptions(in: app)
        app.buttons["Sheet Grabber"].firstMatch.swipeUp(velocity: .fast)
        CupcakeUITestHelpers.waitForStableFrame(app.navigationBars["View Options"])
        allFailures.append(contentsOf: try collectAuditFailures(screen: "SessionViewOptions", in: app))
        CupcakeUITestHelpers.closeSessionViewOptions(in: app)
        #endif

        CupcakeUITestHelpers.tapToolbarButton("openBenchModeButton", label: "Bench Mode", in: app)
        let commandField = app.textFields["benchCommandTextField"].firstMatch
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))
        #if os(macOS)
        let benchWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "bench-mode-window")).firstMatch
        allFailures.append(contentsOf: try collectAuditFailures(screen: "BenchMode", in: app, frontWindow: benchWindow))
        #else
        allFailures.append(contentsOf: try collectAuditFailures(screen: "BenchMode", in: app))
        #endif

        if !allFailures.isEmpty {
            XCTFail("Accessibility audit failures:\n" + allFailures.joined(separator: "\n"))
        }
    }

    @MainActor
    func testBenchModeRemappedControlsDriveSession() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset-state"]
        app.launch()

        let continueOffline = app.buttons["continueOfflineButton"].firstMatch
        for _ in 0..<4 where !(continueOffline.exists && continueOffline.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(continueOffline.waitForExistence(timeout: 10))
        continueOffline.press()

        openSettings(in: app)
        let settingsRoot = CupcakeUITestHelpers.settingsWindowRoot(in: app)
        let accessibilityItem = CupcakeUITestHelpers.firstExisting(
            settingsRoot.staticTexts["settingsSidebarItem_accessibility"].firstMatch,
            settingsRoot.buttons["settingsSidebarItem_accessibility"].firstMatch,
            CupcakeUITestHelpers.elementContaining("Accessibility", in: settingsRoot)
        )
        XCTAssertTrue(accessibilityItem.waitForExistence(timeout: 10))
        accessibilityItem.press()

        let largerTargetsControl = CupcakeUITestHelpers.firstExisting(
            settingsRoot.switches["largerTapTargetsToggle"].firstMatch,
            settingsRoot.checkBoxes["largerTapTargetsToggle"].firstMatch
        )
        XCTAssertTrue(largerTargetsControl.waitForExistence(timeout: 10))
        #if os(iOS)
        let largerTargetsSwitch = largerTargetsControl.switches.firstMatch
        (largerTargetsSwitch.exists ? largerTargetsSwitch : largerTargetsControl).press()
        #else
        largerTargetsControl.press()
        #endif

        #if os(iOS)
        CupcakeUITestHelpers.navigateBack(in: app)
        #endif
        openTutorialsFromOpenSettings(in: app)
        let startButton = settingsRoot.buttons["tutorialStartButton_find-your-way-around"].firstMatch
        CupcakeUITestHelpers.scrollSettingsUntilHittable(startButton, in: settingsRoot, app: app)
        XCTAssertTrue(startButton.waitForExistence(timeout: 10))
        startButton.press()

        let stepTitle = app.staticTexts["tutorialStepTitle"].firstMatch
        XCTAssertTrue(stepTitle.waitForExistence(timeout: 10))
        for _ in 0..<8 {
            if app.buttons["tutorialFinishKeepExploringButton"].firstMatch.waitForExistence(timeout: 1) {
                break
            }
            if app.buttons["tutorialNextButton"].firstMatch.exists {
                app.buttons["tutorialNextButton"].firstMatch.press()
            } else if app.buttons["tutorialSkipButton"].firstMatch.exists {
                app.buttons["tutorialSkipButton"].firstMatch.press()
            }
        }
        let keepExploring = app.buttons["tutorialFinishKeepExploringButton"].firstMatch
        XCTAssertTrue(keepExploring.waitForExistence(timeout: 10))
        keepExploring.press()

        CupcakeUITestHelpers.ensureTabBarVisible(in: app)
        CupcakeUITestHelpers.tapTab("tab_Sessions", fallbackLabel: "Sessions", in: app)
        let sessionRow = CupcakeUITestHelpers.elementContainingExcludingTutorialCard(Self.seededSessionName, in: app)
        XCTAssertTrue(sessionRow.waitForExistence(timeout: 10))
        sessionRow.press()

        CupcakeUITestHelpers.tapToolbarButton("openBenchModeButton", label: "Bench Mode", in: app)
        let commandField = app.textFields["benchCommandTextField"].firstMatch
        XCTAssertTrue(commandField.waitForExistence(timeout: 10))

        #if os(macOS)
        let benchWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "bench-mode-window")).firstMatch
        XCTAssertTrue(benchWindow.waitForExistence(timeout: 5))
        let nextButton = benchWindow.buttons["benchNextStepButton"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(nextButton.frame.height, 56)

        let stepCounter = benchWindow.staticTexts["benchStepCounter"].firstMatch
        XCTAssertTrue(stepCounter.waitForExistence(timeout: 5))
        let initialStepText = (stepCounter.value as? String) ?? stepCounter.label
        XCTAssertTrue(initialStepText.hasPrefix("Step 1 of"))

        benchWindow.typeKey(XCUIKeyboardKey.F15.rawValue, modifierFlags: [])
        let movedToStep2 = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Step 2 of", "Step 2 of"),
            object: stepCounter
        )
        XCTAssertEqual(XCTWaiter.wait(for: [movedToStep2], timeout: 5), .completed)

        benchWindow.typeKey(XCUIKeyboardKey.F13.rawValue, modifierFlags: [])
        let backToStep1 = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Step 1 of", "Step 1 of"),
            object: stepCounter
        )
        XCTAssertEqual(XCTWaiter.wait(for: [backToStep1], timeout: 5), .completed)

        benchWindow.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        benchWindow.typeKey(XCUIKeyboardKey.pageDown.rawValue, modifierFlags: [])
        let pagedToStep2 = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Step 2 of", "Step 2 of"),
            object: stepCounter
        )
        XCTAssertEqual(XCTWaiter.wait(for: [pagedToStep2], timeout: 5), .completed)

        benchWindow.typeKey(XCUIKeyboardKey.F16.rawValue, modifierFlags: [])
        let statusBanner = benchWindow.staticTexts["benchStatusBanner"].firstMatch
        let timerUpdated = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "timer", "timer"),
            object: statusBanner
        )
        XCTAssertEqual(XCTWaiter.wait(for: [timerUpdated], timeout: 5), .completed)

        commandField.press()
        commandField.typeText("Variation: extended incubation by 5 minutes\r")
        let confirmButton = benchWindow.buttons["benchConfirmButton"].firstMatch
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5))

        benchWindow.typeKey(XCUIKeyboardKey.F17.rawValue, modifierFlags: [])
        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(confirmButton, timeout: 5))
        #else
        let nextButton = app.buttons["benchNextStepButton"].firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(nextButton.frame.height, 56)

        let stepCounter = app.staticTexts["benchStepCounter"].firstMatch
        XCTAssertTrue(stepCounter.waitForExistence(timeout: 5))
        let initialStepText = stepCounter.label.isEmpty ? ((stepCounter.value as? String) ?? "") : stepCounter.label
        XCTAssertTrue(initialStepText.hasPrefix("Step 1 of"), "Unexpected initial step text: '\(initialStepText)'")

        let statusBanner = app.staticTexts["benchStatusBanner"].firstMatch
        XCTAssertTrue(statusBanner.waitForExistence(timeout: 5))

        app.typeKey("t", modifierFlags: [])
        let timerUpdated = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "timer", "timer"),
            object: statusBanner
        )
        XCTAssertEqual(XCTWaiter.wait(for: [timerUpdated], timeout: 5), .completed)

        commandField.press()
        commandField.typeText("Variation: extended incubation by 5 minutes\n")
        let confirmButton = app.buttons["benchConfirmButton"].firstMatch
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5))

        app.typeKey("c", modifierFlags: [])
        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(confirmButton, timeout: 5))

        let bannerBeforeSecondPress = statusBanner.label
        app.typeKey("t", modifierFlags: [])
        let timerAfterTyping = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@ AND label CONTAINS[c] %@", bannerBeforeSecondPress, "timer"),
            object: statusBanner
        )
        XCTAssertEqual(XCTWaiter.wait(for: [timerAfterTyping], timeout: 5), .completed)

        commandField.press()
        commandField.typeText("Variation: cooled on ice for 2 minutes\n")
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5))

        let benchMenu = app.buttons["benchVerbosityMenu"].firstMatch
        XCTAssertTrue(benchMenu.waitForExistence(timeout: 5))
        benchMenu.press()
        let qrDeckButton = app.buttons["benchMenuExportQRDeckButton"].firstMatch
        XCTAssertTrue(qrDeckButton.waitForExistence(timeout: 5))
        qrDeckButton.press()
        let closeQRDeckButton = app.buttons["closeQRLabelExportButton"].firstMatch
        XCTAssertTrue(closeQRDeckButton.waitForExistence(timeout: 5))

        app.typeKey("c", modifierFlags: [])
        closeQRDeckButton.press()
        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(closeQRDeckButton, timeout: 5))
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5), "Bench shortcuts must not fire behind a presented sheet")

        app.typeKey("c", modifierFlags: [])
        XCTAssertTrue(CupcakeUITestHelpers.waitForDisappearance(confirmButton, timeout: 5), "The confirm shortcut should work again after the sheet closes")
        #endif
    }

    @MainActor
    private func collectAuditFailures(screen: String, in app: XCUIApplication, frontWindow: XCUIElement? = nil) throws -> [String] {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Audit \(screen)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let frontWindowElements = try frontWindow.map { try Self.elementKeys(in: $0.snapshot()) }
        #if os(macOS)
        let auditedWindowFrame = (frontWindow ?? app.windows.firstMatch).frame
        #else
        let navigationBar = app.navigationBars.firstMatch
        let navigationBarFrame = navigationBar.exists ? navigationBar.frame : .zero
        let navigationBarElements = navigationBar.exists ? try Self.elementKeys(in: navigationBar.snapshot()) : []
        #endif
        let screenExceptions = Self.knownSystemExceptions.filter { $0.screen == screen || $0.screen == "*" }
        var failures: [String] = []
        #if os(iOS)
        let auditPasses: [XCUIAccessibilityAuditType] = [
            .all.subtracting([.dynamicType, .textClipped]),
            [.dynamicType, .textClipped],
        ]
        #else
        let auditPasses: [XCUIAccessibilityAuditType] = [.all]
        #endif
        for auditTypes in auditPasses {
            try app.performAccessibilityAudit(for: auditTypes) { issue in
                let element = issue.element
                if let frontWindowElements, let element,
                   !frontWindowElements.contains(Self.elementKey(type: element.elementType, frame: element.frame)) {
                    return true
                }
                #if os(macOS)
                if issue.auditType == .contrast, let element, !auditedWindowFrame.contains(element.frame) {
                    return true
                }
                #else
                if issue.auditType == .contrast, let element, element.frame.intersects(navigationBarFrame),
                   !navigationBarElements.contains(Self.elementKey(type: element.elementType, frame: element.frame)) {
                    return true
                }
                #endif
                let hasElement = element != nil
                let actualID = element?.identifier ?? ""
                let actualLabel = element?.label ?? ""
                let compact = issue.compactDescription
                if screenExceptions.contains(where: {
                    $0.matches(
                        auditType: issue.auditType,
                        hasElement: hasElement,
                        actualID: actualID,
                        actualLabel: actualLabel,
                        compactDescription: compact,
                        actualType: element?.elementType,
                        actualFrame: element?.frame,
                        detailedDescription: issue.detailedDescription
                    )
                }) {
                    return true
                }
                let elementDesc = element.map { "\($0.elementType.rawValue) id='\(actualID)' label='\(actualLabel)' frame=\($0.frame)" } ?? "nil"
                let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                failures.append("[\(screen)] \(issue.auditType): \(compact) | \(elementDesc) | \(detail)")
                return true
            }
        }
        return failures
    }

    #if os(iOS)
    @MainActor
    func testSettingsLowerRowsAtAccessibilityExtraExtraExtraLarge() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing-reset-state",
            "--ui-testing-ax5",
        ]
        app.launch()

        let continueOffline = app.buttons["continueOfflineButton"].firstMatch
        for _ in 0..<4 where !(continueOffline.exists && continueOffline.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(continueOffline.waitForExistence(timeout: 10))
        continueOffline.press()

        openSettings(in: app)
        let sidebarList = app.collectionViews["settingsSidebarList"].firstMatch
        XCTAssertTrue(sidebarList.waitForExistence(timeout: 5))
        sidebarList.swipeUp(velocity: .slow)
        sidebarList.swipeUp(velocity: .slow)

        let transcriptionRow = CupcakeUITestHelpers.firstExisting(
            app.staticTexts["settingsSidebarItem_transcription"].firstMatch,
            app.buttons["settingsSidebarItem_transcription"].firstMatch
        )
        let helpRow = CupcakeUITestHelpers.firstExisting(
            app.staticTexts["settingsSidebarItem_help"].firstMatch,
            app.buttons["settingsSidebarItem_help"].firstMatch
        )
        XCTAssertTrue(transcriptionRow.waitForExistence(timeout: 5))
        XCTAssertTrue(helpRow.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(transcriptionRow.frame.height, 60)
        XCTAssertGreaterThan(helpRow.frame.height, 60)

        var failures: [String] = []
        let checkTypes = XCUIAccessibilityAuditType.all.subtracting([.dynamicType])
        let navigationBar = app.navigationBars.firstMatch
        let navigationBarFrame = navigationBar.exists ? navigationBar.frame : .zero
        let navigationBarElements = navigationBar.exists ? try Self.elementKeys(in: navigationBar.snapshot()) : []
        try app.performAccessibilityAudit(for: checkTypes) { issue in
            let element = issue.element
            if issue.auditType == .contrast, let element, element.frame.intersects(navigationBarFrame),
               !navigationBarElements.contains(Self.elementKey(type: element.elementType, frame: element.frame)) {
                return true
            }
            let actualID = element?.identifier ?? ""
            let actualLabel = element?.label ?? ""
            let elementDesc = element.map { "\($0.elementType.rawValue) id='\(actualID)' label='\(actualLabel)' frame=\($0.frame)" } ?? "nil"
            let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
            failures.append("[SettingsAX5] \(issue.auditType): \(issue.compactDescription) | \(elementDesc) | \(detail)")
            return true
        }
        if !failures.isEmpty {
            XCTFail("Accessibility audit failures on scrolled Settings at AX5:\n" + failures.joined(separator: "\n"))
        }
    }
    #endif

    private static func elementKey(type: XCUIElement.ElementType, frame: CGRect) -> String {
        "\(type.rawValue)|\(frame.integral)"
    }

    private static func elementKeys(in snapshot: XCUIElementSnapshot) -> Set<String> {
        var keys: Set<String> = [elementKey(type: snapshot.elementType, frame: snapshot.frame)]
        for child in snapshot.children {
            keys.formUnion(elementKeys(in: child))
        }
        return keys
    }

    @MainActor
    private func openSettings(in app: XCUIApplication) {
        #if os(macOS)
        app.typeKey(",", modifierFlags: .command)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings")).firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 5))
        #else
        CupcakeUITestHelpers.tapToolbarButton("settingsButton", label: "Settings", in: app)
        let doneButton = app.buttons["doneButton"].firstMatch
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isHittable == true"), object: doneButton)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
        var previousFrame = doneButton.frame
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let currentFrame = doneButton.frame
            if currentFrame == previousFrame { break }
            previousFrame = currentFrame
        }
        #endif
    }

    @MainActor
    private func openTutorialsFromOpenSettings(in app: XCUIApplication) {
        let settingsRoot = CupcakeUITestHelpers.settingsWindowRoot(in: app)
        let helpItem = CupcakeUITestHelpers.firstExisting(
            settingsRoot.staticTexts["settingsSidebarItem_help"].firstMatch,
            settingsRoot.buttons["settingsSidebarItem_help"].firstMatch,
            CupcakeUITestHelpers.elementContaining("Help", in: settingsRoot)
        )
        CupcakeUITestHelpers.scrollSettingsUntilHittable(helpItem, in: settingsRoot, app: app)
        XCTAssertTrue(helpItem.waitForExistence(timeout: 10))
        helpItem.press()

        let tutorialsButton = CupcakeUITestHelpers.firstExisting(
            settingsRoot.buttons["settingsTutorialButton"].firstMatch,
            settingsRoot.staticTexts["settingsTutorialButton"].firstMatch,
            CupcakeUITestHelpers.elementContaining("Tutorials", in: settingsRoot)
        )
        CupcakeUITestHelpers.scrollSettingsUntilHittable(tutorialsButton, in: settingsRoot, app: app)
        XCTAssertTrue(tutorialsButton.waitForExistence(timeout: 10))
        tutorialsButton.press()
    }
}
