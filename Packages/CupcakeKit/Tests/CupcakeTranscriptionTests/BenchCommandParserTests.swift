import Foundation
import Testing

@testable import CupcakeTranscription

@Suite("BenchCommandParser and BenchEntityResolver")
struct BenchCommandParserTests {
    @Test("Parses safety commands")
    func parsesSafetyCommands() {
        #expect(BenchCommandParser.parse("Confirm") == .confirm)
        #expect(BenchCommandParser.parse("yes confirm.") == .confirm)
        #expect(BenchCommandParser.parse("approve") == .confirm)
        #expect(BenchCommandParser.parse("Cancel!") == .cancel)
        #expect(BenchCommandParser.parse("never mind") == .cancel)
        #expect(BenchCommandParser.parse("abort") == .cancel)
        #expect(BenchCommandParser.parse("Undo last") == .undoLast)
        #expect(BenchCommandParser.parse("undo") == .undoLast)
    }

    @Test("Parses navigation and readback commands")
    func parsesNavigationCommands() {
        #expect(BenchCommandParser.parse("Next step") == .nextStep)
        #expect(BenchCommandParser.parse("next.") == .nextStep)
        #expect(BenchCommandParser.parse("Advance step") == .nextStep)
        #expect(BenchCommandParser.parse("Previous step") == .previousStep)
        #expect(BenchCommandParser.parse("go back") == .previousStep)
        #expect(BenchCommandParser.parse("Go to step 4") == .goToStep(4))
        #expect(BenchCommandParser.parse("jump to step three") == .goToStep(3))
        #expect(BenchCommandParser.parse("step 12") == .goToStep(12))
        #expect(BenchCommandParser.parse("Read step") == .readStep)
        #expect(BenchCommandParser.parse("Read instructions") == .readStep)
        #expect(BenchCommandParser.parse("Read reagents") == .readReagents)
        #expect(BenchCommandParser.parse("what reagents") == .readReagents)
    }

    @Test("Parses preset step timer commands without custom durations")
    func parsesTimerCommands() {
        #expect(BenchCommandParser.parse("Start timer") == .startTimer)
        #expect(BenchCommandParser.parse("start step timer") == .startTimer)
        #expect(BenchCommandParser.parse("resume the timer") == .startTimer)
        #expect(BenchCommandParser.parse("Stop timer") == .stopTimer)
        #expect(BenchCommandParser.parse("Pause timer") == .stopTimer)
        #expect(BenchCommandParser.parse("Reset timer") == .resetTimer)
        #expect(BenchCommandParser.parse("Set 15 minute timer") == .unknown(transcript: "Set 15 minute timer"))
    }

    @Test("Parses media, note, and variation commands")
    func parsesMediaAndAnnotationCommands() {
        #expect(BenchCommandParser.parse("Take photo") == .takePhoto)
        #expect(BenchCommandParser.parse("take a picture") == .takePhoto)
        #expect(BenchCommandParser.parse("Record audio") == .recordAudio)
        #expect(BenchCommandParser.parse("voice memo") == .recordAudio)
        #expect(BenchCommandParser.parse("Read balance") == .readDisplay(kind: "balance"))
        #expect(BenchCommandParser.parse("Read pH") == .readDisplay(kind: "ph"))
        #expect(BenchCommandParser.parse("Read temperature") == .readDisplay(kind: "temperature"))
        #expect(BenchCommandParser.parse("Read display") == .readDisplay(kind: nil))
        #expect(BenchCommandParser.parse("Start OCR stream") == .openOCRStream(kind: nil))
        #expect(BenchCommandParser.parse("Record pH") == .openOCRStream(kind: "ph"))
        #expect(BenchCommandParser.parse("Note: pellets lysed cleanly on ice.") == .addNote(text: "pellets lysed cleanly on ice"))
        #expect(BenchCommandParser.parse("Add note supernatant was clear") == .addNote(text: "supernatant was clear"))
        #expect(BenchCommandParser.parse("Log note: pH measured 7.42") == .addNote(text: "pH measured 7.42"))
        #expect(BenchCommandParser.parse("Variation: incubated 25 minutes instead of 20") == .addVariation(text: "incubated 25 minutes instead of 20"))
        #expect(BenchCommandParser.parse("Deviation: used 250 uL RIPA buffer") == .addVariation(text: "used 250 uL RIPA buffer"))
    }

    @Test("Parses reagent deduction commands across SI units")
    func parsesReagentDeductions() {
        #expect(
            BenchCommandParser.parse("Used 20 micrograms of Trypsin Gold") ==
                .deductReagent(quantity: 20, unit: "µg", reagentQuery: "Trypsin Gold")
        )
        #expect(
            BenchCommandParser.parse("Deduct 200 microliters of RIPA buffer") ==
                .deductReagent(quantity: 200, unit: "µL", reagentQuery: "RIPA buffer")
        )
        #expect(
            BenchCommandParser.parse("Reserve 5 mL acetonitrile") ==
                .deductReagent(quantity: 5, unit: "mL", reagentQuery: "acetonitrile")
        )
        #expect(
            BenchCommandParser.parse("took 1.5 mg DTT") ==
                .deductReagent(quantity: 1.5, unit: "mg", reagentQuery: "DTT")
        )
        #expect(
            BenchCommandParser.parse("use ten ul formic acid") ==
                .deductReagent(quantity: 10, unit: "µL", reagentQuery: "formic acid")
        )
    }

    @Test("Parses SDRF metadata edits")
    func parsesMetadataEdits() {
        #expect(
            BenchCommandParser.parse("Set instrument to Orbitrap Velos") ==
                .setMetadata(columnQuery: "instrument", valueQuery: "Orbitrap Velos")
        )
        #expect(
            BenchCommandParser.parse("Update tool metadata to SDRF tool version") ==
                .setMetadata(columnQuery: "tool metadata", valueQuery: "SDRF tool version")
        )
        #expect(
            BenchCommandParser.parse("Set metadata organism to Homo sapiens") ==
                .setMetadata(columnQuery: "organism", valueQuery: "Homo sapiens")
        )
    }

    @Test("Parses molarity calculator commands")
    func parsesMolarityCommands() {
        #expect(
            BenchCommandParser.parse("Molarity 50 millimolar Tris in 100 milliliters") ==
                .calculateMolarity(concentration: 50, concentrationUnit: "mM", volume: 100, volumeUnit: "mL", reagentQuery: "Tris")
        )
        #expect(
            BenchCommandParser.parse("Calculate molarity 10 mM DTT in 5 mL") ==
                .calculateMolarity(concentration: 10, concentrationUnit: "mM", volume: 5, volumeUnit: "mL", reagentQuery: "DTT")
        )
        #expect(
            BenchCommandParser.parse("Molarity 100 uM in 500 uL of EDTA") ==
                .calculateMolarity(concentration: 100, concentrationUnit: "µM", volume: 500, volumeUnit: "µL", reagentQuery: "EDTA")
        )
    }

    @Test("Marks mutating commands as requiring confirmation and unknown utterances safely")
    func confirmationPolicyAndUnknowns() {
        #expect(BenchCommand.nextStep.requiresConfirmation == false)
        #expect(BenchCommand.startTimer.requiresConfirmation == false)
        #expect(BenchCommand.resetTimer.requiresConfirmation == true)
        #expect(BenchCommand.toggleStepComplete(completed: true).requiresConfirmation == false)
        #expect(BenchCommand.markReagentDone(reagentQuery: nil).requiresConfirmation == false)
        #expect(BenchCommand.toggleFocusMode(enabled: true).requiresConfirmation == false)
        #expect(BenchCommand.deductReagent(quantity: 20, unit: "µg", reagentQuery: "Trypsin").requiresConfirmation == true)
        #expect(BenchCommand.setMetadata(columnQuery: "instrument", valueQuery: "Velos").requiresConfirmation == true)
        #expect(BenchCommand.addVariation(text: "25 min").requiresConfirmation == true)
        #expect(BenchCommandParser.parse("hello bench") == .unknown(transcript: "hello bench"))
        #expect(BenchCommandParser.parse("   ") == .unknown(transcript: ""))
    }

    @Test("Parses checklist and Focus Mode commands")
    func parsesChecklistAndFocusCommands() {
        #expect(BenchCommandParser.parse("Check off step") == .toggleStepComplete(completed: true))
        #expect(BenchCommandParser.parse("Mark step done") == .toggleStepComplete(completed: true))
        #expect(BenchCommandParser.parse("Uncheck step") == .toggleStepComplete(completed: false))
        #expect(BenchCommandParser.parse("Mark step not done") == .toggleStepComplete(completed: false))
        #expect(BenchCommandParser.parse("Toggle step") == .toggleStepComplete(completed: nil))
        #expect(BenchCommandParser.parse("Mark reagent done") == .markReagentDone(reagentQuery: nil))
        #expect(BenchCommandParser.parse("Check off reagent") == .markReagentDone(reagentQuery: nil))
        #expect(BenchCommandParser.parse("Mark LB Broth done") == .markReagentDone(reagentQuery: "LB Broth"))
        #expect(BenchCommandParser.parse("Check off Kanamycin") == .markReagentDone(reagentQuery: "Kanamycin"))
        #expect(BenchCommandParser.parse("Focus mode") == .toggleFocusMode(enabled: nil))
        #expect(BenchCommandParser.parse("Enter focus mode") == .toggleFocusMode(enabled: true))
        #expect(BenchCommandParser.parse("Exit focus mode") == .toggleFocusMode(enabled: false))
        #expect(BenchCommandParser.parse("Leave focus mode") == .toggleFocusMode(enabled: false))
        #expect(BenchCommandParser.parse("check step 3 done") == .unknown(transcript: "check step 3 done"))
        #expect(BenchCommandParser.parse("mark step 2 complete") == .unknown(transcript: "mark step 2 complete"))
        #expect(BenchCommandParser.parse("check off step 1") == .unknown(transcript: "check off step 1"))
    }

    @Test("Parses BLE sensor connect and log reading commands")
    func parsesBLESensorCommands() {
        #expect(BenchCommandParser.parse("Connect sensor") == .connectSensor(kind: nil))
        #expect(BenchCommandParser.parse("Connect balance") == .connectSensor(kind: "balance"))
        #expect(BenchCommandParser.parse("Pair pH meter") == .connectSensor(kind: "ph meter"))
        #expect(BenchCommandParser.parse("Log sensor reading") == .logSensorReading)
        #expect(BenchCommandParser.parse("Save sensor reading") == .logSensorReading)
    }

    @Test("Resolves fuzzy reagents, SDRF columns, favourites, ontology terms, and molarity mass")
    func resolvesEntitiesAndMolarity() {
        let trypsinID = UUID()
        let riaID = UUID()
        let reagents = [
            BenchReagentCandidate(clientID: trypsinID, name: "Trypsin Gold (MS Grade)", molecularWeight: 23300, currentQuantity: 80, unit: "µg"),
            BenchReagentCandidate(clientID: riaID, name: "RIPA Lysis Buffer", molecularWeight: nil, currentQuantity: 50, unit: "mL"),
        ]
        #expect(BenchEntityResolver.bestReagentMatch(query: "Trypsin Gold", candidates: reagents)?.clientID == trypsinID)
        #expect(BenchEntityResolver.bestReagentMatch(query: "trypsin", candidates: reagents)?.clientID == trypsinID)
        #expect(BenchEntityResolver.bestReagentMatch(query: "completely unrelated chemical", candidates: reagents) == nil)

        let columns = [
            BenchMetadataColumnCandidate(serverID: 1, name: "comment[instrument]", displayName: "comment[instrument]", ontologyType: "ms_unique_vocabularies"),
            BenchMetadataColumnCandidate(serverID: 2, name: "comment[tool metadata]", displayName: "comment[tool metadata]", ontologyType: nil),
        ]
        #expect(BenchEntityResolver.bestColumnMatch(query: "instrument", candidates: columns)?.serverID == 1)
        #expect(BenchEntityResolver.bestColumnMatch(query: "tool metadata", candidates: columns)?.serverID == 2)

        let favourites = [
            BenchFavouriteCandidate(columnName: "comment[tool metadata]", value: "lesSDRF v0.1.0", displayValue: "SDRF tool version"),
        ]
        let ontology = [
            BenchOntologyCandidate(displayName: "LTQ Orbitrap Velos", formattedValue: "NT=LTQ Orbitrap Velos;AC=MS:1001742"),
        ]

        let favHit = BenchEntityResolver.resolveMetadataValue(
            query: "SDRF tool version",
            columnName: "comment[tool metadata]",
            favourites: favourites,
            ontologyCandidates: []
        )
        #expect(favHit.value == "lesSDRF v0.1.0")
        #expect(favHit.sourceLabel == "favourite")

        let ontoHit = BenchEntityResolver.resolveMetadataValue(
            query: "Orbitrap Velos",
            columnName: "comment[instrument]",
            favourites: favourites,
            ontologyCandidates: ontology
        )
        #expect(ontoHit.value == "NT=LTQ Orbitrap Velos;AC=MS:1001742")
        #expect(ontoHit.sourceLabel == "ontology")

        let molarity = BenchEntityResolver.calculateMolarityMass(
            concentration: 50,
            concentrationUnit: "mM",
            volume: 100,
            volumeUnit: "mL",
            molecularWeight: 121.14,
            reagentName: "Tris"
        )
        #expect(molarity != nil)
        #expect(molarity?.displayUnit == "mg")
        #expect(abs((molarity?.displayValue ?? 0) - 605.7) < 0.1)
        #expect(molarity?.spokenSummary.contains("Tris") == true)
    }

    @Test("Builds deduplicated contextual vocabulary with static bench commands")
    func buildsContextualVocabulary() {
        let vocab = BenchContextualVocabulary.build(
            protocolTerms: ["HEp-3 Cell Lysis", "Trypsin Gold"],
            storedReagentNames: ["Trypsin Gold", "RIPA Buffer"],
            favouriteDisplayNames: ["SDRF tool version"]
        )
        #expect(vocab.contains("Next step"))
        #expect(vocab.contains("Check off step"))
        #expect(vocab.contains("Mark reagent done"))
        #expect(vocab.contains("Focus mode"))
        #expect(vocab.contains("HEp-3 Cell Lysis"))
        #expect(vocab.contains("SDRF tool version"))
        #expect(vocab.filter { $0.lowercased() == "trypsin gold" }.count == 1)
    }

    @Test("Contextual vocabulary keeps every command and fills the rest of the 100 slots with protocol terms first")
    func contextualVocabularyIsCapped() {
        let protocolTerms = (0..<200).map { "Protocol\($0)" }
        let vocab = BenchContextualVocabulary.build(
            protocolTerms: protocolTerms,
            storedReagentNames: ["Stored reagent"],
            favouriteDisplayNames: []
        )
        #expect(vocab.count == 100)
        #expect(BenchContextualVocabulary.staticCommandTerms.allSatisfy(vocab.contains))
        #expect(vocab.contains("Protocol0"))
        #expect(!vocab.contains("Stored reagent"))
    }
}
