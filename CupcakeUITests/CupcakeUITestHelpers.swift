import XCTest

enum CupcakeUITestHelpers {
    static func firstExisting(_ candidates: XCUIElement..., timeout: TimeInterval = 5) -> XCUIElement {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for candidate in candidates where candidate.waitForExistence(timeout: 0.4) {
                return candidate
            }
        } while Date() < deadline
        return candidates[0]
    }

    static func elementContaining(_ substring: String, in root: XCUIElement) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", substring, substring)
        return firstExisting(root.staticTexts.matching(predicate).firstMatch, root.buttons.matching(predicate).firstMatch, timeout: 1.5)
    }

    static func elementContainingExcludingTutorialCard(_ substring: String, in root: XCUIElement) -> XCUIElement {
        let predicate = NSPredicate(
            format: "(label CONTAINS %@ OR value CONTAINS %@) AND identifier != %@ AND identifier != %@",
            substring,
            substring,
            "tutorialStepBody",
            "tutorialStepTitle"
        )
        return firstExisting(root.staticTexts.matching(predicate).firstMatch, root.buttons.matching(predicate).firstMatch, timeout: 1.5)
    }

    @MainActor
    static func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return !element.exists
    }

    #if os(iOS)
    @MainActor
    static func openSessionViewOptions(in app: XCUIApplication) {
        let button = app.buttons["sessionViewOptionsButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The session toolbar should offer View Options")
        button.press()
        let bar = app.navigationBars["View Options"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "View Options should open its panel")
        waitForStableFrame(bar)
    }
    #endif

    @MainActor
    static func waitForStableFrame(_ element: XCUIElement, timeout: TimeInterval = 5) {
        var lastFrame = CGRect.null
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let frame = element.frame
            if frame == lastFrame { return }
            lastFrame = frame
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
    }

    #if os(iOS)
    @MainActor
    static func closeSessionViewOptions(in app: XCUIApplication) {
        let bar = app.navigationBars["View Options"]
        if UIDevice.current.userInterfaceIdiom == .pad {
            let dismissRegion = app.otherElements["PopoverDismissRegion"]
            if dismissRegion.exists {
                dismissRegion.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            }
            XCTAssertTrue(waitForDisappearance(bar, timeout: 3), "The View Options popover should close")
            return
        }
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
        for _ in 0..<3 where bar.exists {
            let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.0))
            start.press(forDuration: 0.1, thenDragTo: bottom)
            if waitForDisappearance(bar, timeout: 2) { return }
        }
        XCTAssertTrue(waitForDisappearance(bar, timeout: 3), "The View Options panel should close")
    }

    @MainActor
    static func setSessionViewOption(_ identifier: String, isOn: Bool, in app: XCUIApplication) {
        let toggle = app.switches[identifier]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "View Options should show \(identifier)")
        guard (toggle.value as? String == "1") != isOn else { return }
        let control = toggle.switches.firstMatch
        (control.exists ? control : toggle).press()
        let expected = isOn ? "1" : "0"
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline, toggle.value as? String != expected {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertEqual(toggle.value as? String, expected, "\(identifier) should switch \(isOn ? "on" : "off")")
    }
    #endif

    @MainActor
    static func settingsWindowRoot(in app: XCUIApplication) -> XCUIElement {
        #if os(macOS)
        let settingsWindow = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings")).firstMatch
        return settingsWindow.exists ? settingsWindow : app
        #else
        return app
        #endif
    }

    @MainActor
    static func scrollSettingsUntilHittable(_ element: XCUIElement, in root: XCUIElement, app: XCUIApplication) {
        for _ in 0..<14 {
            if element.exists && element.isHittable {
                #if os(macOS)
                let rootFrame = root.frame
                let frame = element.frame
                if rootFrame.isEmpty || (frame.minY >= rootFrame.minY + 40 && frame.maxY <= rootFrame.maxY - 32) {
                    return
                }
                #else
                let searchField = app.searchFields.firstMatch
                guard searchField.exists else { return }
                let searchFrame = searchField.frame
                let windowFrame = app.windows.firstMatch.frame
                let searchIsAtBottom = searchFrame.midY > windowFrame.midY
                if searchIsAtBottom ? element.frame.maxY <= searchFrame.minY : !element.frame.intersects(searchFrame) {
                    return
                }
                #endif
            }
            #if os(macOS)
            root.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).scroll(byDeltaX: 0, deltaY: -220)
            #else
            app.swipeUp(velocity: .slow)
            #endif
        }
    }

    @MainActor
    static func ensureTabBarVisible(in app: XCUIApplication) {
        #if os(iOS)
        for _ in 0..<4 {
            if app.buttons["tab_Protocols"].exists && app.buttons["tab_Protocols"].isHittable {
                return
            }
            navigateBack(in: app)
        }
        #endif
    }

    @MainActor
    static func tapTab(_ identifier: String, fallbackLabel: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        let byID = app.buttons[identifier].firstMatch
        if byID.waitForExistence(timeout: timeout) {
            byID.press()
            return
        }
        let fallback = firstExisting(app.buttons[fallbackLabel].firstMatch, app.tabBars.buttons[fallbackLabel].firstMatch)
        XCTAssertTrue(fallback.waitForExistence(timeout: timeout))
        fallback.press()
    }

    @MainActor
    static func navigateBack(in app: XCUIApplication) {
        for bar in app.navigationBars.allElementsBoundByIndex.reversed() {
            let systemBack = bar.buttons["BackButton"].firstMatch
            if systemBack.exists && systemBack.isHittable {
                systemBack.press()
                return
            }
            let buttons = bar.buttons.allElementsBoundByIndex
            if let backButton = buttons.first(where: {
                !$0.label.isEmpty
                    && !$0.label.localizedCaseInsensitiveContains("sidebar")
                    && !$0.label.localizedCaseInsensitiveContains("more")
            }) {
                backButton.press()
                return
            }
        }
        let macBack = firstExisting(app.buttons["chevron.backward"].firstMatch, app.buttons["Back"].firstMatch, timeout: 0.5)
        if macBack.exists {
            macBack.press()
        }
    }

    @MainActor
    static func tapToolbarButton(_ identifier: String, label: String, in app: XCUIApplication, timeout: TimeInterval = 5) {
        let direct = app.buttons[identifier].firstMatch
        if direct.waitForExistence(timeout: timeout) && direct.isHittable {
            direct.press()
            return
        }
        let overflow = firstExisting(app.popUpButtons["more toolbar items"].firstMatch, app.buttons["More"].firstMatch, timeout: 2)
        if overflow.exists {
            overflow.press()
            let item = firstExisting(
                app.menuItems[label].firstMatch,
                app.buttons[label].firstMatch,
                app.staticTexts[label].firstMatch,
                timeout: 3
            )
            XCTAssertTrue(item.waitForExistence(timeout: 3))
            item.press()
            return
        }
        XCTAssertTrue(direct.waitForExistence(timeout: timeout))
        direct.press()
    }
}
