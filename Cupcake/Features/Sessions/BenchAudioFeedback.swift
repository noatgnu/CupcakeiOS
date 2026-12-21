import AVFoundation
import AudioToolbox
import CupcakeTranscription
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
@Observable
final class BenchAudioFeedback: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private let isScreenReaderActiveProvider: () -> Bool
    private let announcementPoster: (String) -> Void
    private let speechExecutor: (String) -> Void
    private let hapticExecutor: (BenchEarconKind) -> Void
    private let audioEarconExecutor: (BenchEarconKind) -> Void

    private(set) var isSpeaking = false
    private(set) var lastCue: BenchEarconCue?
    var hapticsEnabled = true
    let isSilenced: Bool

    static var isSilencedForUITesting: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--ui-testing-reset-state") && !arguments.contains("--ui-testing-allow-audio")
    }

    override convenience init() {
        self.init(
            isScreenReaderActive: Self.defaultIsScreenReaderActive,
            announcementPoster: { text in
                AccessibilityNotification.Announcement(text).post()
            },
            speechExecutor: nil,
            hapticExecutor: Self.defaultPlayHaptic,
            audioEarconExecutor: Self.defaultPlayAudioEarcon,
            isSilenced: Self.isSilencedForUITesting
        )
    }

    init(
        isScreenReaderActive: @escaping () -> Bool,
        announcementPoster: @escaping (String) -> Void = { text in
            AccessibilityNotification.Announcement(text).post()
        },
        speechExecutor: ((String) -> Void)? = nil,
        hapticExecutor: @escaping (BenchEarconKind) -> Void = BenchAudioFeedback.defaultPlayHaptic,
        audioEarconExecutor: @escaping (BenchEarconKind) -> Void = BenchAudioFeedback.defaultPlayAudioEarcon,
        isSilenced: Bool = false
    ) {
        self.isSilenced = isSilenced
        self.isScreenReaderActiveProvider = isScreenReaderActive
        self.announcementPoster = announcementPoster
        self.speechExecutor = speechExecutor ?? { _ in }
        self.hapticExecutor = hapticExecutor
        self.audioEarconExecutor = audioEarconExecutor
        self.usesCustomSpeechExecutor = speechExecutor != nil
        super.init()
        synthesizer.delegate = self
    }

    private let usesCustomSpeechExecutor: Bool

    var isScreenReaderActive: Bool {
        isScreenReaderActiveProvider()
    }

    func playEarcon(_ kind: BenchEarconKind, verbosity: BenchFeedbackVerbosity, showsVisualCue: Bool = true) {
        if showsVisualCue {
            lastCue = BenchEarconCue(kind: kind)
        }
        guard !isSilenced else { return }
        if hapticsEnabled {
            hapticExecutor(kind)
        }
        guard verbosity != .quiet else { return }
        audioEarconExecutor(kind)
    }

    func speak(
        _ text: String,
        verbosity: BenchFeedbackVerbosity,
        announceWhenScreenReaderActive: Bool = false
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isScreenReaderActiveProvider() {
            if announceWhenScreenReaderActive {
                announcementPoster(trimmed)
            }
            return
        }
        guard verbosity == .fullReadback, !isSilenced else { return }
        if usesCustomSpeechExecutor {
            isSpeaking = true
            speechExecutor(trimmed)
            return
        }
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }

    private static func defaultIsScreenReaderActive() -> Bool {
        #if os(iOS)
        return UIAccessibility.isVoiceOverRunning
        #elseif os(macOS)
        return NSWorkspace.shared.isVoiceOverEnabled
        #else
        return false
        #endif
    }

    private static func defaultPlayHaptic(_ kind: BenchEarconKind) {
        #if os(iOS)
        switch kind {
        case .listening:
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.prepare()
            generator.impactOccurred()
        case .captured:
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(.success)
        case .confirmNeeded, .timerWarning:
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(.warning)
        case .error:
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(.error)
        case .timerDone:
            let notification = UINotificationFeedbackGenerator()
            notification.prepare()
            notification.notificationOccurred(.success)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                let impact = UIImpactFeedbackGenerator(style: .heavy)
                impact.prepare()
                impact.impactOccurred()
            }
        }
        #elseif os(macOS)
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch kind {
        case .listening:
            pattern = .alignment
        case .captured:
            pattern = .generic
        case .confirmNeeded, .timerWarning, .error, .timerDone:
            pattern = .levelChange
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        #endif
    }

    private static func defaultPlayAudioEarcon(_ kind: BenchEarconKind) {
        #if os(iOS)
        let soundID: SystemSoundID
        switch kind {
        case .listening: soundID = 1113
        case .captured: soundID = 1114
        case .confirmNeeded: soundID = 1057
        case .timerWarning: soundID = 1103
        case .error: soundID = 1053
        case .timerDone: soundID = 1005
        }
        AudioServicesPlaySystemSound(soundID)
        #else
        switch kind {
        case .listening, .captured, .confirmNeeded, .timerWarning, .timerDone, .error:
            AudioServicesPlaySystemSound(kSystemSoundID_UserPreferredAlert)
        }
        #endif
    }
}

struct BenchEarconCue: Equatable {
    let kind: BenchEarconKind
    let id = UUID()
}

struct BenchVisualCue: Equatable {
    let kind: BenchEarconKind
    let message: String

    static let bannerKinds: Set<BenchEarconKind> = [.captured, .error, .timerWarning, .timerDone]

    var persistsUntilDismissed: Bool {
        kind == .timerDone
    }

    var isDismissible: Bool {
        kind == .timerDone || kind == .error
    }

    static func raised(by cue: BenchEarconCue?, status: String) -> BenchVisualCue? {
        guard let cue, bannerKinds.contains(cue.kind) else { return nil }
        return BenchVisualCue(kind: cue.kind, message: status)
    }

    func survives(statusChangeTo status: String) -> Bool {
        persistsUntilDismissed || status == message
    }
}
