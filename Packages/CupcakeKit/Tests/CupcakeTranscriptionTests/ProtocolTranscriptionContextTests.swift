import CupcakeModels
import Foundation
import Testing

@testable import CupcakeTranscription

@Suite("ProtocolTranscriptionContext")
struct ProtocolTranscriptionContextTests {
    private static func rab10Protocol() -> (CachedProtocol, [CachedProtocolStep]) {
        let protocolModel = CachedProtocol(serverID: 1, protocolTitle: "Expression and purification of Rab10 (1-181)", enabled: true)
        let section = CachedProtocolSection(serverID: 1, sectionDescription: "Preparation of cell lysate and pulldown of His-Rab10 on Ni-agarose", order: 0, protocolModel: protocolModel)
        let first = CachedProtocolStep(serverID: 1, stepDescription: "<p>Bind His-Rab10 to Ni-agarose and wash with Ni-Wash buffer.</p>", order: 0, section: section)
        let second = CachedProtocolStep(serverID: 2, stepDescription: "<p>Run on a Superdex 75 column and check monomeric Rab10 on a Phos-tag gel.</p>", order: 1, section: section)
        section.steps = [first, second]
        protocolModel.sections = [section]
        return (protocolModel, [first, second])
    }

    @Test("current step terms come first, then attached reagents, then the rest of the protocol")
    func ranksCurrentStepThenReagentsThenProtocol() {
        let (protocolModel, steps) = Self.rab10Protocol()
        let currentReagent = CachedReagent(serverID: 1, name: "Superdex 75 Increase", unit: "mL")
        let otherReagent = CachedReagent(serverID: 2, name: "Ni-agarose resin (50% slurry)", unit: "mL")
        let unrelated = CachedReagent(serverID: 3, name: "Unrelated Reagent", unit: "mL")
        let stepReagents = [
            CachedStepReagent(serverID: 1, stepClientID: steps[1].clientID, reagentClientID: currentReagent.clientID, quantity: 1, scalable: false, scalableFactor: 1),
            CachedStepReagent(serverID: 2, stepClientID: steps[0].clientID, reagentClientID: otherReagent.clientID, quantity: 1, scalable: false, scalableFactor: 1),
            CachedStepReagent(serverID: 3, stepClientID: UUID(), reagentClientID: unrelated.clientID, quantity: 1, scalable: false, scalableFactor: 1),
        ]

        let vocabulary = ProtocolTranscriptionContext.vocabulary(
            protocols: [protocolModel],
            stepReagents: stepReagents,
            reagents: [currentReagent, otherReagent, unrelated],
            currentStep: steps[1]
        )

        #expect(Array(vocabulary.prefix(4)) == ["Superdex 75", "monomeric", "Rab10", "Phos-tag"])
        let increase = try! #require(vocabulary.firstIndex(of: "Superdex 75 increase"))
        let resin = try! #require(vocabulary.firstIndex(of: "Ni-agarose resin"))
        let wash = try! #require(vocabulary.firstIndex(of: "Ni-Wash"))
        #expect(increase < resin)
        #expect(resin < wash)
        #expect(vocabulary.contains("His-Rab10"))
        #expect(!vocabulary.contains("Unrelated Reagent"))
        #expect(!vocabulary.contains("Expression and purification of Rab10 (1-181)"))
        #expect(!vocabulary.contains { $0.lowercased() == "buffer" || $0.lowercased() == "column" || $0.lowercased() == "wash" })
    }

    @Test("an explicit current step text is used instead of the stored step description")
    func usesRenderedCurrentStepText() {
        let (protocolModel, steps) = Self.rab10Protocol()
        let vocabulary = ProtocolTranscriptionContext.vocabulary(
            protocols: [protocolModel],
            stepReagents: [],
            reagents: [],
            currentStep: steps[0],
            currentStepText: "Add 50 µL IPTG to the BL21(DE3) culture."
        )
        #expect(Array(vocabulary.prefix(2)) == ["IPTG", "BL21(DE3)"])
    }

    @Test("empty input gives an empty vocabulary")
    func handlesEmptyInput() {
        #expect(ProtocolTranscriptionContext.vocabulary(protocols: [], stepReagents: [], reagents: []).isEmpty)
    }

    @Test("every term is at most four words and the list is capped")
    func capsTermLengthAndCount() {
        let words = (0..<300).map { "Zqx\($0)ab" }.joined(separator: " ")
        let terms = ProtocolTranscriptionContext.focusedTerms(
            currentStepText: words,
            reagentNames: ["A very long reagent name that keeps going (1 M)"],
            protocolTexts: []
        )
        #expect(terms.count == ProtocolTranscriptionContext.maxTerms)
        #expect(terms.allSatisfy { SpecialistTermExtractor.wordCount($0) <= SpecialistTermExtractor.maxTermWords })
    }

    @Test("protocol terms are ranked by frequency and prefer the lowercase spelling")
    func ranksProtocolTermsByFrequency() {
        let terms = ProtocolTranscriptionContext.focusedTerms(
            currentStepText: nil,
            reagentNames: [],
            protocolTexts: ["Thrombin cleavage first.", "Add kanamycin, then thrombin.", "Dialyse after thrombin cleavage."]
        )
        #expect(terms.first == "thrombin")
        #expect(terms.contains("kanamycin"))
        #expect(!terms.contains("Thrombin"))
    }
}

@Suite("SpecialistTermExtractor")
struct SpecialistTermExtractorTests {
    @Test("specialist tokens are kept and everyday words, units and numbers are dropped")
    func classifiesTokens() {
        for term in ["Rab10", "HiPrep", "IPTG", "Phos-tag", "Tris-HCl", "Ni-agarose", "unphosphorylated", "kanamycin", "sonicated", "lysate", "BL21(DE3)", "MST3"] {
            #expect(SpecialistTermExtractor.isSpecialist(term), "\(term) should be specialist")
        }
        for term in ["the", "Load", "overnight", "shaking", "purified", "buffer", "column", "mL", "µL", "pH", "rpm", "50", "1.2", "well-mixed", "washes"] {
            #expect(!SpecialistTermExtractor.isSpecialist(term), "\(term) should not be specialist")
        }
    }

    @Test("extracts terms from HTML and template text, keeping numbered product names together")
    func extractsTermsFromHTML() {
        let terms = SpecialistTermExtractor.terms(in: "<p>Load onto the <b>Source 15S</b> column, then {{reagent:12}} Superdex 75 (GE).</p>")
        #expect(terms == ["Source 15S", "Superdex 75"])
    }

    @Test("reagent names lose trailing bracketed concentrations but keep attached brackets")
    func cleansReagentNames() {
        #expect(SpecialistTermExtractor.cleanedReagentName("Tris-HCl (1 M, pH 8.0)") == "Tris-HCl")
        #expect(SpecialistTermExtractor.cleanedReagentName("pET28a-Rab10(1-181) plasmid") == "pET28a-Rab10(1-181) plasmid")
        #expect(SpecialistTermExtractor.cleanedReagentName("Source 15S Resin") == "Source 15S resin")
        #expect(SpecialistTermExtractor.cleanedReagentName("LB Broth Medium") == "LB broth medium")
    }

    @Test("a capitalised word followed by a quantity and unit is not treated as a product name")
    func ignoresQuantityPhrases() {
        #expect(SpecialistTermExtractor.terms(in: "Decant 12 L of culture into Superdex 75 tubes.") == ["Decant", "Superdex 75"])
    }
}

@Suite("TranscriptionHints")
struct TranscriptionHintsTests {
    @Test("Apple contextual strings are deduplicated case-insensitively and capped at 100")
    func appleStringsAreCapped() {
        let vocabulary = ["Rab10", "rab10"] + (0..<150).map { "term\($0)" }
        let strings = TranscriptionHints.appleContextualStrings(vocabulary)
        #expect(strings.count == 100)
        #expect(strings.first == "Rab10")
        #expect(strings.filter { $0.lowercased() == "rab10" }.count == 1)
    }

    @Test("Whisper glossary adds whole terms in rank order until the token budget is reached")
    func whisperGlossaryRespectsTokenBudget() {
        let encode: (String) -> [Int] = { prompt in Array(repeating: 1, count: prompt.split(separator: " ").count) }
        let tokens = WhisperKitMapping.budgetedGlossaryTokens(
            vocabulary: ["Rab10", "Superdex 75 Increase", "Phos-tag", "MST3"],
            maxTokens: 5,
            encode: encode
        )
        #expect(tokens.count == 5)
        #expect(encode("Glossary: Rab10, Phos-tag, MST3").count == 4)
        #expect(encode("Glossary: Rab10, Superdex 75 Increase, Phos-tag").count == 6)
        #expect(WhisperKitMapping.budgetedGlossaryTokens(vocabulary: [], encode: encode).isEmpty)
    }
}
