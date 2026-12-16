import Foundation
import OSLog
#if canImport(FoundationModels)
import FoundationModels
#endif

public enum BenchSLMRuntimeStatus: Equatable, Sendable {
    case appleFoundationModelsAvailable
    case appleFoundationModelsUnavailable(reason: String)
    case fallbackOnly(reason: String)

    public var displaySummary: String {
        switch self {
        case .appleFoundationModelsAvailable:
            return "Apple Foundation Models (On-Device, Ready)"
        case .appleFoundationModelsUnavailable(let reason):
            return "Multi-Clause Parser active (\(reason))"
        case .fallbackOnly(let reason):
            return "Multi-Clause Parser active (\(reason))"
        }
    }
}

public struct BenchSLMResult: Equatable, Sendable {
    public let proposal: BenchSLMToolProposal
    public let engineLabel: String
    public let rawJSON: String
    public let fallbackReason: String?

    public init(
        proposal: BenchSLMToolProposal,
        engineLabel: String,
        rawJSON: String,
        fallbackReason: String? = nil
    ) {
        self.proposal = proposal
        self.engineLabel = engineLabel
        self.rawJSON = rawJSON
        self.fallbackReason = fallbackReason
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct FMReagentActionCall {
    @Guide(description: "Reagent name spoken by the scientist")
    var reagentQuery: String
    @Guide(description: "Numeric quantity used or added")
    var quantity: Double
    @Guide(description: "Measurement unit such as µL, mL, µg, mg, g")
    var unit: String
    @Guide(description: "Either reserve or add")
    var actionType: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct FMTimerCall {
    @Guide(description: "Timer action on the active step's preset timer: start, stop, or reset")
    var action: String
    @Guide(description: "Optional description such as incubation on ice")
    var label: String?
    @Guide(description: "Duration in seconds only if the scientist stated one, otherwise null")
    var durationSeconds: Int?
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct FMMetadataCall {
    @Guide(description: "SDRF or metadata column name")
    var columnQuery: String
    @Guide(description: "Desired metadata value")
    var valueQuery: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct FMBenchProposal {
    @Guide(description: "Reagent deductions or additions mentioned")
    var reagentActions: [FMReagentActionCall]
    @Guide(description: "Protocol variations or deviations mentioned, e.g. instead of expected quantity or duration")
    var variations: [String]
    @Guide(description: "Step observations or measurements such as pH, temperature, or sample condition")
    var notes: [String]
    @Guide(description: "Timer commands mentioned")
    var timers: [FMTimerCall]
    @Guide(description: "Metadata column updates mentioned")
    var metadataUpdates: [FMMetadataCall]
}
#endif

public enum BenchSLMEngine {
    public static let enabledDefaultsKey = "cupcake.benchSLMEnabled"
    private static let logger = Logger(subsystem: "info.proteo.cupcake", category: "BenchSLMEngine")

    public static func availabilityStatus() -> BenchSLMRuntimeStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .appleFoundationModelsAvailable
            case .unavailable(.deviceNotEligible):
                return .appleFoundationModelsUnavailable(reason: "Device not eligible for Apple Intelligence")
            case .unavailable(.appleIntelligenceNotEnabled):
                return .appleFoundationModelsUnavailable(reason: "Apple Intelligence is disabled in System Settings")
            case .unavailable(.modelNotReady):
                return .appleFoundationModelsUnavailable(reason: "On-device Apple model is downloading")
            case .unavailable:
                return .appleFoundationModelsUnavailable(reason: "Apple Foundation Models unavailable")
            }
        }
        return .fallbackOnly(reason: "Requires iOS 26 / macOS 26 for Apple Foundation Models")
        #else
        return .fallbackOnly(reason: "Apple Foundation Models not available in this SDK")
        #endif
    }

    public static func parseNarration(
        transcript: String,
        context: BenchSLMContext
    ) async -> BenchSLMResult {
        var fallbackReason: String?
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            do {
                let session = LanguageModelSession(instructions: BenchSLMProposalCodec.buildSystemInstructions())
                let prompt = BenchSLMProposalCodec.buildUserPrompt(transcript: transcript, context: context)
                let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 512)
                let response = try await session.respond(
                    to: prompt,
                    generating: FMBenchProposal.self,
                    options: options
                )
                let fm = response.content
                let proposal = BenchSLMToolProposal(
                    reagentActions: fm.reagentActions.map {
                        BenchSLMReagentActionCall(
                            reagentQuery: $0.reagentQuery,
                            quantity: $0.quantity,
                            unit: $0.unit,
                            actionType: $0.actionType
                        )
                    },
                    variations: fm.variations.map { BenchSLMVariationCall(text: $0) },
                    notes: fm.notes.map { BenchSLMNoteCall(text: $0) },
                    timers: fm.timers.map {
                        BenchSLMTimerCall(
                            action: $0.action,
                            label: $0.label,
                            durationSeconds: $0.durationSeconds
                        )
                    },
                    metadataUpdates: fm.metadataUpdates.map {
                        BenchSLMMetadataCall(columnQuery: $0.columnQuery, valueQuery: $0.valueQuery)
                    }
                ).sanitized()
                let guarded = BenchNarrationGuards.apply(to: proposal, transcript: transcript)

                if !guarded.isEmpty {
                    let rawJSON = BenchSLMProposalCodec.encodeJSON(guarded)
                    return BenchSLMResult(
                        proposal: guarded,
                        engineLabel: "Apple Foundation Models",
                        rawJSON: rawJSON
                    )
                }
                fallbackReason = "Apple Foundation Models returned an empty proposal"
                logger.warning("Apple Foundation Models returned an empty proposal; falling back to multi-clause parser.")
            } catch {
                fallbackReason = "Apple Foundation Models failed: \(error.localizedDescription)"
                logger.error("Apple Foundation Models inference failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        #endif

        let fallback = BenchNarrationGuards.apply(
            to: BenchSLMNarrationExtractor.extractFallback(transcript: transcript, context: context),
            transcript: transcript
        )
        let rawJSON = BenchSLMProposalCodec.encodeJSON(fallback)
        return BenchSLMResult(
            proposal: fallback,
            engineLabel: "Structured Multi-Clause Parser",
            rawJSON: rawJSON,
            fallbackReason: fallbackReason
        )
    }
}
