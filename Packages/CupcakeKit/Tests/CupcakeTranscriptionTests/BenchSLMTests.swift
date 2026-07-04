import CupcakeTranscription
import Foundation
import Testing

struct BenchSLMTests {
    @Test
    func detectsCompoundMultiEntityNarration() {
        let compound = "Used 450 microliters of lysis buffer instead of 500, pH was 7.42, starting 15 minute incubation on ice."
        #expect(BenchSLMNarrationExtractor.looksLikeCompoundNarration(compound) == true)

        #expect(BenchSLMNarrationExtractor.looksLikeCompoundNarration("Used 500 uL of Tris instead of 250 uL") == true)
        #expect(BenchSLMNarrationExtractor.looksLikeCompoundNarration("Start timer") == false)
        #expect(BenchSLMNarrationExtractor.looksLikeCompoundNarration("Used 500 uL of lysis buffer") == false)
        #expect(BenchSLMNarrationExtractor.looksLikeCompoundNarration("Note: sample looked clear, kept on ice") == false)
    }

    @Test
    func extractsReagentVariationNoteAndTimerFromReferenceNarration() {
        let narration = "Used 450 microliters of lysis buffer instead of 500, pH was 7.42, starting 15 minute incubation on ice."
        let proposal = BenchSLMNarrationExtractor.extractFallback(transcript: narration)

        #expect(proposal.reagentActions.count == 1)
        #expect(proposal.reagentActions[0].reagentQuery == "lysis buffer")
        #expect(proposal.reagentActions[0].quantity == 450)
        #expect(proposal.reagentActions[0].unit == "µL")
        #expect(proposal.reagentActions[0].actionType == "reserve")

        #expect(proposal.variations.count == 1)
        #expect(proposal.variations[0].text.lowercased().contains("instead of 500"))

        #expect(proposal.notes.contains { $0.text.lowercased().contains("ph was 7.42") })
        #expect(proposal.timers.count == 1)
        #expect(proposal.timers[0].action == "start")
        #expect(proposal.timers[0].label?.lowercased().contains("incubation on ice") == true)
    }

    @Test
    func decodesAndSanitizesStrictJSONWithMarkdownFences() throws {
        let raw = """
        Here is the structured proposal:
        ```json
        {
          "reagent_actions": [
            {"reagent_query": "Lysis Buffer", "quantity": 450, "unit": "µL", "action_type": "reserve"},
            {"reagent_query": "Invalid", "quantity": -5, "unit": "mL", "action_type": "reserve"}
          ],
          "variations": [{"text": "Used 450 uL instead of 500 uL"}, {"text": "   "}],
          "notes": [{"text": "pH was 7.42"}],
          "timers": [
            {"action": "START", "label": "incubation on ice"},
            {"action": "bogus", "label": null}
          ],
          "metadata_updates": [
            {"column_query": "organism", "value_query": "Homo sapiens"}
          ]
        }
        ```
        """
        let proposal = try BenchSLMProposalCodec.decodeJSON(raw)

        #expect(proposal.reagentActions.count == 1)
        #expect(proposal.reagentActions[0].reagentQuery == "Lysis Buffer")
        #expect(proposal.variations.count == 1)
        #expect(proposal.notes.count == 1)
        #expect(proposal.timers.count == 1)
        #expect(proposal.timers[0].action == "start")
        #expect(proposal.timers[0].label == "incubation on ice")
        #expect(proposal.metadataUpdates.count == 1)
        #expect(proposal.metadataUpdates[0].columnQuery == "organism")
        #expect(proposal.metadataUpdates[0].valueQuery == "Homo sapiens")
    }

    @Test
    func buildsContextGroundedPromptAndRoundTripsJSON() throws {
        let context = BenchSLMContext(
            stepDescription: "Lyse cells on ice for 15 minutes.",
            stepReagentNames: ["Lysis Buffer", "Protease Inhibitor"],
            cachedStoredReagentNames: ["Lysis Buffer", "PBS"],
            editableMetadataColumns: ["organism", "instrument"]
        )
        let prompt = BenchSLMProposalCodec.buildUserPrompt(
            transcript: "Used 450 uL lysis buffer, pH 7.42",
            context: context
        )
        #expect(prompt.contains("Lysis Buffer"))
        #expect(prompt.contains("organism"))
        #expect(prompt.contains("Used 450 uL lysis buffer, pH 7.42"))

        let proposal = BenchSLMToolProposal(
            reagentActions: [BenchSLMReagentActionCall(reagentQuery: "Lysis Buffer", quantity: 450, unit: "µL")],
            notes: [BenchSLMNoteCall(text: "pH 7.42")]
        )
        let encoded = BenchSLMProposalCodec.encodeJSON(proposal)
        let decoded = try BenchSLMProposalCodec.decodeJSON(encoded)
        #expect(decoded == proposal)
    }

    @Test
    func engineParseNarrationReturnsValidProposal() async {
        let context = BenchSLMContext(
            stepReagentNames: ["Lysis Buffer"],
            cachedStoredReagentNames: ["Lysis Buffer"]
        )
        let result = await BenchSLMEngine.parseNarration(
            transcript: "Used 450 microliters of lysis buffer instead of 500, pH was 7.42, starting 15 minute incubation on ice.",
            context: context
        )
        #expect(!result.proposal.isEmpty)
        #expect(!result.engineLabel.isEmpty)
        #expect(result.rawJSON.hasPrefix("{"))
    }
}
