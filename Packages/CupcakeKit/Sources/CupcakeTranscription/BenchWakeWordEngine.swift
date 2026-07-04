@preconcurrency import AVFoundation
import Foundation
import SherpaOnnx

private final class WakeWordSpotterBox: @unchecked Sendable {
    private let spotter: SherpaOnnxKeywordSpotterWrapper
    private var lastTriggerTime: TimeInterval = 0
    private let refractoryInterval: TimeInterval = 1.5

    init(paths: BenchWakeWordModelPaths, sensitivity: BenchWakeWordSensitivity) {
        let transducer = sherpaOnnxOnlineTransducerModelConfig(
            encoder: paths.encoder.path,
            decoder: paths.decoder.path,
            joiner: paths.joiner.path
        )
        let modelConfig = sherpaOnnxOnlineModelConfig(
            tokens: paths.tokens.path,
            transducer: transducer,
            numThreads: 2,
            provider: "cpu",
            modelType: "zipformer2"
        )
        let featConfig = sherpaOnnxFeatureConfig(
            sampleRate: 16000,
            featureDim: 80
        )
        var kwsConfig = sherpaOnnxKeywordSpotterConfig(
            featConfig: featConfig,
            modelConfig: modelConfig,
            keywordsFile: paths.keywordsFile.path,
            maxActivePaths: 4,
            numTrailingBlanks: 2,
            keywordsScore: sensitivity.keywordsScore,
            keywordsThreshold: sensitivity.keywordsThreshold
        )
        self.spotter = SherpaOnnxKeywordSpotterWrapper(config: &kwsConfig)
    }

    func process(samples: [Float], now: TimeInterval) -> String? {
        guard !samples.isEmpty else { return nil }
        spotter.acceptWaveform(samples: samples, sampleRate: 16000)
        var detected: String?
        while spotter.isReady() {
            spotter.decode()
            let keyword = spotter.getResult().keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !keyword.isEmpty {
                spotter.reset()
                if now - lastTriggerTime >= refractoryInterval {
                    lastTriggerTime = now
                    detected = keyword
                }
            }
        }
        return detected
    }

    func reset() {
        spotter.reset()
    }
}

@MainActor
@Observable
public final class BenchWakeWordEngine {
    public private(set) var isArmed = false
    public private(set) var isPaused = false
    public private(set) var audioLevel: Float = 0
    public private(set) var lastDetectedKeyword: String?
    public private(set) var lastError: String?

    private var audioEngine: AVAudioEngine?
    private var spotterBox: WakeWordSpotterBox?
    private let processingQueue = DispatchQueue(label: "info.proteo.cupcake.wakeword", qos: .userInitiated)
    private var onDetected: ((String) -> Void)?
    private var activePhrase: String = BenchWakeWordModelStore.defaultPhrase
    private var activeSensitivity: BenchWakeWordSensitivity = .normalLab

    public init() {}

    public func start(
        phrase: String = BenchWakeWordModelStore.phrase,
        sensitivity: BenchWakeWordSensitivity = BenchWakeWordModelStore.sensitivity,
        onDetected: @escaping (String) -> Void
    ) async {
        stop()
        lastError = nil
        activePhrase = phrase
        activeSensitivity = sensitivity
        self.onDetected = onDetected

        guard let paths = try? BenchWakeWordModelStore.prepareModelPaths(
            phrase: phrase,
            sensitivity: sensitivity
        ) else {
            lastError = "Download the wake-word model in Settings -> Transcription first."
            return
        }

        let micAuthorized = await requestMicrophonePermission()
        guard micAuthorized else {
            lastError = "Microphone permission is required for wake-word detection."
            return
        }

        let box = WakeWordSpotterBox(paths: paths, sensitivity: sensitivity)
        spotterBox = box
        isPaused = false
        startAudioCapture(box: box)
    }

    public func pause() {
        guard isArmed || audioEngine != nil else { return }
        isPaused = true
        stopAudioCapture()
    }

    public func resume() {
        guard isPaused, let box = spotterBox else { return }
        isPaused = false
        processingQueue.async {
            box.reset()
        }
        startAudioCapture(box: box)
    }

    public func stop() {
        isPaused = false
        stopAudioCapture()
        spotterBox = nil
        onDetected = nil
        audioLevel = 0
    }

    private func startAudioCapture(box: WakeWordSpotterBox) {
        stopAudioCapture()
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

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
                lastError = "Audio input device is unavailable."
                return
            }

            guard let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 16000,
                channels: 1,
                interleaved: false
            ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
                lastError = "Could not initialize 16 kHz audio converter."
                return
            }

            let queue = processingQueue
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
                let samples = Self.resampleTo16kMono(buffer: buffer, converter: converter, targetFormat: targetFormat)
                guard !samples.isEmpty else { return }
                let rms = Self.computeRMS(samples: samples)
                let now = ProcessInfo.processInfo.systemUptime
                queue.async { [weak self] in
                    let hit = box.process(samples: samples, now: now)
                    Task { @MainActor [weak self] in
                        guard let self, self.isArmed, !self.isPaused else { return }
                        self.audioLevel = rms
                        if let hit {
                            self.lastDetectedKeyword = hit
                            self.pause()
                            self.onDetected?(hit)
                        }
                    }
                }
            }

            engine.prepare()
            try engine.start()
            audioEngine = engine
            isArmed = true
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            stopAudioCapture()
        }
    }

    private func stopAudioCapture() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        isArmed = false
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

    nonisolated private static func resampleTo16kMono(
        buffer: AVAudioPCMBuffer,
        converter: AVAudioConverter,
        targetFormat: AVAudioFormat
    ) -> [Float] {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let outFrames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else {
            return []
        }
        var consumed = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = converted.floatChannelData?[0] else {
            return []
        }
        let count = Int(converted.frameLength)
        guard count > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: count))
    }

    nonisolated private static func computeRMS(samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples {
            sum += sample * sample
        }
        return min(1, max(0, sqrt(sum / Float(samples.count)) * 6))
    }
}
