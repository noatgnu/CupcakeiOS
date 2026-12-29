import Foundation
import Testing

@testable import CupcakeNetworking

@Suite("Metadata table tools")
struct MetadataToolsDTOsTests {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    @Test("splits a cell issue into row, column, value, code, level and suggestion")
    func parsesCellIssue() {
        let issue = ValidationIssue.parse(
            "[ms-proteomics] [Row 3, Column 'characteristics[organism]'] Value: \"human\" Term not found (ONTOLOGY_TERM_NOT_FOUND) [ERROR]\n  → Suggestion: Use homo sapiens"
        )

        #expect(issue.schema == "ms-proteomics")
        #expect(issue.row == 3)
        #expect(issue.column == "characteristics[organism]")
        #expect(issue.value == "human")
        #expect(issue.message == "Term not found")
        #expect(issue.code == "ONTOLOGY_TERM_NOT_FOUND")
        #expect(issue.level == "ERROR")
        #expect(issue.suggestion == "Use homo sapiens")
        #expect(issue.location == "Row 3, characteristics[organism]")
    }

    @Test("keeps a plain message whole")
    func parsesPlainMessage() {
        let issue = ValidationIssue.parse("Columns not found in DataFrame: assay name", schema: "ms-proteomics")

        #expect(issue.schema == "ms-proteomics")
        #expect(issue.location == nil)
        #expect(issue.message == "Columns not found in DataFrame: assay name")
    }

    @Test("reads a finished validation task and uses top-level errors only without schema results")
    func readsReport() throws {
        let json = """
        {"id": "t1", "task_type": "VALIDATE_TABLE", "status": "SUCCESS", "progress_percentage": 100,
         "result": {"success": false, "summary": {"total_schemas": 1, "passed_schemas": 0, "failed_schemas": 1},
          "errors": ["[ms-proteomics] [Column 'assay name'] Required column missing"],
          "schema_results": [{"schema_name": "ms-proteomics", "success": false,
            "errors": ["[Column 'assay name'] Required column missing"], "warnings": []}],
          "metadata_table_name": "HEp-3"}}
        """
        let task = try decoder().decode(TableValidationTaskDTO.self, from: Data(json.utf8))
        let report = try #require(TableValidationReport(result: task.result))

        #expect(task.isFinished)
        #expect(!report.success)
        #expect(report.failedSchemas == 1)
        #expect(report.errorCount == 1)
        #expect(report.schemas.first?.errors.first?.column == "assay name")
        #expect(report.tableName == "HEp-3")
    }

    @Test("a running task with an empty result still decodes")
    func runningTask() throws {
        let json = #"{"id": "t2", "status": "STARTED", "result": "queued"}"#
        let task = try decoder().decode(TableValidationTaskDTO.self, from: Data(json.utf8))

        #expect(!task.isFinished)
        #expect(task.result == nil)
    }

    private func suggestion() throws -> ColumnOverrideSuggestion {
        let json = """
        {"fileHeaders": [{"fileColIndex": 0, "header": "source name"}, {"fileColIndex": 1, "header": "characteristics[organism]"}, {"fileColIndex": 2, "header": "comment[instrument]"}],
         "tableColumns": [{"columnId": 1652, "columnName": "source name", "columnPosition": 0}, {"columnId": 1653, "columnName": "characteristics[organism]", "columnPosition": 1}],
         "suggestedMapping": [{"fileColIndex": 0, "columnId": 1652}, {"fileColIndex": 1, "columnId": 1653}, {"fileColIndex": 2, "columnId": null}],
         "fileRowCount": 2, "tableSampleCount": 2}
        """
        return try decoder().decode(ColumnOverrideSuggestion.self, from: Data(json.utf8))
    }

    @Test("reads the camelCase suggestion the server sends")
    func readsSuggestion() throws {
        let mapping = ColumnOverrideMapping(suggestion: try suggestion())

        #expect(mapping.choice(for: 0) == .existing(1652))
        #expect(mapping.choice(for: 2) == .createNew)
        #expect(mapping.mappedCount == 3)
        #expect(mapping.newColumnCount == 1)
    }

    @Test("sends camelCase keys, null for new columns, and leaves ignored columns out")
    func wireFormat() throws {
        let mapping = ColumnOverrideMapping(suggestion: try suggestion()).with(0, .ignore)

        #expect(mapping.wireJSON() == #"[{"fileColIndex":1,"columnId":1653},{"fileColIndex":2,"columnId":null}]"#)
    }

    @Test("one table column takes only the latest file column mapped to it")
    func oneFileColumnPerTableColumn() throws {
        let mapping = ColumnOverrideMapping(suggestion: try suggestion()).with(2, .existing(1653))

        #expect(mapping.choice(for: 1) == .ignore)
        #expect(mapping.choice(for: 2) == .existing(1653))
    }
}

@Suite("Instrument support information")
struct SupportInformationDraftTests {
    @Test("needs a vendor, manufacturer or serial number")
    func needsIdentifyingField() {
        var draft = SupportInformationDraft()
        #expect(!draft.canSave)
        draft.serialNumber = "SN-1"
        #expect(draft.canSave)
    }

    @Test("rejects a bad interval and dates")
    func rejectsBadInput() {
        var draft = SupportInformationDraft()
        draft.vendorName = "V"
        draft.maintenanceFrequencyDays = "0"
        #expect(draft.frequencyError == "Enter a whole number of days")
        draft.maintenanceFrequencyDays = ""
        draft.warrantyEndDate = "31/12/2027"
        #expect(draft.dateError == "Use YYYY-MM-DD")
        draft.warrantyStartDate = "2027-01-01"
        draft.warrantyEndDate = "2026-01-01"
        #expect(draft.dateError == "The warranty ends before it starts")
    }

    @Test("cleared fields are sent as null so the server forgets them")
    func clearedFieldsAreNull() {
        var draft = SupportInformationDraft()
        draft.vendorName = " Thermo "
        draft.maintenanceFrequencyDays = "90"
        let body = draft.jsonBody()

        #expect(body["vendor_name"] as? String == "Thermo")
        #expect(body["maintenance_frequency_days"] as? Int == 90)
        #expect(body["serial_number"] is NSNull)
    }

    @Test("warranty state follows the end date")
    func warrantyState() {
        #expect(WarrantyState(endDate: nil, today: "2026-12-29") == .none)
        #expect(WarrantyState(endDate: "2026-12-28", today: "2026-12-29") == .expired)
        #expect(WarrantyState(endDate: "2027-01-15", today: "2026-12-29") == .endingSoon)
        #expect(WarrantyState(endDate: "2027-12-31", today: "2026-12-29") == .active)
    }

    @Test("a contact only sends the methods filled in")
    func contactDetails() {
        var draft = ContactDraft(supportID: 1, asVendor: true)
        draft.name = "Field service"
        draft.email = "help@example.com"

        #expect(draft.details == [CreateContactDetailRequest(contactMethodAltName: "Email", contactType: "email", contactValue: "help@example.com")])
    }
}
