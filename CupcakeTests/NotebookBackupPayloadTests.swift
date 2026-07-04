import Foundation
import Testing

@testable import Cupcake

struct NotebookBackupPayloadTests {
    private let attachmentID = "00000000-0000-0000-0000-000000000002"
    private let record = Data(#"{"id":"00000000-0000-0000-0000-000000000001","name":"Offline session"}"#.utf8) + Data([10])
    private let attachment = Data([1, 3, 5, 7])
    private let fixture = "Q1VQUEFZMDEAAAHCeyJ2ZXJzaW9uIjoxLCJtZXRhZGF0YSI6eyJwbGF0Zm9ybSI6ImFuZHJvaWQiLCJhcHBWZXJzaW9uIjoiZml4dHVyZSIsInNjaGVtYVZlcnNpb24iOiIyNSIsImV4Y2x1ZGVkQXR0YWNobWVudHMiOltdfSwiZW50cmllcyI6W3sia2luZCI6InJlY29yZHMiLCJpZGVudGlmaWVyIjoic2Vzc2lvbnMiLCJieXRlQ291bnQiOjcxLCJzaGEyNTYiOiIwYWVlNDMxNDliZDYzYzAxNjMzMDQ2YjA1MDAzYWQ1NGIzOWFhM2Y5NTRhYzVlNzM5ZWVkZWYxY2U1ZGFlN2JiIn0seyJraW5kIjoiYXR0YWNobWVudCIsImlkZW50aWZpZXIiOiIwMDAwMDAwMC0wMDAwLTAwMDAtMDAwMC0wMDAwMDAwMDAwMDIiLCJieXRlQ291bnQiOjQsInNoYTI1NiI6ImU2ZThjYjQyOTg2NGI4ZThkN2ZlOTVlNTMzNjBkYmQwMDc1NjMxNjgxM2ZiMWU0YTAzYTc3OGQ0NjMyZGJkZTYifV0sInJlY29yZFNjaGVtYVZlcnNpb24iOjF9eyJpZCI6IjAwMDAwMDAwLTAwMDAtMDAwMC0wMDAwLTAwMDAwMDAwMDAwMSIsIm5hbWUiOiJPZmZsaW5lIHNlc3Npb24ifQoBAwUH"

    @Test func readsIndependentlyGeneratedPayload() throws {
        try withDirectory { root in
            let source = root.appendingPathComponent("fixture")
            let output = root.appendingPathComponent("notebook")
            try #require(Data(base64Encoded: fixture)).write(to: source)

            let manifest = try NotebookBackupPayload.extract(from: source, into: output, maximumExtractedBytes: 75)
            #expect(manifest.recordSchemaVersion == 1)
            #expect(manifest.metadata.platform == .android)
            #expect(manifest.entries.map(\.byteCount) == [71, 4])
            try verifyFiles(in: output)
        }
    }

    @Test func opensEncryptedPayloadWrittenByAndroid() throws {
        try withDirectory { root in
            let encrypted = root.appendingPathComponent("android.cupcakebackup")
            let decoded = root.appendingPathComponent("payload")
            let output = root.appendingPathComponent("notebook")
            let androidBackup = "Q1VQQ0FLRUIBAAknwEHpUPxYjixAbYy2vcrBEaCh8ZZfglGBtAAAAhmJ06ekW2Nci3Xk5AMq91kvscGaVkBLYLK3Sd9+9u1KUc/652DsrBzlivIAlnzqv80hGI72lIt876FFZVif7tAED9tThUiMvRqucZnd0hwRS+J5veCWBRQTimUyrQfC4UErpHKHMaTMFA2u754nQApMOpSEaRaE5qu/mYMRHjE0jbIFFHoXX0QINZNcE1gjUqflNrDtoR5/Z+kyQVvEMbfSlH95nzD/TLkgrbHmV/5McP5lHiXpW1exh13zIzVpSH+mJrWOkckbN7K/aUsuCc+3/0de5wWvkYrPztaIXFRPt2ORfK1z8LejOq3GzL2X+FR0TFbGYEjKA1rNxuO9yGe4szwAlUmQZY4utD47AXOhjqboros8hvWlCSk29DrUASSzG0ZaCXprj8PO/SvlUEnmd8jfwnVl64O+e7N7gZjaNPunapUR+UFqR6FGlAiHPFicB2vlFJhsKe4UNgclnfMqT2CVZkq3cLB6PC7q7pniRPSODfEiB+VS6QTHSL9b2/3KHLhv0RXnDPYIkGh89kePy1wrXWJH+FVQvM7WgAFtPNMURA9UkWIg/1FIBcFsoUG/fMS7Dl7+UOWTLxAEcDLXU8tj3mzVD5h9PehoAkiCNU9YXwCVU2Sp9adY0+LLG7QReZwFuqYrxJ1I5P5LSVSRIdrM1yymat1PqVEwC/DvGqtMPRkCWqu9VJckIQq4VPLSlaw2hzt5sRlxQ/Ti7pHPRNBBTNh7wbVEAAAAADH/ddWsweXjFggtA7FZt+4="
            try #require(Data(base64Encoded: androidBackup)).write(to: encrypted)
            try NotebookBackupEnvelope.decrypt(
                from: encrypted, to: decoded, passphrase: "test passphrase", maximumPlaintextBytes: 4_096
            )
            let manifest = try NotebookBackupPayload.extract(from: decoded, into: output, maximumExtractedBytes: 75)
            #expect(manifest.recordSchemaVersion == 1)
            #expect(manifest.metadata.platform == .android)
            try verifyFiles(in: output)
        }
    }

    @Test func packagesRecordsAndAttachmentsThroughTheEncryptedEnvelope() throws {
        try withDirectory { root in
            let records = root.appendingPathComponent("sessions")
            let media = root.appendingPathComponent("photo")
            let payload = root.appendingPathComponent("payload")
            let backup = root.appendingPathComponent("notebook.cupcakebackup")
            let decoded = root.appendingPathComponent("decoded")
            let output = root.appendingPathComponent("notebook")
            try record.write(to: records)
            try attachment.write(to: media)

            let metadata = NotebookBackupPayload.Metadata(
                platform: .apple, appVersion: "test", schemaVersion: "1.0.0",
                excludedAttachments: ["00000000-0000-0000-0000-000000000003"]
            )
            try NotebookBackupPayload.write(metadata: metadata, sources: [
                .init(kind: .records, identifier: "sessions", file: records),
                .init(kind: .attachment, identifier: attachmentID, file: media)
            ], to: payload)

            try NotebookBackupEnvelope.encrypt(from: payload, to: backup, passphrase: "test passphrase")
            try NotebookBackupEnvelope.decrypt(
                from: backup, to: decoded, passphrase: "test passphrase", maximumPlaintextBytes: 4_096
            )
            let manifest = try NotebookBackupPayload.extract(from: decoded, into: output, maximumExtractedBytes: 75)
            #expect(manifest.metadata == metadata)
            try verifyFiles(in: output)
        }
    }

    @Test func rejectsInvalidNamesHashesSizesAndIncompletePayloads() throws {
        try withDirectory { root in
            let source = root.appendingPathComponent("fixture")
            let output = root.appendingPathComponent("notebook")
            let bytes = try #require(Data(base64Encoded: fixture))
            func check(_ payload: Data, _ failure: NotebookBackupPayload.Failure, limit: UInt64 = 75) throws {
                try payload.write(to: source)
                #expect(throws: failure) {
                    try NotebookBackupPayload.extract(from: source, into: output, maximumExtractedBytes: limit)
                }
                #expect(!FileManager.default.fileExists(atPath: output.path))
                #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["fixture"])
            }

            try check(bytes, .sizeLimitExceeded, limit: 74)
            try check(bytes.dropLast(), .invalidContents)
            try check(bytes + Data([0]), .invalidContents)
            var damaged = bytes
            damaged[damaged.count - 1] ^= 1
            try check(damaged, .invalidContents)
            var oversized = bytes
            oversized.replaceSubrange(8..<12, with: [0, 0x10, 0, 1])
            try check(oversized, .sizeLimitExceeded)

            let needle = try #require(bytes.range(of: Data("sessions".utf8)))
            var traversal = bytes
            traversal.replaceSubrange(needle, with: Data("../abcde".utf8))
            try check(traversal, .invalidManifest)
        }
    }

    @Test func rejectsUnversionedAndNewerRecordSchemasBeforeExtraction() throws {
        try withDirectory { root in
            let input = root.appendingPathComponent("payload")
            let destination = root.appendingPathComponent("notebook")
            let bytes = try #require(Data(base64Encoded: fixture))
            let length = bytes[8..<12].reduce(0) { ($0 << 8) | Int($1) }
            var manifest = try #require(JSONSerialization.jsonObject(with: bytes[12..<(12 + length)]) as? [String: Any])

            func write(_ manifest: [String: Any]) throws {
                let json = try JSONSerialization.data(withJSONObject: manifest)
                var size = UInt32(json.count).bigEndian
                let sizeBytes = withUnsafeBytes(of: &size) { Data($0) }
                try (bytes.prefix(8) + sizeBytes + json + bytes.suffix(from: 12 + length)).write(to: input)
            }

            manifest["schemaVersion"] = 1
            manifest.removeValue(forKey: "recordSchemaVersion")
            try write(manifest)
            #expect(throws: NotebookBackupPayload.Failure.invalidManifest) {
                try NotebookBackupPayload.extract(from: input, into: destination, maximumExtractedBytes: 75)
            }
            manifest["recordSchemaVersion"] = 2
            try write(manifest)
            #expect(throws: NotebookBackupPayload.Failure.unsupportedRecordSchema(2)) {
                try NotebookBackupPayload.extract(from: input, into: destination, maximumExtractedBytes: 75)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["payload"])
        }
    }

    private func verifyFiles(in directory: URL) throws {
        #expect(try Data(contentsOf: directory.appendingPathComponent("records/sessions.ndjson")) == record)
        #expect(try Data(contentsOf: directory.appendingPathComponent("attachments/\(attachmentID).bin")) == attachment)
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }
}
