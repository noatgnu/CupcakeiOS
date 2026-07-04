import CupcakeTranscription
import Foundation
#if os(iOS)
import MediaPlayer
#endif

@MainActor
final class BenchBluetoothTrigger {
    private var isActive = false
    private var onTrigger: ((BenchCommandTrigger) -> Void)?

    #if os(iOS)
    private var toggleTarget: Any?
    private var playTarget: Any?
    private var pauseTarget: Any?
    private var nextTarget: Any?
    private var previousTarget: Any?
    #endif

    func activate(onTrigger: @escaping (BenchCommandTrigger) -> Void) {
        self.onTrigger = onTrigger
        guard !isActive else { return }
        isActive = true
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.isEnabled = true
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true

        toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTrigger?(.pushToTalkToggle)
            }
            return .success
        }
        playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTrigger?(.pushToTalkStart)
            }
            return .success
        }
        pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTrigger?(.pushToTalkStop)
            }
            return .success
        }
        nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTrigger?(.nextStep)
            }
            return .success
        }
        previousTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTrigger?(.previousStep)
            }
            return .success
        }
        #endif
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        onTrigger = nil
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
        if let toggleTarget { center.togglePlayPauseCommand.removeTarget(toggleTarget) }
        if let playTarget { center.playCommand.removeTarget(playTarget) }
        if let pauseTarget { center.pauseCommand.removeTarget(pauseTarget) }
        if let nextTarget { center.nextTrackCommand.removeTarget(nextTarget) }
        if let previousTarget { center.previousTrackCommand.removeTarget(previousTarget) }
        toggleTarget = nil
        playTarget = nil
        pauseTarget = nil
        nextTarget = nil
        previousTarget = nil
        #endif
    }
}
