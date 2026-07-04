import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableAnnotationRecordV1Tests {
    @Test @MainActor
    func exportsSessionPhotoWithoutItsFilenameAndRequiresItsBytes() throws {
        let sessionId = UUID()
        let annotation = CachedSessionAnnotation(
            sessionClientID: sessionId, annotationText: "Photo", annotationType: "image", order: 2,
            language: "en", translation: "Translated note", pendingFileName: "local-private-name.JPG",
            scratched: true, createdAt: "1970-01-01T00:00:01.234Z"
        )
        let record = try PortableAnnotationRecordV1(exporting: annotation)
        #expect(record.stepId == nil)
        #expect(record.sessionId == sessionId.uuidString.lowercased())
        #expect(record.scratched)
        #expect(record.createdAtUnixMs == 1_234)
        #expect(record.attachment?.fileExtension == "jpg")
        #expect(record.attachment?.id == record.id)
        try record.validateAttachmentCoverage(included: [record.id], excluded: [])
        #expect(throws: PortableAnnotationRecordV1.ValidationError.missingAttachment) {
            try record.validateAttachmentCoverage(included: [], excluded: [record.id])
        }
        let encoded = try JSONEncoder().encode(record)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("local-private-name"))
        #expect(try PortableAnnotationRecordV1.decode(line: encoded) == record)
    }

    @Test @MainActor
    func syncedStepAttachmentCanBeExcludedAndKeepsTranscription() throws {
        let stepId = UUID()
        let annotation = CachedStepAnnotation(
            serverID: 7, sessionClientID: UUID(), stepClientID: stepId, annotationText: "", annotationType: "audio",
            transcription: "Transcribed audio", instrumentUsageServerID: 8, createdAt: "1970-01-01T01:00:01+01:00"
        )
        let record = try PortableAnnotationRecordV1(exporting: annotation)
        #expect(record.stepId == stepId.uuidString.lowercased())
        #expect(record.transcription == "Transcribed audio")
        #expect(record.sourceInstrumentUsageId == "8")
        #expect(record.createdAtUnixMs == 1_000)
        try record.validateAttachmentCoverage(included: [], excluded: [record.id])
        #expect(throws: PortableAnnotationRecordV1.ValidationError.invalidAttachment) {
            try record.validateAttachmentCoverage(included: [record.id], excluded: [record.id])
        }
        annotation.serverID = nil
        #expect(throws: PortableAnnotationRecordV1.ValidationError.missingAttachment) {
            try PortableAnnotationRecordV1(exporting: annotation)
        }
    }

    @Test func readsStepPhotoAndRejectsAnUnrelatedAttachmentID() throws {
        let fixture = #"{"id":"00000000-0000-0000-0000-000000000001","sessionId":"00000000-0000-0000-0000-000000000002","stepId":"00000000-0000-0000-0000-000000000003","annotationType":"image","text":"Photo","order":0,"scratched":true,"createdAtUnixMs":1234,"attachment":{"id":"00000000-0000-0000-0000-000000000001","origin":"pendingLocal","fileExtension":"jpg"}}"#
        let record = try PortableAnnotationRecordV1.decode(line: Data(fixture.utf8))
        #expect(record.attachment?.origin == .pendingLocal)
        let damaged = fixture.replacingOccurrences(of: #""attachment":{"id":"00000000-0000-0000-0000-000000000001""#, with: #""attachment":{"id":"00000000-0000-0000-0000-000000000004""#)
        #expect(throws: PortableAnnotationRecordV1.ValidationError.invalidAttachment) {
            try PortableAnnotationRecordV1.decode(line: Data(damaged.utf8))
        }
    }
}
