import CupcakeTranscription
import SwiftUI

#if os(iOS)
import UIKit

enum BenchHIDKeyMapper {
    static func remappableKey(for usage: UIKeyboardHIDUsage) -> BenchRemappableKey? {
        switch usage {
        case .keyboardPageUp: .pageUp
        case .keyboardPageDown: .pageDown
        case .keyboardLeftArrow: .leftArrow
        case .keyboardRightArrow: .rightArrow
        case .keyboardF13: .f13
        case .keyboardF14: .f14
        case .keyboardF15: .f15
        case .keyboardF16: .f16
        case .keyboardF17: .f17
        case .keyboardF18: .f18
        case .keyboardF19: .f19
        case .keyboardF20: .f20
        case .keyboardF21: .f21
        case .keyboardF22: .f22
        case .keyboardF23: .f23
        case .keyboardF24: .f24
        default: nil
        }
    }

    static func remappableKey(for key: UIKey) -> BenchRemappableKey? {
        if let mapped = remappableKey(for: key.keyCode) {
            return mapped
        }
        if let first = key.charactersIgnoringModifiers.first,
           let mapped = BenchRemappableKey.from(character: first) {
            return mapped
        }
        return nil
    }

    static func eventModifiers(from flags: UIKeyModifierFlags) -> EventModifiers {
        var modifiers: EventModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.alternate) { modifiers.insert(.option) }
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }
}

struct BenchHardwareKeyInterceptor: UIViewRepresentable {
    let shouldHoldFirstResponder: Bool
    let priorityNavigationKeys: Set<BenchRemappableKey>
    let onRemappableKey: (BenchRemappableKey, EventModifiers) -> Bool
    let onCharacterKey: (Character, String, EventModifiers) -> Bool
    let onDirectTrigger: (BenchCommandTrigger) -> Bool
    let onEscape: () -> Bool

    func makeUIView(context: Context) -> BenchHardwareKeyCatcherView {
        let view = BenchHardwareKeyCatcherView()
        view.shouldHoldFirstResponder = shouldHoldFirstResponder
        view.priorityNavigationKeys = priorityNavigationKeys
        view.onRemappableKey = onRemappableKey
        view.onCharacterKey = onCharacterKey
        view.onDirectTrigger = onDirectTrigger
        view.onEscape = onEscape
        return view
    }

    func updateUIView(_ uiView: BenchHardwareKeyCatcherView, context: Context) {
        let previousHold = uiView.shouldHoldFirstResponder
        uiView.shouldHoldFirstResponder = shouldHoldFirstResponder
        if !shouldHoldFirstResponder && uiView.isFirstResponder {
            _ = uiView.resignFirstResponder()
        }
        uiView.priorityNavigationKeys = priorityNavigationKeys
        uiView.onRemappableKey = onRemappableKey
        uiView.onCharacterKey = onCharacterKey
        uiView.onDirectTrigger = onDirectTrigger
        uiView.onEscape = onEscape
        if shouldHoldFirstResponder && (!previousHold || !uiView.isFirstResponder) {
            uiView.reclaimFirstResponderIfNeeded()
        }
    }
}

final class BenchHardwareKeyCatcherView: UIView {
    var shouldHoldFirstResponder = true
    var priorityNavigationKeys: Set<BenchRemappableKey> = []
    var onRemappableKey: ((BenchRemappableKey, EventModifiers) -> Bool)?
    var onCharacterKey: ((Character, String, EventModifiers) -> Bool)?
    var onDirectTrigger: ((BenchCommandTrigger) -> Bool)?
    var onEscape: (() -> Bool)?

    private var endEditingObserver: NSObjectProtocol?
    private var didBecomeActiveObserver: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFirstResponder: Bool {
        shouldHoldFirstResponder && !isCoveredByPresentation
    }

    var isCoveredByPresentation: Bool {
        var responder: UIResponder? = next
        while let current = responder, !(current is UIViewController) {
            responder = current.next
        }
        guard var controller = responder as? UIViewController else { return false }
        while let parent = controller.parent {
            controller = parent
        }
        guard let presented = controller.presentedViewController else { return false }
        return !presented.isBeingDismissed
    }

    override var keyCommands: [UIKeyCommand]? {
        guard shouldHoldFirstResponder, !isCoveredByPresentation else { return nil }
        var commands: [UIKeyCommand] = []
        if priorityNavigationKeys.contains(.pageUp) {
            let cmd = UIKeyCommand(input: UIKeyCommand.inputPageUp, modifierFlags: [], action: #selector(handlePageUpCommand))
            cmd.wantsPriorityOverSystemBehavior = true
            commands.append(cmd)
        }
        if priorityNavigationKeys.contains(.pageDown) {
            let cmd = UIKeyCommand(input: UIKeyCommand.inputPageDown, modifierFlags: [], action: #selector(handlePageDownCommand))
            cmd.wantsPriorityOverSystemBehavior = true
            commands.append(cmd)
        }
        if priorityNavigationKeys.contains(.leftArrow) {
            let cmd = UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(handleLeftArrowCommand))
            cmd.wantsPriorityOverSystemBehavior = true
            commands.append(cmd)
        }
        if priorityNavigationKeys.contains(.rightArrow) {
            let cmd = UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(handleRightArrowCommand))
            cmd.wantsPriorityOverSystemBehavior = true
            commands.append(cmd)
        }
        let esc = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(handleEscapeCommand))
        esc.wantsPriorityOverSystemBehavior = true
        commands.append(esc)
        return commands
    }

    @objc private func handlePageUpCommand() {
        _ = onRemappableKey?(.pageUp, [])
    }

    @objc private func handlePageDownCommand() {
        _ = onRemappableKey?(.pageDown, [])
    }

    @objc private func handleLeftArrowCommand() {
        _ = onRemappableKey?(.leftArrow, [])
    }

    @objc private func handleRightArrowCommand() {
        _ = onRemappableKey?(.rightArrow, [])
    }

    @objc private func handleEscapeCommand() {
        _ = onEscape?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            installObserversIfNeeded()
            reclaimFirstResponderIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.reclaimFirstResponderIfNeeded()
            }
        } else {
            removeObservers()
        }
    }

    deinit {
        removeObservers()
    }

    private func installObserversIfNeeded() {
        if endEditingObserver == nil {
            endEditingObserver = NotificationCenter.default.addObserver(
                forName: UITextField.textDidEndEditingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reclaimFirstResponderIfNeeded()
                }
            }
        }
        if didBecomeActiveObserver == nil {
            didBecomeActiveObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reclaimFirstResponderIfNeeded()
                }
            }
        }
    }

    private func removeObservers() {
        if let endEditingObserver {
            NotificationCenter.default.removeObserver(endEditingObserver)
            self.endEditingObserver = nil
        }
        if let didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(didBecomeActiveObserver)
            self.didBecomeActiveObserver = nil
        }
    }

    func reclaimFirstResponderIfNeeded(remainingAttempts: Int = 12, delay: TimeInterval = 0) {
        guard shouldHoldFirstResponder, window != nil, !isFirstResponder else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.shouldHoldFirstResponder, self.window != nil, !self.isFirstResponder else {
                return
            }
            if self.isCoveredByPresentation || !self.becomeFirstResponder() {
                guard remainingAttempts > 0 else { return }
                self.reclaimFirstResponderIfNeeded(remainingAttempts: remainingAttempts - 1, delay: 0.15)
            }
        }
    }

    func handleHIDKey(
        usage: UIKeyboardHIDUsage,
        charactersIgnoringModifiers: String,
        modifierFlags: UIKeyModifierFlags
    ) -> Bool {
        let modifiers = BenchHIDKeyMapper.eventModifiers(from: modifierFlags)
        let primaryModifiers = modifiers.intersection([.control, .option, .command])
        if usage == .keyboardEscape, primaryModifiers.isEmpty {
            return onEscape?() == true
        }
        if let remappable = BenchHIDKeyMapper.remappableKey(for: usage)
            ?? charactersIgnoringModifiers.first.flatMap(BenchRemappableKey.from(character:)) {
            return onRemappableKey?(remappable, modifiers) == true
        }
        if primaryModifiers.isEmpty,
           usage == .keyboardSpacebar || usage == .keyboardReturnOrEnter || usage == .keypadEnter {
            return onDirectTrigger?(.pushToTalkToggle) == true
        }
        if let first = charactersIgnoringModifiers.first {
            return onCharacterKey?(first, charactersIgnoringModifiers, modifiers) == true
        }
        return false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard shouldHoldFirstResponder, !isCoveredByPresentation else {
            _ = resignFirstResponder()
            super.pressesBegan(presses, with: event)
            return
        }
        var unhandled = Set<UIPress>()
        for press in presses {
            if let key = press.key,
               handleHIDKey(
                   usage: key.keyCode,
                   charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                   modifierFlags: key.modifierFlags
               ) {
                continue
            }
            unhandled.insert(press)
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }
}
#elseif os(macOS)
import AppKit

struct BenchHardwareKeyInterceptor: NSViewRepresentable {
    let onRemappableKey: (BenchRemappableKey, EventModifiers, Bool) -> Bool
    var onEscape: ((Bool) -> Bool)? = nil

    func makeNSView(context: Context) -> BenchMacKeyMonitorView {
        let view = BenchMacKeyMonitorView()
        view.onRemappableKey = onRemappableKey
        view.onEscape = onEscape
        return view
    }

    func updateNSView(_ nsView: BenchMacKeyMonitorView, context: Context) {
        nsView.onRemappableKey = onRemappableKey
        nsView.onEscape = onEscape
    }
}

final class BenchMacKeyMonitorView: NSView {
    var onRemappableKey: ((BenchRemappableKey, EventModifiers, Bool) -> Bool)?
    var onEscape: ((Bool) -> Bool)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installMonitorIfNeeded()
        } else {
            removeMonitor()
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let window = self.window,
                  window.isKeyWindow else {
                return event
            }
            var modifiers: EventModifiers = []
            if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
            if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            let isEditingText = window.firstResponder is NSTextView
            if event.keyCode == 53,
               modifiers.intersection([.control, .option, .command]).isEmpty,
               self.onEscape?(isEditingText) == true {
                return nil
            }
            guard let characters = event.charactersIgnoringModifiers,
                  let first = characters.first,
                  let remappable = BenchRemappableKey.from(character: first) else {
                return event
            }
            if self.onRemappableKey?(remappable, modifiers, isEditingText) == true {
                return nil
            }
            return event
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
#endif
