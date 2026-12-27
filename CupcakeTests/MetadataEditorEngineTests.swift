import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct MetadataEditorEngineTests {
    @Test func enforcesLockedReadonlyHiddenAndStaffOnlyRules() {
        #expect(MetadataEditorEngine.canEditCell(
            tableCanEdit: true, tableIsLocked: false, contextEditable: true,
            readonly: false, hidden: false, staffOnly: false, canEditStaffOnlyColumns: false
        ) == true)
        #expect(MetadataEditorEngine.canEditCell(
            tableCanEdit: true, tableIsLocked: true, contextEditable: true,
            readonly: false, hidden: false, staffOnly: false, canEditStaffOnlyColumns: true
        ) == false)
        #expect(MetadataEditorEngine.canEditCell(
            tableCanEdit: true, tableIsLocked: false, contextEditable: true,
            readonly: true, hidden: false, staffOnly: false, canEditStaffOnlyColumns: true
        ) == false)
        #expect(MetadataEditorEngine.canEditCell(
            tableCanEdit: true, tableIsLocked: false, contextEditable: true,
            readonly: false, hidden: true, staffOnly: false, canEditStaffOnlyColumns: true
        ) == false)
        #expect(MetadataEditorEngine.canEditCell(
            tableCanEdit: true, tableIsLocked: false, contextEditable: true,
            readonly: false, hidden: false, staffOnly: true, canEditStaffOnlyColumns: false
        ) == false)
        #expect(MetadataEditorEngine.canEditCell(
            tableCanEdit: true, tableIsLocked: false, contextEditable: true,
            readonly: false, hidden: false, staffOnly: true, canEditStaffOnlyColumns: true
        ) == true)
    }

    @Test func validatesSelectNumberWithUnitPatternSemverAccessionAndOntology() {
        let selectRules = MetadataEditorColumnRules(
            ontologyType: nil, ontologyOptions: [], inputType: "select", units: [],
            possibleDefaultValues: ["male", "female"], validators: [],
            customPattern: nil, customAccessionFormat: nil, customSpecialValues: []
        )
        #expect(MetadataEditorEngine.validateValue("female", rules: selectRules) == nil)
        #expect(MetadataEditorEngine.validateValue("not applicable", rules: selectRules) == nil)
        #expect(MetadataEditorEngine.validateValue("other", rules: selectRules) != nil)

        let unitRules = MetadataEditorColumnRules(
            ontologyType: nil, ontologyOptions: [], inputType: "number_with_unit", units: ["mg", "ug"],
            possibleDefaultValues: [], validators: [],
            customPattern: nil, customAccessionFormat: nil, customSpecialValues: []
        )
        #expect(MetadataEditorEngine.validateValue("10 mg", rules: unitRules) == nil)
        #expect(MetadataEditorEngine.validateValue("2.5ug", rules: unitRules) == nil)
        #expect(MetadataEditorEngine.validateValue("10 kg", rules: unitRules) != nil)
        #expect(MetadataEditorEngine.validateValue("abc", rules: unitRules) != nil)

        let patternRules = MetadataEditorColumnRules(
            ontologyType: nil, ontologyOptions: [], inputType: "pattern", units: [],
            possibleDefaultValues: [], validators: [],
            customPattern: #"^S-\d{3}$"#, customAccessionFormat: nil, customSpecialValues: []
        )
        #expect(MetadataEditorEngine.validateValue("S-001", rules: patternRules) == nil)
        #expect(MetadataEditorEngine.validateValue("BAD", rules: patternRules) != nil)

        let semverRules = MetadataEditorColumnRules(
            ontologyType: nil, ontologyOptions: [], inputType: "semver", units: [],
            possibleDefaultValues: [], validators: [],
            customPattern: nil, customAccessionFormat: nil, customSpecialValues: []
        )
        #expect(MetadataEditorEngine.validateValue("1.2.3", rules: semverRules) == nil)
        #expect(MetadataEditorEngine.validateValue("v1", rules: semverRules) != nil)

        let ontologyRules = MetadataEditorColumnRules(
            ontologyType: "species", ontologyOptions: ["species"], inputType: "ontology", units: [],
            possibleDefaultValues: [], validators: [],
            customPattern: nil, customAccessionFormat: nil, customSpecialValues: []
        )
        #expect(MetadataEditorEngine.validateValue("Homo sapiens", rules: ontologyRules) { term, _ in
            term == "Homo sapiens"
        } == nil)
        #expect(MetadataEditorEngine.validateValue("Unknown", rules: ontologyRules) { term, _ in
            term == "Homo sapiens"
        } != nil)
    }

    @Test func buildsValueGroupsAndCollapsesAllUniqueColumns() {
        let groupedColumn = CachedMetadataColumn(
            serverID: 1,
            metadataTableServerID: 10,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            mandatory: true,
            modifiers: [MetadataColumnModifier(samples: "25-48", value: "Mus musculus")]
        )
        let summary = MetadataEditorEngine.buildGroups(
            column: groupedColumn,
            sampleCount: 48,
            canEdit: true,
            isPendingSync: false,
            hasSyncConflict: false,
            rules: MetadataEditorColumnRules.from(column: groupedColumn)
        )
        #expect(summary.isCollapsedUniquePerSample == false)
        #expect(summary.groups.count == 2)
        #expect(summary.groups[0].summaryLine == "Homo sapiens, samples 1 to 24")
        #expect(summary.groups[1].summaryLine == "Mus musculus, samples 25 to 48")

        let uniqueColumn = CachedMetadataColumn(
            serverID: 2,
            metadataTableServerID: 10,
            name: "source name",
            type: "special",
            columnPosition: 1,
            value: nil,
            modifiers: [
                MetadataColumnModifier(samples: "1", value: "S1"),
                MetadataColumnModifier(samples: "2", value: "S2"),
                MetadataColumnModifier(samples: "3", value: "S3")
            ]
        )
        let uniqueSummary = MetadataEditorEngine.buildGroups(
            column: uniqueColumn,
            sampleCount: 3,
            canEdit: true,
            isPendingSync: false,
            hasSyncConflict: false,
            rules: MetadataEditorColumnRules.from(column: uniqueColumn)
        )
        #expect(uniqueSummary.isCollapsedUniquePerSample == true)
        #expect(uniqueSummary.collapsedLabel == "3 different values")
    }

    @Test func flagsRequiredEmptyInvalidAndSyncConflictInNeedsAttentionAndAccessibilitySummary() {
        let column = CachedMetadataColumn(
            serverID: 5,
            metadataTableServerID: 10,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: nil,
            mandatory: true,
            modifiers: [MetadataColumnModifier(samples: "1-2", value: "Homo sapiens")]
        )
        let summary = MetadataEditorEngine.buildGroups(
            column: column,
            sampleCount: 4,
            canEdit: true,
            isPendingSync: false,
            hasSyncConflict: false,
            rules: MetadataEditorColumnRules.from(column: column)
        )
        #expect(summary.needsAttention == true)
        #expect(summary.filledCount == 2)
        #expect(summary.emptyRequiredCount == 2)
        #expect(summary.accessibilitySummary(columnTitle: "Organism", sampleCount: 4) == "Organism: 4 samples, 2 filled, 2 required empty")

        let conflictEval = MetadataEditorEngine.evaluateCell(
            value: "Homo sapiens",
            mandatory: false,
            hidden: false,
            canEdit: true,
            isPendingSync: false,
            hasSyncConflict: true,
            rules: MetadataEditorColumnRules.from(column: column)
        )
        #expect(conflictEval.state == .syncConflict)
        #expect(conflictEval.needsAttention == true)
    }

    @Test func validatesRealTemplateAccessionSemverAndSpecialValues() {
        func rules(_ validatorsJSON: String, input: String?, custom: [String] = []) -> MetadataEditorColumnRules {
            MetadataEditorColumnRules(
                ontologyType: nil, ontologyOptions: [], inputType: input, units: [],
                possibleDefaultValues: [], validators: MetadataEditorColumnRules.parseValidators(json: validatorsJSON),
                customPattern: nil, customAccessionFormat: nil, customSpecialValues: custom
            )
        }
        let biosample = rules(#"[{"type":"accession","params":{"format":"biosample"}}]"#, input: "accession")
        #expect(MetadataEditorEngine.validateValue("SAMN12345678", rules: biosample) == nil)
        #expect(MetadataEditorEngine.validateValue("SAMEA12345678", rules: biosample) == nil)
        #expect(MetadataEditorEngine.validateValue("PXD000001", rules: biosample) != nil)

        let cellosaurus = rules(#"[{"type":"accession","params":{"format":"cellosaurus"}}]"#, input: "accession")
        #expect(MetadataEditorEngine.validateValue("CVCL_0030", rules: cellosaurus) == nil)
        #expect(MetadataEditorEngine.validateValue("HeLa", rules: cellosaurus) != nil)

        let metagenome = rules(#"[{"type":"accession","params":{"prefix":"[A-Z]+"}}]"#, input: "accession")
        #expect(MetadataEditorEngine.validateValue("MGYA00001234", rules: metagenome) == nil)
        #expect(MetadataEditorEngine.validateValue("SRP123456", rules: metagenome) == nil)
        #expect(MetadataEditorEngine.validateValue("mgya-1", rules: metagenome) != nil)

        let unknownFormat = rules(#"[{"type":"accession","params":{"format":"ena_run"}}]"#, input: "accession")
        #expect(MetadataEditorEngine.validateValue("ERR000001", rules: unknownFormat) == nil)

        let sdrfVersion = rules(#"[{"type":"semver","params":{"prefix":"v","allow_prerelease":true}}]"#, input: "semver")
        #expect(MetadataEditorEngine.validateValue("v1.1.0", rules: sdrfVersion) == nil)
        #expect(MetadataEditorEngine.validateValue("v2.0.0-dev", rules: sdrfVersion) == nil)
        #expect(MetadataEditorEngine.validateValue("1.1.0", rules: sdrfVersion) == nil)
        #expect(MetadataEditorEngine.validateValue("version one", rules: sdrfVersion) != nil)

        let cellIdentifier = MetadataEditorColumnRules(
            ontologyType: nil, ontologyOptions: [], inputType: nil, units: [], possibleDefaultValues: [], validators: [],
            customPattern: #"^\d+$"#, customAccessionFormat: nil, customSpecialValues: ["carrier", "reference", "empty"]
        )
        #expect(MetadataEditorEngine.validateValue("12", rules: cellIdentifier) == nil)
        #expect(MetadataEditorEngine.validateValue("reference", rules: cellIdentifier) == nil)
        #expect(MetadataEditorEngine.validateValue("abc", rules: cellIdentifier) != nil)
    }

    @Test func perCellPendingScopeMarksOnlyEditedSamplesAndOntologyLookupFlagsInvalidCells() {
        let col = CachedMetadataColumn(
            serverID: 99,
            metadataTableServerID: 1,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            ontologyType: "species",
            modifiers: [MetadataColumnModifier(samples: "3", value: "UnknownCreature")]
        )
        let rules = MetadataEditorColumnRules(ontologyType: "species")
        let scope = MetadataPendingColumnScope.samples([2])
        let lookup: (String, [String]) -> Bool = { val, _ in val == "Homo sapiens" }

        let evals = MetadataEditorEngine.evaluateColumn(
            column: col,
            sampleCount: 4,
            canEdit: true,
            pendingScope: scope,
            hasSyncConflict: false,
            rules: rules,
            ontologyLookup: lookup
        )
        #expect(evals[1]?.state == .filled)
        #expect(evals[2]?.state == .waitingToSync)
        #expect(evals[3]?.state == .invalid)
        #expect(evals[4]?.state == .filled)

        let summary = MetadataEditorEngine.buildGroups(
            column: col,
            sampleCount: 4,
            canEdit: true,
            pendingScope: scope,
            hasSyncConflict: false,
            rules: rules,
            ontologyLookup: lookup
        )
        #expect(summary.waitingToSyncCount == 1)
        #expect(summary.filledCount == 2)
        #expect(summary.invalidCount == 1)
        #expect(summary.needsAttention == true)
        #expect(summary.groups.count == 3)
    }
}
