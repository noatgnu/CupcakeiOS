import CupcakeTranscription
import Foundation
import SwiftUI
import Testing
@testable import Cupcake
#if os(iOS)
import UIKit
#endif

@MainActor
struct BenchInputSettingsTests {
    @Test
    func mediaButtonsDefaultToExistingTriggersAndSupportRemappingAndDisabling() {
        var config = BenchInputConfiguration.default
        #expect(config.trigger(for: .togglePlayPause) == .pushToTalkToggle)
        #expect(config.trigger(for: .play) == .pushToTalkStart)
        #expect(config.trigger(for: .pause) == .pushToTalkStop)
        #expect(config.trigger(for: .nextTrack) == .nextStep)
        #expect(config.trigger(for: .previousTrack) == .previousStep)

        config.mediaButtonActions[.togglePlayPause] = .logBLEReading
        config.mediaButtonActions[.nextTrack] = .captureOCR
        config.mediaButtonActions[.pause] = .disabled

        #expect(config.trigger(for: .togglePlayPause) == .logBLEReading)
        #expect(config.trigger(for: .nextTrack) == .captureOCR)
        #expect(config.trigger(for: .pause) == nil)
    }

    @Test
    func bluetoothTriggerDispatchesConfiguredMediaButtonActions() {
        var config = BenchInputConfiguration.default
        config.mediaButtonActions[.togglePlayPause] = .logBLEReading
        config.mediaButtonActions[.previousTrack] = .disabled

        var received: [BenchCommandTrigger] = []
        let trigger = BenchBluetoothTrigger(resolveAction: { button in
            config.trigger(for: button)
        })
        trigger.activate { action in
            received.append(action)
        }

        trigger.handleMediaButton(.togglePlayPause)
        trigger.handleMediaButton(.previousTrack)
        trigger.handleMediaButton(.nextTrack)
        trigger.deactivate()
        trigger.handleMediaButton(.play)

        #expect(received == [.logBLEReading, .nextStep])
    }

    @Test
    func gameControllerButtonsDefaultRemapDisableAndDispatch() {
        var config = BenchInputConfiguration.default
        #expect(config.trigger(for: .buttonA) == .pushToTalkToggle)
        #expect(config.trigger(for: .leftShoulder) == .previousStep)
        #expect(config.trigger(for: .rightShoulder) == .nextStep)

        config.gameControllerButtonActions[.buttonA] = .captureOCR
        config.gameControllerButtonActions[.buttonB] = .disabled

        var received: [BenchCommandTrigger] = []
        let trigger = BenchGameControllerTrigger(resolveAction: { button in
            config.trigger(for: button)
        })
        trigger.activate { action in
            received.append(action)
        }

        trigger.handleControllerButton(.buttonA)
        trigger.handleControllerButton(.buttonB)
        trigger.handleControllerButton(.rightShoulder)
        trigger.deactivate()
        trigger.handleControllerButton(.leftShoulder)

        #expect(received == [.captureOCR, .nextStep])
    }

    @Test
    func pageUpPageDownAndArrowsAreRemappableAndIgnoredWhenTextFieldFocused() {
        var config = BenchInputConfiguration.default

        #expect(config.resolveKeyPress(keyEquivalent: .pageUp, characters: "", modifiers: [], isTextFieldFocused: false) == .previousStep)
        #expect(config.resolveKeyPress(keyEquivalent: .pageDown, characters: "", modifiers: [], isTextFieldFocused: false) == .nextStep)
        #expect(config.resolveKeyPress(keyEquivalent: .leftArrow, characters: "", modifiers: [], isTextFieldFocused: false) == nil)
        #expect(config.resolveKeyPress(keyEquivalent: .rightArrow, characters: "", modifiers: [], isTextFieldFocused: false) == nil)

        #expect(config.resolveKeyPress(keyEquivalent: .pageUp, characters: "", modifiers: [], isTextFieldFocused: true) == nil)
        #expect(config.resolveKeyPress(keyEquivalent: .pageDown, characters: "", modifiers: [], isTextFieldFocused: true) == nil)

        config.remappableKeyActions[.pageUp] = .logBLEReading
        config.remappableKeyActions[.pageDown] = .captureOCR
        config.remappableKeyActions[.leftArrow] = .previousStep
        config.remappableKeyActions[.rightArrow] = .nextStep

        #expect(config.resolveKeyPress(keyEquivalent: .pageUp, characters: "", modifiers: [], isTextFieldFocused: false) == .logBLEReading)
        #expect(config.resolveKeyPress(keyEquivalent: .pageDown, characters: "", modifiers: [], isTextFieldFocused: false) == .captureOCR)
        #expect(config.resolveKeyPress(keyEquivalent: .leftArrow, characters: "", modifiers: [], isTextFieldFocused: false) == .previousStep)
        #expect(config.resolveKeyPress(keyEquivalent: .rightArrow, characters: "", modifiers: [], isTextFieldFocused: false) == .nextStep)
        #expect(config.resolveKeyPress(keyEquivalent: .leftArrow, characters: "", modifiers: [], isTextFieldFocused: true) == nil)
        #expect(config.resolveKeyPress(keyEquivalent: .rightArrow, characters: "", modifiers: [], isTextFieldFocused: true) == nil)
    }

    @Test
    func functionKeysF13ThroughF24ResolveRemapDisableAndIgnoreTextFieldFocus() {
        let functionKeys = BenchRemappableKey.allCases.filter(\.isFunctionKey)
        #expect(functionKeys.count == 12)
        #expect(BenchRemappableKey.from(character: BenchRemappableKey.f13.character) == .f13)
        #expect(BenchRemappableKey.from(character: BenchRemappableKey.f24.character) == .f24)

        var config = BenchInputConfiguration.default
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f13.character,
                characters: String(BenchRemappableKey.f13.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .previousStep
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f19.character,
                characters: String(BenchRemappableKey.f19.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .logBLEReading
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f20.character,
                characters: String(BenchRemappableKey.f20.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .captureOCR
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f21.character,
                characters: String(BenchRemappableKey.f21.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .toggleStepComplete
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f22.character,
                characters: String(BenchRemappableKey.f22.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .markReagentDone
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f23.character,
                characters: String(BenchRemappableKey.f23.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .toggleFocusMode
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f24.character,
                characters: String(BenchRemappableKey.f24.character),
                modifiers: [],
                isTextFieldFocused: false
            ) == nil
        )

        config.remappableKeyActions[.f24] = .toggleTimer
        config.remappableKeyActions[.f13] = .disabled

        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f24.character,
                characters: String(BenchRemappableKey.f24.character),
                modifiers: [],
                isTextFieldFocused: true
            ) == .toggleTimer
        )
        #expect(
            config.resolveKeyPress(
                keyCharacter: BenchRemappableKey.f13.character,
                characters: String(BenchRemappableKey.f13.character),
                modifiers: [],
                isTextFieldFocused: false
            ) == nil
        )
    }

    @Test
    func singleKeyShortcutsPreventConflictsExcludeCommandAndSupportDisableOrRemap() {
        #expect(BenchShortcutModifier.allCases == [.noModifier, .control, .option])

        var config = BenchInputConfiguration.default

        #expect(config.resolveKeyPress(keyCharacter: "t", characters: "t", modifiers: [], isTextFieldFocused: false) == .toggleTimer)
        #expect(config.resolveKeyPress(keyCharacter: "T", characters: "T", modifiers: [.shift], isTextFieldFocused: false) == .toggleTimer)
        #expect(config.resolveKeyPress(keyCharacter: "c", characters: "c", modifiers: [], isTextFieldFocused: false) == .confirm)
        #expect(config.resolveKeyPress(keyCharacter: "t", characters: "t", modifiers: [], isTextFieldFocused: true) == nil)
        #expect(config.resolveKeyPress(keyCharacter: "c", characters: "c", modifiers: [.command], isTextFieldFocused: false) == nil)

        #expect(config.setTimerShortcut(BenchShortcutBinding(key: "c", modifier: .noModifier)) == false)
        #expect(config.timerShortcut == BenchShortcutBinding(key: "t", modifier: .noModifier))
        #expect(config.setConfirmShortcut(BenchShortcutBinding(key: "t", modifier: .noModifier)) == false)
        #expect(config.confirmShortcut == BenchShortcutBinding(key: "c", modifier: .noModifier))

        config.singleKeyShortcutsEnabled = false
        #expect(config.resolveKeyPress(keyCharacter: "t", characters: "t", modifiers: [], isTextFieldFocused: false) == nil)
        #expect(config.resolveKeyPress(keyCharacter: "c", characters: "c", modifiers: [], isTextFieldFocused: false) == nil)
        #expect(config.timerShortcutDisplay == nil)
        #expect(config.confirmShortcutDisplay == nil)

        #expect(config.setTimerShortcut(BenchShortcutBinding(key: "p", modifier: .option)) == true)
        #expect(config.setConfirmShortcut(BenchShortcutBinding(key: "y", modifier: .control)) == true)
        #expect(config.resolveKeyPress(keyCharacter: "p", characters: "p", modifiers: [.option], isTextFieldFocused: false) == .toggleTimer)
        #expect(config.resolveKeyPress(keyCharacter: "p", characters: "p", modifiers: [], isTextFieldFocused: false) == nil)
        #expect(config.resolveKeyPress(keyCharacter: "y", characters: "y", modifiers: [.control], isTextFieldFocused: false) == .confirm)
        #expect(config.timerShortcutDisplay == "⌥P")
        #expect(config.confirmShortcutDisplay == "⌃Y")

        config.singleKeyShortcutsEnabled = true
        #expect(config.setTimerShortcut(BenchShortcutBinding(key: "", modifier: .noModifier)) == true)
        #expect(config.timerShortcutDisplay == nil)
    }

    #if os(iOS)
    @Test
    func hidMapperCoversPageKeysArrowsAndF13ThroughF24() {
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardPageUp) == .pageUp)
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardPageDown) == .pageDown)
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardLeftArrow) == .leftArrow)
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardRightArrow) == .rightArrow)
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardF13) == .f13)
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardF24) == .f24)
        #expect(BenchHIDKeyMapper.remappableKey(for: .keyboardA) == nil)
    }

    @Test
    func hardwareKeyCatcherViewReclaimsFirstResponderAfterTextFieldEndsEditing() async {
        let windowScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
        let rootView = windowScene?.windows.first?.rootViewController?.view
        #expect(rootView != nil)
        guard let rootView else { return }

        let catcher = BenchHardwareKeyCatcherView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        let textField = UITextField(frame: CGRect(x: 0, y: 0, width: 100, height: 32))
        rootView.addSubview(catcher)
        rootView.addSubview(textField)
        defer {
            catcher.removeFromSuperview()
            textField.removeFromSuperview()
        }

        #expect(await Self.waitUntil { catcher.isFirstResponder })

        catcher.shouldHoldFirstResponder = false
        _ = textField.becomeFirstResponder()
        #expect(textField.isFirstResponder == true)
        #expect(catcher.isFirstResponder == false)

        catcher.shouldHoldFirstResponder = true
        _ = textField.resignFirstResponder()
        NotificationCenter.default.post(name: UITextField.textDidEndEditingNotification, object: textField)
        #expect(await Self.waitUntil { catcher.isFirstResponder })

        var receivedKeys: [BenchRemappableKey] = []
        var escaped = false
        catcher.onRemappableKey = { key, _ in
            receivedKeys.append(key)
            return true
        }
        catcher.onEscape = {
            escaped = true
            return true
        }
        #expect(catcher.handleHIDKey(usage: .keyboardF15, charactersIgnoringModifiers: "", modifierFlags: []) == true)
        #expect(catcher.handleHIDKey(usage: .keyboardF13, charactersIgnoringModifiers: "", modifierFlags: []) == true)
        #expect(catcher.handleHIDKey(usage: .keyboardPageDown, charactersIgnoringModifiers: "", modifierFlags: []) == true)
        #expect(catcher.handleHIDKey(usage: .keyboardEscape, charactersIgnoringModifiers: "", modifierFlags: []) == true)
        #expect(receivedKeys == [.f15, .f13, .pageDown])
        #expect(escaped == true)
    }

    private static func waitUntil(deadline: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let end = clock.now.advanced(by: deadline)
        while !condition() {
            guard clock.now < end else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
    #endif

    @Test
    func configurationRoundTripsThroughUserDefaultsAndResets() {
        let suiteName = "BenchInputSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var custom = BenchInputConfiguration.default
        custom.singleKeyShortcutsEnabled = false
        #expect(custom.setTimerShortcut(BenchShortcutBinding(key: "k", modifier: .option)) == true)
        custom.mediaButtonActions[.nextTrack] = .logBLEReading
        custom.remappableKeyActions[.pageDown] = .captureOCR
        custom.remappableKeyActions[.f20] = .confirm
        custom.gameControllerButtonActions[.buttonY] = .takePhoto
        custom.save(to: defaults)

        let loaded = BenchInputConfiguration.load(from: defaults)
        #expect(loaded == custom)

        BenchInputConfiguration.reset(in: defaults)
        #expect(BenchInputConfiguration.load(from: defaults) == .default)
    }

    @Test
    func tapTargetMetricsMeetMinimumsAndGrowWhenEnlarged() {
        #expect(AccessibleTapTargetMetrics.minimumDimension(largerTargets: false) >= 44)
        #expect(AccessibleTapTargetMetrics.minimumDimension(largerTargets: true) > AccessibleTapTargetMetrics.minimumDimension(largerTargets: false))
        #expect(AccessibleTapTargetMetrics.benchPrimaryControlHeight(largerTargets: true) > AccessibleTapTargetMetrics.benchPrimaryControlHeight(largerTargets: false))
        #expect(AccessibleTapTargetMetrics.benchStepButtonSize(largerTargets: true) > AccessibleTapTargetMetrics.benchStepButtonSize(largerTargets: false))
        #expect(AccessibleTapTargetMetrics.denseRowActionHeight(largerTargets: true) > AccessibleTapTargetMetrics.denseRowActionHeight(largerTargets: false))
    }

    @Test
    func checklistStorePersistsStepAndReagentProgressAcrossReload() {
        let suiteName = "BenchChecklistStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let sessionID = UUID()
        let stepA = UUID()
        let stepB = UUID()
        let reagentA = UUID()

        let store = BenchChecklistStore(defaults: defaults)
        #expect(store.hasAnyCheckedItems(sessionClientID: sessionID) == false)

        #expect(store.toggleStep(sessionClientID: sessionID, stepClientID: stepA) == true)
        #expect(store.toggleReagent(sessionClientID: sessionID, stepReagentClientID: reagentA) == true)
        #expect(store.isStepCompleted(sessionClientID: sessionID, stepClientID: stepA) == true)
        #expect(store.isReagentCompleted(sessionClientID: sessionID, stepReagentClientID: reagentA) == true)
        #expect(store.completedStepCount(sessionClientID: sessionID, stepClientIDs: [stepA, stepB]) == 1)
        #expect(store.completedReagentCount(sessionClientID: sessionID, reagentClientIDs: [reagentA]) == 1)
        #expect(store.hasAnyCheckedItems(sessionClientID: sessionID) == true)

        let reloaded = BenchChecklistStore(defaults: defaults)
        #expect(reloaded.isStepCompleted(sessionClientID: sessionID, stepClientID: stepA) == true)
        #expect(reloaded.isStepCompleted(sessionClientID: sessionID, stepClientID: stepB) == false)
        #expect(reloaded.isReagentCompleted(sessionClientID: sessionID, stepReagentClientID: reagentA) == true)

        #expect(reloaded.toggleStep(sessionClientID: sessionID, stepClientID: stepA) == false)
        #expect(reloaded.hasAnyCheckedItems(sessionClientID: sessionID) == true)
        reloaded.clearSession(sessionClientID: sessionID)
        #expect(reloaded.hasAnyCheckedItems(sessionClientID: sessionID) == false)

        store.reload()
        #expect(store.hasAnyCheckedItems(sessionClientID: sessionID) == false)

        store.setStepCompleted(true, sessionClientID: sessionID, stepClientID: stepA, contextKey: "server-a")
        store.setStepCompleted(true, sessionClientID: sessionID, stepClientID: stepB, contextKey: "server-b")
        #expect(store.isStepCompleted(sessionClientID: sessionID, stepClientID: stepA, contextKey: "server-a") == true)
        #expect(store.isStepCompleted(sessionClientID: sessionID, stepClientID: stepB, contextKey: "server-a") == false)
        #expect(store.isStepCompleted(sessionClientID: sessionID, stepClientID: stepB, contextKey: "server-b") == true)

        store.clearContext("server-a")
        #expect(store.hasAnyCheckedItems(sessionClientID: sessionID, contextKey: "server-a") == false)
        #expect(store.isStepCompleted(sessionClientID: sessionID, stepClientID: stepB, contextKey: "server-b") == true)
    }
}
