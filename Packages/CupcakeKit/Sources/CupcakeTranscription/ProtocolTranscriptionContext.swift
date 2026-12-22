import CupcakeModels
import Foundation

public enum ProtocolTranscriptionContext {
    public static let maxTerms = 100

    public static func vocabulary(
        protocols: [CachedProtocol],
        stepReagents: [CachedStepReagent],
        reagents: [CachedReagent],
        currentStep: CachedProtocolStep? = nil,
        currentStepText: String? = nil
    ) -> [String] {
        let orderedSteps = protocols.flatMap { protocolModel in
            protocolModel.sections
                .sorted { $0.order < $1.order }
                .flatMap { $0.steps.sorted { $0.order < $1.order } }
        }
        let stepClientIDs = Set(orderedSteps.map(\.clientID))
        let reagentsByClientID = Dictionary(reagents.map { ($0.clientID, $0) }, uniquingKeysWith: { first, _ in first })
        let attached = stepReagents.filter { stepClientIDs.contains($0.stepClientID) }
        let currentStepReagentNames = attached
            .filter { $0.stepClientID == currentStep?.clientID }
            .compactMap { reagentsByClientID[$0.reagentClientID]?.name }
        let otherReagentNames = attached
            .filter { $0.stepClientID != currentStep?.clientID }
            .compactMap { reagentsByClientID[$0.reagentClientID]?.name }

        var protocolTexts: [String] = []
        for protocolModel in protocols {
            protocolTexts.append(protocolModel.protocolTitle)
            for section in protocolModel.sections.sorted(by: { $0.order < $1.order }) {
                if let description = section.sectionDescription {
                    protocolTexts.append(description)
                }
            }
        }
        protocolTexts.append(contentsOf: orderedSteps.map(\.stepDescription))

        let stepText = currentStepText ?? currentStep?.stepDescription
        return focusedTerms(
            currentStepText: stepText,
            reagentNames: currentStepReagentNames + otherReagentNames,
            protocolTexts: protocolTexts
        )
    }

    public static func focusedTerms(
        currentStepText: String?,
        reagentNames: [String],
        protocolTexts: [String],
        limit: Int = maxTerms
    ) -> [String] {
        var collector = TermCollector(limit: limit)

        if let currentStepText {
            for term in SpecialistTermExtractor.terms(in: currentStepText) {
                collector.add(term)
            }
        }

        for name in reagentNames {
            let cleaned = SpecialistTermExtractor.cleanedReagentName(name)
            if SpecialistTermExtractor.wordCount(cleaned) <= SpecialistTermExtractor.maxTermWords {
                collector.add(cleaned)
            } else {
                for term in SpecialistTermExtractor.terms(in: cleaned) {
                    collector.add(term)
                }
            }
        }

        for term in rankedByFrequency(protocolTexts.flatMap { SpecialistTermExtractor.terms(in: $0) }) {
            collector.add(term)
        }

        return collector.terms
    }

    static func rankedByFrequency(_ terms: [String]) -> [String] {
        var counts: [String: Int] = [:]
        var firstIndex: [String: Int] = [:]
        var display: [String: String] = [:]
        for (index, term) in terms.enumerated() {
            let key = term.lowercased()
            counts[key, default: 0] += 1
            if firstIndex[key] == nil {
                firstIndex[key] = index
                display[key] = term
            } else if term == key, display[key] != key {
                display[key] = term
            }
        }
        return counts.keys
            .sorted { lhs, rhs in
                let left = counts[lhs] ?? 0
                let right = counts[rhs] ?? 0
                if left != right { return left > right }
                return (firstIndex[lhs] ?? 0) < (firstIndex[rhs] ?? 0)
            }
            .compactMap { display[$0] }
    }

    private struct TermCollector {
        let limit: Int
        private(set) var terms: [String] = []
        private var seen = Set<String>()

        init(limit: Int) {
            self.limit = limit
        }

        mutating func add(_ term: String) {
            guard terms.count < limit else { return }
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            guard SpecialistTermExtractor.wordCount(trimmed) <= SpecialistTermExtractor.maxTermWords else { return }
            if seen.insert(trimmed.lowercased()).inserted {
                terms.append(trimmed)
            }
        }
    }
}
