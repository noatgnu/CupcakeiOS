import CupcakeTranscription
import Foundation
import MediaPlayer

@MainActor
final class BenchBluetoothTrigger {
    private var isActive = false
    private var onTrigger: ((BenchCommandTrigger) -> Void)?
    private var resolveAction: @MainActor (BenchMediaButton) -> BenchCommandTrigger?

    private var toggleTarget: Any?
    private var playTarget: Any?
    private var pauseTarget: Any?
    private var nextTarget: Any?
    private var previousTarget: Any?

    init(
        resolveAction: @escaping @MainActor (BenchMediaButton) -> BenchCommandTrigger? = { button in
            BenchInputConfiguration.load().trigger(for: button)
        }
    ) {
        self.resolveAction = resolveAction
    }

    func activate(onTrigger: @escaping (BenchCommandTrigger) -> Void) {
        self.onTrigger = onTrigger
        guard !isActive else { return }
        isActive = true

        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.isEnabled = true
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true

        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .paused
        #endif

        toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaButton(.togglePlayPause)
            }
            return .success
        }
        playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaButton(.play)
            }
            return .success
        }
        pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaButton(.pause)
            }
            return .success
        }
        nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaButton(.nextTrack)
            }
            return .success
        }
        previousTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaButton(.previousTrack)
            }
            return .success
        }
    }

    func handleMediaButton(_ button: BenchMediaButton) {
        guard isActive, let trigger = resolveAction(button) else { return }
        onTrigger?(trigger)
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        onTrigger = nil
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
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .unknown
        #endif
    }
}
