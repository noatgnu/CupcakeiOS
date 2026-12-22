import CupcakeTranscription
import Foundation
import GameController

@MainActor
final class BenchGameControllerTrigger {
    private var isActive = false
    private var onTrigger: ((BenchCommandTrigger) -> Void)?
    private var resolveAction: @MainActor (BenchGameControllerButton) -> BenchCommandTrigger?
    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?
    private var boundControllers: [GCController] = []

    init(
        resolveAction: @escaping @MainActor (BenchGameControllerButton) -> BenchCommandTrigger? = { button in
            BenchInputConfiguration.load().trigger(for: button)
        }
    ) {
        self.resolveAction = resolveAction
    }

    func activate(onTrigger: @escaping (BenchCommandTrigger) -> Void) {
        self.onTrigger = onTrigger
        guard !isActive else { return }
        isActive = true

        for controller in GCController.controllers() {
            attach(controller)
        }

        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            Task { @MainActor [weak self] in
                self?.attach(controller)
            }
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            Task { @MainActor [weak self] in
                self?.detach(controller)
            }
        }
    }

    func handleControllerButton(_ button: BenchGameControllerButton) {
        guard isActive, let trigger = resolveAction(button) else { return }
        onTrigger?(trigger)
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        onTrigger = nil
        if let connectObserver {
            NotificationCenter.default.removeObserver(connectObserver)
            self.connectObserver = nil
        }
        if let disconnectObserver {
            NotificationCenter.default.removeObserver(disconnectObserver)
            self.disconnectObserver = nil
        }
        for controller in boundControllers {
            clearHandlers(on: controller)
        }
        boundControllers.removeAll()
    }

    private func attach(_ controller: GCController) {
        guard isActive, !boundControllers.contains(where: { $0 === controller }) else { return }
        boundControllers.append(controller)

        if let gamepad = controller.extendedGamepad {
            bind(gamepad.buttonA, to: .buttonA)
            bind(gamepad.buttonB, to: .buttonB)
            bind(gamepad.buttonX, to: .buttonX)
            bind(gamepad.buttonY, to: .buttonY)
            bind(gamepad.leftShoulder, to: .leftShoulder)
            bind(gamepad.rightShoulder, to: .rightShoulder)
            bind(gamepad.dpad.left, to: .dpadLeft)
            bind(gamepad.dpad.right, to: .dpadRight)
        } else if let micro = controller.microGamepad {
            bind(micro.buttonA, to: .buttonA)
            bind(micro.buttonX, to: .buttonX)
            bind(micro.dpad.left, to: .dpadLeft)
            bind(micro.dpad.right, to: .dpadRight)
        }
    }

    private func detach(_ controller: GCController) {
        clearHandlers(on: controller)
        boundControllers.removeAll { $0 === controller }
    }

    private func bind(_ input: GCControllerButtonInput, to button: BenchGameControllerButton) {
        input.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                self?.handleControllerButton(button)
            }
        }
    }

    private func clearHandlers(on controller: GCController) {
        if let gamepad = controller.extendedGamepad {
            gamepad.buttonA.pressedChangedHandler = nil
            gamepad.buttonB.pressedChangedHandler = nil
            gamepad.buttonX.pressedChangedHandler = nil
            gamepad.buttonY.pressedChangedHandler = nil
            gamepad.leftShoulder.pressedChangedHandler = nil
            gamepad.rightShoulder.pressedChangedHandler = nil
            gamepad.dpad.left.pressedChangedHandler = nil
            gamepad.dpad.right.pressedChangedHandler = nil
        }
        if let micro = controller.microGamepad {
            micro.buttonA.pressedChangedHandler = nil
            micro.buttonX.pressedChangedHandler = nil
            micro.dpad.left.pressedChangedHandler = nil
            micro.dpad.right.pressedChangedHandler = nil
        }
    }
}
