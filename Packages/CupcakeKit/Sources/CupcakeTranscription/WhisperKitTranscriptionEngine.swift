import Foundation
@preconcurrency import WhisperKit

public actor WhisperKitTranscriptionEngine: TranscriptionEngine {
    private let modelVariant: String
    private nonisolated(unsafe) var cachedPipe: WhisperKit?

    public init(modelVariant: String) {
        self.modelVariant = modelVariant
    }

    public nonisolated func supportsOnDeviceRecognition(languageCode: String) -> Bool {
        true
    }

    public func transcribe(fileURL: URL, languageCode: String, vocabulary: [String]) async throws -> TranscriptionResult {
        let pipe = try await loadedPipe()
        let audioFileURL = try await AudioTrackExtractor.extractAudioTrack(from: fileURL)

        var options = DecodingOptions()
        options.task = .transcribe
        options.language = WhisperKitMapping.whisperLanguageCode(from: languageCode)

        if !vocabulary.isEmpty, let tokenizer = pipe.tokenizer {
            let specialTokenBegin = tokenizer.specialTokens.specialTokenBegin
            let promptTokens = WhisperKitMapping.budgetedGlossaryTokens(vocabulary: vocabulary) { prompt in
                tokenizer.encode(text: prompt).filter { $0 < specialTokenBegin }
            }
            if !promptTokens.isEmpty {
                options.promptTokens = promptTokens
                options.usePrefillPrompt = true
                options.firstTokenLogProbThreshold = nil
            }
        }

        let results = try await pipe.transcribe(audioPath: audioFileURL.path, decodeOptions: options)

        let segments = results.flatMap { result in
            result.segments.map { segment in
                WhisperKitMapping.makeSegment(text: WhisperKitMapping.scriptNormalized(segment.text, languageCode: languageCode), start: segment.start, end: segment.end)
            }
        }
        let text = WhisperKitMapping.scriptNormalized(WhisperKitMapping.stripSpecialTokens(from: results.map(\.text).joined(separator: " ")), languageCode: languageCode)

        return TranscriptionResult(
            text: text,
            languageCode: languageCode,
            isOnDevice: true,
            segments: segments
        )
    }

    private func loadedPipe() async throws -> WhisperKit {
        if let cachedPipe { return cachedPipe }
        let pipe = try await WhisperKit(WhisperKitConfig(model: modelVariant, load: true))
        cachedPipe = pipe
        return pipe
    }
}
