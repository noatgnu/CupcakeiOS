import CupcakeTranscription
import Foundation
import Testing

struct BenchNarrationGuardsTests {
    @Test
    func convertsBetweenUnitsOfTheSameKindOnly() throws {
        #expect(try #require(BenchUnitConverter.convert(450, from: "µL", to: "mL")) == 0.45)
        #expect(try #require(BenchUnitConverter.convert(0.5, from: "ml", to: "ul")) == 500)
        #expect(try #require(BenchUnitConverter.convert(2, from: "mg", to: "µg")) == 2000)
        #expect(BenchUnitConverter.convert(5, from: "units", to: "U") == 5)
        #expect(BenchUnitConverter.convert(5, from: "µg", to: "mL") == nil)
        #expect(BenchUnitConverter.convert(5, from: "mL", to: "bottle") == nil)
        #expect(BenchUnitConverter.convert(2, from: "Vial", to: "vial") == 2)
        #expect(BenchUnitConverter.convert(2, from: "", to: "") == nil)
        #expect(BenchUnitConverter.convert(5, from: "mM", to: "µM") == nil)
    }

    @Test
    func negatedTimerCommandsAreDroppedUnlessAlsoAffirmed() {
        let negated = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(timers: [BenchSLMTimerCall(action: "start")]),
            transcript: "Added the beads, don't start the timer yet"
        )
        #expect(negated.timers.isEmpty)

        let curly = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(timers: [BenchSLMTimerCall(action: "stop")]),
            transcript: "pH was 7.4, do not stop the timer"
        )
        #expect(curly.timers.isEmpty)

        let affirmedLater = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(timers: [BenchSLMTimerCall(action: "start")]),
            transcript: "Don't start the timer yet; then start the timer after mixing"
        )
        #expect(affirmedLater.timers.map(\.action) == ["start"])

        let negationAfterVerb = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(timers: [BenchSLMTimerCall(action: "start")]),
            transcript: "Used 5 mL of PBS, starting 10 minute incubation, not on ice"
        )
        #expect(negationAfterVerb.timers.count == 1)

        let fallback = BenchSLMNarrationExtractor.extractFallback(transcript: "Used 5 mL of PBS, don't start the timer")
        #expect(fallback.timers.isEmpty)
    }

    @Test
    func spokenTimerDurationIsKept() {
        let fallback = BenchSLMNarrationExtractor.extractFallback(
            transcript: "Used 450 microliters of lysis buffer, starting 15 minute incubation on ice"
        )
        #expect(fallback.timers.first?.durationSeconds == 900)

        let fromModel = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(timers: [BenchSLMTimerCall(action: "start")]),
            transcript: "Mixed gently, incubating for two hours at room temperature"
        )
        #expect(fromModel.timers.first?.durationSeconds == 7200)

        let noDuration = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(timers: [BenchSLMTimerCall(action: "start")]),
            transcript: "Mixed gently, start the timer"
        )
        #expect(noDuration.timers.first?.durationSeconds == nil)
        #expect(BenchNarrationGuards.durationSeconds(in: "spun for 30 seconds") == 30)
        #expect(BenchNarrationGuards.durationSeconds(in: "added 5 mL of PBS") == nil)
    }

    @Test
    func addOnlyRestocksWhenTheNarrationSaysSo() {
        let added = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(reagentActions: [BenchSLMReagentActionCall(reagentQuery: "PBS", quantity: 5, unit: "mL", actionType: "add")]),
            transcript: "Added 5 mL of PBS to the lysate, pH 7.4"
        )
        #expect(added.reagentActions.first?.actionType == "reserve")

        let restocked = BenchNarrationGuards.apply(
            to: BenchSLMToolProposal(reagentActions: [BenchSLMReagentActionCall(reagentQuery: "PBS", quantity: 500, unit: "mL", actionType: "add")]),
            transcript: "Restocked 500 mL of PBS, new bottle on the shelf"
        )
        #expect(restocked.reagentActions.first?.actionType == "add")
    }

    @Test
    func timerDurationSurvivesJSONRoundTrip() throws {
        let decoded = try BenchSLMProposalCodec.decodeJSON(#"{"timers":[{"action":"start","label":"on ice","duration_seconds":600}]}"#)
        #expect(decoded.timers.first?.durationSeconds == 600)
        let stopWithDuration = try BenchSLMProposalCodec.decodeJSON(#"{"timers":[{"action":"stop","duration_seconds":600}]}"#)
        #expect(stopWithDuration.timers.first?.durationSeconds == nil)
    }
}
