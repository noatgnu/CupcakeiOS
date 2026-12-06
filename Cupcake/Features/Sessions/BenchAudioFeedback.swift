import AVFoundation
import AudioToolbox
import CupcakeTranscription
import Foundation

@MainActor
@Observable
final class BenchAudioFeedback: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private(set) var isSpeaking = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func playEarcon(_ kind: BenchEarconKind, verbosity: BenchFeedbackVerbosity) {
        guard verbosity != .quiet else { return }
        #if os(iOS)
        let soundID: SystemSoundID
        switch kind {
        case .listening: soundID = 1113
        case .captured: soundID = 1114
        case .confirmNeeded: soundID = 1057
        case .error: soundID = 1053
        case .timerDone: soundID = 1005
        }
        AudioServicesPlaySystemSound(soundID)
        #else
        switch kind {
        case .listening, .captured, .confirmNeeded, .timerDone, .error:
            AudioServicesPlaySystemSound(kSystemSoundID_UserPreferredAlert)
        }
        #endif
    }

    func speak(_ text: String, verbosity: BenchFeedbackVerbosity) {
        guard verbosity == .fullReadback else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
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
}
