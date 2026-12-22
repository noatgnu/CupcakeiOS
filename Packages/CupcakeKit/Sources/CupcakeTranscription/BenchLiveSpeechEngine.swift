@preconcurrency import AVFoundation
import Foundation
@preconcurrency import Speech

@MainActor
@Observable
public final class BenchLiveSpeechEngine {
    public private(set) var isListening = false
    public private(set) var partialTranscript = ""
    public private(set) var audioLevel: Float = 0
    public private(set) var lastError: String?

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var onFinalTranscript: ((String) -> Void)?
    private var hasDeliveredFinal = false

    public init() {}

    public func startListening(
        localeIdentifier: String = Locale.current.identifier,
        vocabulary: [String] = [],
        onFinal: @escaping (String) -> Void
    ) async {
        stopListening(deliverPartial: false)
        lastError = nil
        partialTranscript = ""
        hasDeliveredFinal = false
        onFinalTranscript = onFinal

        let speechAuthorized = await SpeechTranscriber.requestAuthorization()
        guard speechAuthorized else {
            lastError = "Speech recognition permission was denied."
            return
        }

        let micAuthorized = await requestMicrophonePermission()
        guard micAuthorized else {
            lastError = "Microphone permission was denied."
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable else {
            lastError = "On-device speech recognizer is unavailable."
            return
        }

        do {
            #if os(iOS)
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.allowBluetoothHFP, .defaultToSpeaker, .duckOthers]
            )
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            #endif

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            if !vocabulary.isEmpty {
                request.contextualStrings = TranscriptionHints.appleContextualStrings(vocabulary)
            }

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, request] buffer, _ in
                request.append(buffer)
                let rms = Self.computeRMS(buffer: buffer)
                Task { @MainActor [weak self] in
                    self?.audioLevel = rms
                }
            }

            engine.prepare()
            try engine.start()

            audioEngine = engine
            recognitionRequest = request
            isListening = true

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let formatted = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let errorMessage = error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let formatted, !formatted.isEmpty {
                        self.partialTranscript = formatted
                    }
                    if isFinal {
                        self.deliverFinalIfNeeded(self.partialTranscript)
                        self.cleanupAudio()
                    } else if let errorMessage, !self.hasDeliveredFinal {
                        if !self.partialTranscript.isEmpty {
                            self.deliverFinalIfNeeded(self.partialTranscript)
                        } else {
                            self.lastError = errorMessage
                        }
                        self.cleanupAudio()
                    }
                }
            }
        } catch {
            lastError = error.localizedDescription
            cleanupAudio()
        }
    }

    public func stopListening(deliverPartial: Bool = true) {
        let currentTranscript = partialTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        recognitionRequest?.endAudio()
        cleanupAudio()
        if deliverPartial, !currentTranscript.isEmpty {
            deliverFinalIfNeeded(currentTranscript)
        }
    }

    private func deliverFinalIfNeeded(_ transcript: String) {
        guard !hasDeliveredFinal else { return }
        let cleaned = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        hasDeliveredFinal = true
        let callback = onFinalTranscript
        onFinalTranscript = nil
        callback?(cleaned)
    }

    private func cleanupAudio() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isListening = false
        audioLevel = 0
    }

    private func requestMicrophonePermission() async -> Bool {
        #if os(iOS)
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        #else
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
        #endif
    }

    nonisolated private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<count {
            let sample = channelData[index]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(count))
        return min(1, max(0, rms * 6))
    }
}
