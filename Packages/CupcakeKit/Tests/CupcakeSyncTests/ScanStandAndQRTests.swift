import CupcakeModels
import Foundation
import Testing

@Suite
struct ScanStandAndQRTests {
    @Test
    func debouncerEnforcesCooldownPerPayloadAndAllowsDistinctPayloads() {
        var debouncer = CupcakeScanDebouncer(cooldownInterval: 2.5)
        let t0 = Date(timeIntervalSince1970: 1_000)

        #expect(debouncer.acceptIfReady("  BC-001  ", now: t0) == "BC-001")
        #expect(debouncer.acceptIfReady("BC-001", now: t0.addingTimeInterval(1.0)) == nil)
        #expect(debouncer.acceptIfReady("BC-001", now: t0.addingTimeInterval(2.49)) == nil)

        #expect(debouncer.acceptIfReady("BC-002", now: t0.addingTimeInterval(1.2)) == "BC-002")
        #expect(debouncer.acceptIfReady("BC-002", now: t0.addingTimeInterval(2.0)) == nil)

        #expect(debouncer.acceptIfReady("BC-001", now: t0.addingTimeInterval(2.5)) == "BC-001")

        debouncer.reset()
        #expect(debouncer.acceptIfReady("BC-001", now: t0.addingTimeInterval(2.6)) == "BC-001")
    }

    @Test
    func debouncerRejectsEmptyOrWhitespacePayloads() {
        var debouncer = CupcakeScanDebouncer()
        #expect(debouncer.acceptIfReady("") == nil)
        #expect(debouncer.acceptIfReady("   \n\t ") == nil)
    }

    @Test
    func benchScanSuggestionMatchesActiveStepAndSubtractsAlreadyReserved() {
        let stepReagents = [
            BenchStepReagentInput(
                stepReagentServerID: 501,
                reagentServerID: 42,
                reagentName: "Trypsin Gold",
                requiredQuantity: 25.0,
                unit: "ug"
            ),
            BenchStepReagentInput(
                stepReagentServerID: 502,
                reagentServerID: 43,
                reagentName: "DTT",
                requiredQuantity: 10.0,
                unit: "uL"
            ),
        ]

        let fullSuggestion = BenchScanSuggestionCalculator.suggest(
            storedReagentServerID: 42,
            storedReagentName: "Trypsin Gold",
            storedReagentUnit: "ug",
            stepReagents: stepReagents
        )
        #expect(fullSuggestion.matchesActiveStep)
        #expect(fullSuggestion.matchedStepReagentServerID == 501)
        #expect(fullSuggestion.quantity == 25.0)
        #expect(fullSuggestion.unit == "ug")

        let partialSuggestion = BenchScanSuggestionCalculator.suggest(
            storedReagentServerID: 42,
            storedReagentName: "Trypsin Gold",
            storedReagentUnit: "ug",
            stepReagents: stepReagents,
            alreadyReservedForStepReagentID: [501: 10.0]
        )
        #expect(partialSuggestion.matchesActiveStep)
        #expect(partialSuggestion.quantity == 15.0)
        #expect(partialSuggestion.alreadyReserved == 10.0)

        let nameMatchSuggestion = BenchScanSuggestionCalculator.suggest(
            storedReagentServerID: nil,
            storedReagentName: "dtt",
            storedReagentUnit: "uL",
            stepReagents: stepReagents
        )
        #expect(nameMatchSuggestion.matchesActiveStep)
        #expect(nameMatchSuggestion.matchedStepReagentServerID == 502)
        #expect(nameMatchSuggestion.quantity == 10.0)

        let unmatchedSuggestion = BenchScanSuggestionCalculator.suggest(
            storedReagentServerID: 99,
            storedReagentName: "Acetone",
            storedReagentUnit: "mL",
            stepReagents: stepReagents
        )
        #expect(!unmatchedSuggestion.matchesActiveStep)
        #expect(unmatchedSuggestion.matchedStepReagentServerID == nil)
        #expect(unmatchedSuggestion.quantity == 1.0)
        #expect(unmatchedSuggestion.unit == "mL")
    }

    @Test
    func qrLabelSpecsRoundTripThroughPayloadParser() {
        let deck = CupcakeQRLabelSpec.benchActionDeck()
        #expect(deck.count == CupcakeBenchAction.allCases.count)
        for (spec, action) in zip(deck, CupcakeBenchAction.allCases) {
            #expect(spec.badge == "BENCH ACTION")
            #expect(CupcakeScanPayloadParser.parse(spec.payload) == .benchAction(action))
        }

        let reagentWeb = CupcakeQRLabelSpec.forStoredReagent(
            name: "Trypsin Gold",
            serverID: 77,
            storageObjectServerID: 12,
            storageLocationName: "Freezer -80C",
            barcode: "TRY-77",
            quantitySummary: "80 ug",
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .webShareURL
        )
        #expect(reagentWeb.payload == "https://lab.example.org/storage/12?reagentId=77")
        #expect(CupcakeScanPayloadParser.parse(reagentWeb.payload) == .storedReagent(serverID: 77, storageObjectServerID: 12))

        let reagentOffline = CupcakeQRLabelSpec.forStoredReagent(
            name: "Trypsin Gold",
            serverID: 77,
            storageObjectServerID: 12,
            storageLocationName: "Freezer -80C",
            barcode: "TRY-77",
            quantitySummary: "80 ug",
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .offlineCupcakeURI
        )
        #expect(reagentOffline.payload == "cupcake://reagent/77?storage=12")
        #expect(CupcakeScanPayloadParser.parse(reagentOffline.payload) == .storedReagent(serverID: 77, storageObjectServerID: 12))

        let storageWeb = CupcakeQRLabelSpec.forStorageLocation(
            name: "Shelf A",
            objectType: "shelf",
            serverID: 19,
            breadcrumb: "Freezer -80C > Shelf A",
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .webShareURL
        )
        #expect(CupcakeScanPayloadParser.parse(storageWeb.payload) == .storageObject(serverID: 19))

        let storageOffline = CupcakeQRLabelSpec.forStorageLocation(
            name: "Shelf A",
            objectType: "shelf",
            serverID: 19,
            breadcrumb: "Freezer -80C > Shelf A",
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .offlineCupcakeURI
        )
        #expect(storageOffline.payload == "cupcake://storage/19")
        #expect(CupcakeScanPayloadParser.parse(storageOffline.payload) == .storageObject(serverID: 19))

        let instrumentWeb = CupcakeQRLabelSpec.forInstrument(
            name: "Orbitrap Exploris 480",
            serverID: 5,
            descriptionText: "MS Lab 2",
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .webShareURL
        )
        #expect(CupcakeScanPayloadParser.parse(instrumentWeb.payload) == .instrument(serverID: 5))

        let instrumentOffline = CupcakeQRLabelSpec.forInstrument(
            name: "Orbitrap Exploris 480",
            serverID: 5,
            descriptionText: "MS Lab 2",
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .offlineCupcakeURI
        )
        #expect(instrumentOffline.payload == "cupcake://instrument/5")
        #expect(CupcakeScanPayloadParser.parse(instrumentOffline.payload) == .instrument(serverID: 5))
    }
}
