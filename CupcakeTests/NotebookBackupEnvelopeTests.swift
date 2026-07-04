import Foundation
import Testing

@testable import Cupcake

struct NotebookBackupEnvelopeTests {
    private let vector = "Q1VQQ0FLRUIBAAknwAABAgMEBQYHCAkKCwwNDg+goaKjpKWmpwAAABHwPCTZ4LCesmdQB9sxDEqL6QQlaf1XpF+xatTVoYw78aMAAAAA+MOw8gvDVA2clGbUX/1nHg=="

    @Test func readsIndependentVectorWithNormalizedPassphrase() throws {
        try withDirectory { root in
            let input = root.appendingPathComponent("vector.cupcakebackup")
            let output = root.appendingPathComponent("payload")
            try #require(Data(base64Encoded: vector)).write(to: input)
            try NotebookBackupEnvelope.decrypt(
                from: input, to: output, passphrase: "Cupcake cafe\u{301} 🧁", maximumPlaintextBytes: 17
            )
            #expect(try Data(contentsOf: output) == Data("Offline notebook\n".utf8))
        }
    }

    @Test func readsAnEnvelopeWrittenOnAndroid() throws {
        try withDirectory { root in
            let input = root.appendingPathComponent("android.cupcakebackup")
            let output = root.appendingPathComponent("payload")
            let androidVector = "Q1VQQ0FLRUIBAAknwBacZ0qlbrZTBv0E3Jvk6UsPOzlM4tRPegAAAB6YXfVxmsx0d/zvPJM78jQ8crxd6Jo9JvpbcQwCQTodsS0cXJf1WVmfcJltugJZAAAAADPzUYVsJI4yCwmJeo/bkgc="
            let expected = Data("Written by Cupcake on Android\n".utf8)
            try #require(Data(base64Encoded: androidVector)).write(to: input)
            try NotebookBackupEnvelope.decrypt(
                from: input, to: output, passphrase: "Cupcake café 🧁", maximumPlaintextBytes: UInt64(expected.count)
            )
            #expect(try Data(contentsOf: output) == expected)
        }
    }

    @Test func roundTripsMultipleChunksAndRejectsReorderedFrames() throws {
        try withDirectory { root in
            let input = root.appendingPathComponent("payload")
            let encrypted = root.appendingPathComponent("notebook.cupcakebackup")
            let restored = root.appendingPathComponent("restored")
            let chunkSize = 1_048_576
            let payload = Data(repeating: 0x42, count: chunkSize) + Data(repeating: 0x24, count: chunkSize) + Data([1, 2, 3])
            try payload.write(to: input)
            try NotebookBackupEnvelope.encrypt(from: input, to: encrypted, passphrase: "test passphrase")
            try NotebookBackupEnvelope.decrypt(
                from: encrypted, to: restored, passphrase: "test passphrase", maximumPlaintextBytes: UInt64(payload.count)
            )
            #expect(try Data(contentsOf: restored) == payload)

            let bytes = try Data(contentsOf: encrypted)
            let start = 37
            let middle = start + 4 + chunkSize + 16
            let end = middle + 4 + chunkSize + 16
            let swapped = bytes.prefix(start) + bytes[middle..<end] + bytes[start..<middle] + bytes.suffix(from: end)
            try swapped.write(to: encrypted)
            try expectRejection(
                .authenticationFailed, of: encrypted, in: root,
                passphrase: "test passphrase", maximumPlaintextBytes: UInt64(payload.count)
            )
        }
    }

    @Test func rejectsWrongPassphraseTamperingTruncationAndUnboundedParameters() throws {
        try withDirectory { root in
            let input = root.appendingPathComponent("vector.cupcakebackup")
            let bytes = try #require(Data(base64Encoded: vector))
            let passphrase = "Cupcake café 🧁"
            try bytes.write(to: input)
            try expectRejection(.authenticationFailed, of: input, in: root, passphrase: "wrong")
            try expectRejection(.sizeLimitExceeded, of: input, in: root, passphrase: passphrase, maximumPlaintextBytes: 16)

            var tampered = bytes
            tampered[41] ^= 1
            try tampered.write(to: input)
            try expectRejection(.authenticationFailed, of: input, in: root, passphrase: passphrase)

            try bytes.dropLast(20).write(to: input)
            try expectRejection(.malformedFile, of: input, in: root, passphrase: passphrase)
            try (bytes + Data([0])).write(to: input)
            try expectRejection(.malformedFile, of: input, in: root, passphrase: passphrase)

            var unsupported = bytes
            unsupported[8] = 2
            try unsupported.write(to: input)
            try expectRejection(.unsupportedFormat, of: input, in: root, passphrase: passphrase)
            var excessive = bytes
            excessive.replaceSubrange(9..<13, with: [0xff, 0xff, 0xff, 0xff])
            try excessive.write(to: input)
            try expectRejection(.unsupportedFormat, of: input, in: root, passphrase: passphrase)
            var oversized = bytes
            oversized.replaceSubrange(37..<41, with: [0, 0x10, 0, 1])
            try oversized.write(to: input)
            try expectRejection(.malformedFile, of: input, in: root, passphrase: passphrase)
        }
    }

    private func expectRejection(
        _ expected: NotebookBackupEnvelope.Failure, of input: URL, in root: URL,
        passphrase: String, maximumPlaintextBytes: UInt64 = 1_048_576
    ) throws {
        let output = root.appendingPathComponent("rejected")
        #expect(throws: expected) {
            try NotebookBackupEnvelope.decrypt(
                from: input, to: output, passphrase: passphrase, maximumPlaintextBytes: maximumPlaintextBytes
            )
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).allSatisfy { !$0.hasPrefix(".cupcake-") })
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }
}
