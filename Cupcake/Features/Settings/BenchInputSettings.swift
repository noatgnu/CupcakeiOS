import CupcakeTranscription
import Foundation
import SwiftUI

enum BenchInputKeys {
    static let configData = "accessibility.benchInputConfigData"
    static let largerTapTargets = "accessibility.largerTapTargets"
    static let focusModeEnabled = "bench.focusModeEnabled"
}

enum BenchConfigurableAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case disabled
    case pushToTalkToggle
    case pushToTalkStart
    case pushToTalkStop
    case nextStep
    case previousStep
    case toggleTimer
    case confirm
    case cancel
    case takePhoto
    case logBLEReading
    case captureOCR
    case toggleStepComplete
    case markReagentDone
    case toggleFocusMode

    var id: String { rawValue }

    var label: String {
        switch self {
        case .disabled: "Disabled"
        case .pushToTalkToggle: "Start / Stop Voice"
        case .pushToTalkStart: "Start Voice"
        case .pushToTalkStop: "Stop Voice"
        case .nextStep: "Next Step"
        case .previousStep: "Previous Step"
        case .toggleTimer: "Start / Pause Timer"
        case .confirm: "Confirm Action"
        case .cancel: "Cancel Action"
        case .takePhoto: "Take Photo"
        case .logBLEReading: "Log BLE Reading"
        case .captureOCR: "Capture OCR"
        case .toggleStepComplete: "Check Off Step"
        case .markReagentDone: "Mark Next Reagent Done"
        case .toggleFocusMode: "Toggle Focus Mode"
        }
    }

    var commandTrigger: BenchCommandTrigger? {
        switch self {
        case .disabled: nil
        case .pushToTalkToggle: .pushToTalkToggle
        case .pushToTalkStart: .pushToTalkStart
        case .pushToTalkStop: .pushToTalkStop
        case .nextStep: .nextStep
        case .previousStep: .previousStep
        case .toggleTimer: .toggleTimer
        case .confirm: .confirm
        case .cancel: .cancel
        case .takePhoto: .takePhoto
        case .logBLEReading: .logBLEReading
        case .captureOCR: .captureOCR
        case .toggleStepComplete: .toggleStepComplete
        case .markReagentDone: .markReagentDone
        case .toggleFocusMode: .toggleFocusMode
        }
    }
}

enum BenchMediaButton: String, CaseIterable, Identifiable, Codable, Sendable {
    case togglePlayPause
    case play
    case pause
    case nextTrack
    case previousTrack

    var id: String { rawValue }

    var label: String {
        switch self {
        case .togglePlayPause: "Play / Pause"
        case .play: "Play"
        case .pause: "Pause"
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        }
    }

    var defaultAction: BenchConfigurableAction {
        switch self {
        case .togglePlayPause: .pushToTalkToggle
        case .play: .pushToTalkStart
        case .pause: .pushToTalkStop
        case .nextTrack: .nextStep
        case .previousTrack: .previousStep
        }
    }
}

enum BenchRemappableKey: String, CaseIterable, Identifiable, Codable, Sendable {
    case pageUp
    case pageDown
    case leftArrow
    case rightArrow
    case f13
    case f14
    case f15
    case f16
    case f17
    case f18
    case f19
    case f20
    case f21
    case f22
    case f23
    case f24

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pageUp: "Page Up"
        case .pageDown: "Page Down"
        case .leftArrow: "Left Arrow"
        case .rightArrow: "Right Arrow"
        case .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20, .f21, .f22, .f23, .f24:
            rawValue.uppercased()
        }
    }

    var shortLabel: String {
        switch self {
        case .pageUp: "PgUp"
        case .pageDown: "PgDn"
        case .leftArrow: "←"
        case .rightArrow: "→"
        case .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20, .f21, .f22, .f23, .f24:
            rawValue.uppercased()
        }
    }

    var isFunctionKey: Bool {
        switch self {
        case .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20, .f21, .f22, .f23, .f24:
            true
        case .pageUp, .pageDown, .leftArrow, .rightArrow:
            false
        }
    }

    var worksWhileTextFieldFocused: Bool {
        isFunctionKey
    }

    var unicodeScalarValue: UInt32 {
        switch self {
        case .pageUp: 0xF72C
        case .pageDown: 0xF72D
        case .leftArrow: 0xF702
        case .rightArrow: 0xF703
        case .f13: 0xF710
        case .f14: 0xF711
        case .f15: 0xF712
        case .f16: 0xF713
        case .f17: 0xF714
        case .f18: 0xF715
        case .f19: 0xF716
        case .f20: 0xF717
        case .f21: 0xF718
        case .f22: 0xF719
        case .f23: 0xF71A
        case .f24: 0xF71B
        }
    }

    var character: Character {
        Character(UnicodeScalar(unicodeScalarValue)!)
    }

    var defaultAction: BenchConfigurableAction {
        switch self {
        case .pageUp: .previousStep
        case .pageDown: .nextStep
        case .leftArrow: .disabled
        case .rightArrow: .disabled
        case .f13: .previousStep
        case .f14: .pushToTalkToggle
        case .f15: .nextStep
        case .f16: .toggleTimer
        case .f17: .confirm
        case .f18: .cancel
        case .f19: .logBLEReading
        case .f20: .captureOCR
        case .f21: .toggleStepComplete
        case .f22: .markReagentDone
        case .f23: .toggleFocusMode
        case .f24: .disabled
        }
    }

    static func from(character: Character) -> BenchRemappableKey? {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else {
            return nil
        }
        return Self.allCases.first { $0.unicodeScalarValue == scalar.value }
    }

    static func from(keyEquivalent: KeyEquivalent, characters: String) -> BenchRemappableKey? {
        if keyEquivalent == .pageUp { return .pageUp }
        if keyEquivalent == .pageDown { return .pageDown }
        if keyEquivalent == .leftArrow { return .leftArrow }
        if keyEquivalent == .rightArrow { return .rightArrow }
        return from(character: keyEquivalent.character)
            ?? characters.first.flatMap(from(character:))
    }
}

enum BenchGameControllerButton: String, CaseIterable, Identifiable, Codable, Sendable {
    case buttonA
    case buttonB
    case buttonX
    case buttonY
    case leftShoulder
    case rightShoulder
    case dpadLeft
    case dpadRight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .buttonA: "Button A / Cross"
        case .buttonB: "Button B / Circle"
        case .buttonX: "Button X / Square"
        case .buttonY: "Button Y / Triangle"
        case .leftShoulder: "Left Shoulder (L1 / LB)"
        case .rightShoulder: "Right Shoulder (R1 / RB)"
        case .dpadLeft: "D-Pad Left"
        case .dpadRight: "D-Pad Right"
        }
    }

    var defaultAction: BenchConfigurableAction {
        switch self {
        case .buttonA: .pushToTalkToggle
        case .buttonB: .cancel
        case .buttonX: .toggleTimer
        case .buttonY: .confirm
        case .leftShoulder: .previousStep
        case .rightShoulder: .nextStep
        case .dpadLeft: .previousStep
        case .dpadRight: .nextStep
        }
    }
}

enum BenchShortcutModifier: String, CaseIterable, Identifiable, Codable, Sendable {
    case noModifier
    case control
    case option

    var id: String { rawValue }

    var label: String {
        switch self {
        case .noModifier: "No Modifier"
        case .control: "Control (⌃)"
        case .option: "Option (⌥)"
        }
    }

    var symbolPrefix: String {
        switch self {
        case .noModifier: ""
        case .control: "⌃"
        case .option: "⌥"
        }
    }

    var eventModifiers: EventModifiers {
        switch self {
        case .noModifier: []
        case .control: .control
        case .option: .option
        }
    }
}

struct BenchShortcutBinding: Codable, Equatable, Sendable {
    var key: String
    var modifier: BenchShortcutModifier

    static let availableKeys: [String] = [
        "",
        "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
        "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"
    ]

    var normalizedKey: String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let first = trimmed.first, first.isASCII, first.isLetter else { return "" }
        return String(first)
    }

    var isEnabled: Bool {
        !normalizedKey.isEmpty
    }

    var displayLabel: String {
        guard isEnabled else { return "Off" }
        return "\(modifier.symbolPrefix)\(normalizedKey.uppercased())"
    }

    func conflicts(with other: BenchShortcutBinding) -> Bool {
        guard isEnabled, other.isEnabled else { return false }
        return normalizedKey == other.normalizedKey && modifier == other.modifier
    }

    static func keyOptionLabel(_ key: String) -> String {
        key.isEmpty ? "Off" : key.uppercased()
    }
}

struct BenchInputConfiguration: Codable, Equatable, Sendable {
    var mediaButtonActions: [BenchMediaButton: BenchConfigurableAction]
    var remappableKeyActions: [BenchRemappableKey: BenchConfigurableAction]
    var gameControllerButtonActions: [BenchGameControllerButton: BenchConfigurableAction]
    var singleKeyShortcutsEnabled: Bool
    var timerShortcut: BenchShortcutBinding
    var confirmShortcut: BenchShortcutBinding

    static var `default`: BenchInputConfiguration {
        BenchInputConfiguration(
            mediaButtonActions: Dictionary(
                uniqueKeysWithValues: BenchMediaButton.allCases.map { ($0, $0.defaultAction) }
            ),
            remappableKeyActions: Dictionary(
                uniqueKeysWithValues: BenchRemappableKey.allCases.map { ($0, $0.defaultAction) }
            ),
            gameControllerButtonActions: Dictionary(
                uniqueKeysWithValues: BenchGameControllerButton.allCases.map { ($0, $0.defaultAction) }
            ),
            singleKeyShortcutsEnabled: true,
            timerShortcut: BenchShortcutBinding(key: "t", modifier: .noModifier),
            confirmShortcut: BenchShortcutBinding(key: "c", modifier: .noModifier)
        )
    }

    var hasShortcutConflict: Bool {
        timerShortcut.conflicts(with: confirmShortcut)
    }

    @discardableResult
    mutating func setTimerShortcut(_ candidate: BenchShortcutBinding) -> Bool {
        guard !candidate.conflicts(with: confirmShortcut) else { return false }
        timerShortcut = candidate
        return true
    }

    @discardableResult
    mutating func setConfirmShortcut(_ candidate: BenchShortcutBinding) -> Bool {
        guard !candidate.conflicts(with: timerShortcut) else { return false }
        confirmShortcut = candidate
        return true
    }

    func action(for button: BenchMediaButton) -> BenchConfigurableAction {
        mediaButtonActions[button] ?? button.defaultAction
    }

    func action(for key: BenchRemappableKey) -> BenchConfigurableAction {
        remappableKeyActions[key] ?? key.defaultAction
    }

    func action(for controllerButton: BenchGameControllerButton) -> BenchConfigurableAction {
        gameControllerButtonActions[controllerButton] ?? controllerButton.defaultAction
    }

    func trigger(for button: BenchMediaButton) -> BenchCommandTrigger? {
        action(for: button).commandTrigger
    }

    func trigger(for key: BenchRemappableKey) -> BenchCommandTrigger? {
        action(for: key).commandTrigger
    }

    func trigger(for controllerButton: BenchGameControllerButton) -> BenchCommandTrigger? {
        action(for: controllerButton).commandTrigger
    }

    var timerShortcutDisplay: String? {
        effectiveDisplay(for: timerShortcut)
    }

    var confirmShortcutDisplay: String? {
        effectiveDisplay(for: confirmShortcut)
    }

    var activeFunctionKeyBindings: [(BenchRemappableKey, BenchConfigurableAction)] {
        BenchRemappableKey.allCases.compactMap { key in
            guard key.isFunctionKey else { return nil }
            let assigned = action(for: key)
            return assigned == .disabled ? nil : (key, assigned)
        }
    }

    func resolveRemappableKey(
        _ key: BenchRemappableKey,
        modifiers: EventModifiers,
        isTextFieldFocused: Bool
    ) -> BenchCommandTrigger? {
        let primaryModifiers = modifiers.intersection([.control, .option, .command])
        guard primaryModifiers.isEmpty else { return nil }
        if isTextFieldFocused && !key.worksWhileTextFieldFocused {
            return nil
        }
        return trigger(for: key)
    }

    func resolveKeyPress(
        keyEquivalent: KeyEquivalent,
        characters: String,
        modifiers: EventModifiers,
        isTextFieldFocused: Bool
    ) -> BenchCommandTrigger? {
        if let remappable = BenchRemappableKey.from(keyEquivalent: keyEquivalent, characters: characters) {
            return resolveRemappableKey(remappable, modifiers: modifiers, isTextFieldFocused: isTextFieldFocused)
        }

        guard !isTextFieldFocused else { return nil }

        let primaryModifiers = modifiers.intersection([.control, .option, .command])
        let pressedLetter = resolvedLetter(keyCharacter: keyEquivalent.character, characters: characters)
        guard !pressedLetter.isEmpty else { return nil }

        if matches(shortcut: timerShortcut, letter: pressedLetter, primaryModifiers: primaryModifiers) {
            return .toggleTimer
        }
        if matches(shortcut: confirmShortcut, letter: pressedLetter, primaryModifiers: primaryModifiers) {
            return .confirm
        }
        return nil
    }

    func resolveKeyPress(
        keyCharacter: Character,
        characters: String,
        modifiers: EventModifiers,
        isTextFieldFocused: Bool
    ) -> BenchCommandTrigger? {
        resolveKeyPress(
            keyEquivalent: KeyEquivalent(keyCharacter),
            characters: characters,
            modifiers: modifiers,
            isTextFieldFocused: isTextFieldFocused
        )
    }

    private func effectiveDisplay(for binding: BenchShortcutBinding) -> String? {
        guard binding.isEnabled else { return nil }
        if binding.modifier == .noModifier && !singleKeyShortcutsEnabled {
            return nil
        }
        return binding.displayLabel
    }

    private func matches(
        shortcut: BenchShortcutBinding,
        letter: String,
        primaryModifiers: EventModifiers
    ) -> Bool {
        guard shortcut.isEnabled else { return false }
        if shortcut.modifier == .noModifier && !singleKeyShortcutsEnabled {
            return false
        }
        return shortcut.normalizedKey == letter && primaryModifiers == shortcut.modifier.eventModifiers
    }

    private func resolvedLetter(keyCharacter: Character, characters: String) -> String {
        let keyLower = String(keyCharacter).lowercased()
        if let first = keyLower.first, first.isASCII, first.isLetter {
            return String(first)
        }
        let charsLower = characters.lowercased()
        if let first = charsLower.first, first.isASCII, first.isLetter {
            return String(first)
        }
        return ""
    }

    func encodedData() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func decode(from data: Data) -> BenchInputConfiguration {
        guard !data.isEmpty,
              let decoded = try? JSONDecoder().decode(BenchInputConfiguration.self, from: data) else {
            return .default
        }
        return decoded
    }

    static func load(from defaults: UserDefaults = .standard) -> BenchInputConfiguration {
        guard let data = defaults.data(forKey: BenchInputKeys.configData) else {
            return .default
        }
        return decode(from: data)
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(encodedData(), forKey: BenchInputKeys.configData)
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: BenchInputKeys.configData)
    }
}

enum AccessibleTapTargetMetrics {
    static func minimumDimension(largerTargets: Bool) -> CGFloat {
        largerTargets ? 56 : 44
    }

    static func benchPrimaryControlHeight(largerTargets: Bool) -> CGFloat {
        largerTargets ? 64 : 52
    }

    static func benchStepButtonSize(largerTargets: Bool) -> CGFloat {
        largerTargets ? 56 : 44
    }

    static func denseRowActionHeight(largerTargets: Bool) -> CGFloat {
        largerTargets ? 52 : 44
    }
}

private struct AccessibleTapTargetModifier: ViewModifier {
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false
    let enforceOnMacOS: Bool

    func body(content: Content) -> some View {
        let size = AccessibleTapTargetMetrics.minimumDimension(largerTargets: largerTapTargets)
        #if os(iOS)
        content
            .frame(minWidth: size, minHeight: size)
            .contentShape(Rectangle())
        #else
        if enforceOnMacOS || largerTapTargets {
            content
                .frame(minWidth: largerTapTargets ? size : 32, minHeight: largerTapTargets ? size : 32)
                .contentShape(Rectangle())
        } else {
            content
                .contentShape(Rectangle())
        }
        #endif
    }
}

extension View {
    func accessibleTapTarget(enforceOnMacOS: Bool = false) -> some View {
        modifier(AccessibleTapTargetModifier(enforceOnMacOS: enforceOnMacOS))
    }
}
