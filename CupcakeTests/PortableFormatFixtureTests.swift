import CryptoKit
import CupcakeModels
import Foundation
import Testing
@testable import Cupcake

struct PortableFormatFixture: Decodable, Sendable, CustomTestStringConvertible {
    let id: String
    let kind: String
    let file: String
    let introducedIn: String
    let passphrase: String?
    let expectedPlaintextUtf8: String?
    let expectedPlatform: String?
    let expectedEntryPaths: [String]?
    let expectedFile: String?
    let expectedError: String?
    var major: String = ""

    var testDescription: String { "\(major)/\(id) (contract \(introducedIn))" }

    var url: URL { PortableFormatFixtures.root.appendingPathComponent(major).appendingPathComponent(file) }

    private enum CodingKeys: String, CodingKey {
        case id, kind, file, introducedIn, passphrase, expectedPlaintextUtf8, expectedPlatform, expectedEntryPaths, expectedFile, expectedError
    }
}

struct PortableFormatExpectedNotebook: Decodable {
    let recordSchemaVersion: Int
    let platform: String
    let recordCounts: [String: Int]
    let attachmentsSha256: [String: String]
    let excludedAttachments: [String]
}

enum PortableFormatFixtures {
    struct Catalog: Decodable {
        let positive: [PortableFormatFixture]
        let negative: [PortableFormatFixture]
    }

    struct Frozen: Decodable {
        let versions: [String: [String: String]]
    }

    static let formatRepository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("cupcake-portable-format", isDirectory: true)

    static let root = formatRepository.appendingPathComponent("fixtures", isDirectory: true)

    static let catalogs: [(major: String, catalog: Catalog)] = {
        let majors = ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { $0.range(of: "^v[0-9]+$", options: .regularExpression) != nil }
            .sorted { Int($0.dropFirst()) ?? 0 < Int($1.dropFirst()) ?? 0 }
        return majors.compactMap { major in
            let url = root.appendingPathComponent(major).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return nil }
            return (major, catalog)
        }
    }()

    static let positive: [PortableFormatFixture] = catalogs.flatMap { entry in
        entry.catalog.positive.map { var fixture = $0; fixture.major = entry.major; return fixture }
    }

    static let negative: [PortableFormatFixture] = catalogs.flatMap { entry in
        entry.catalog.negative.map { var fixture = $0; fixture.major = entry.major; return fixture }
    }

    static func frozen() throws -> Frozen {
        try JSONDecoder().decode(Frozen.self, from: Data(contentsOf: root.appendingPathComponent("frozen.json")))
    }

    static func contractVersion() throws -> String {
        try String(contentsOf: formatRepository.appendingPathComponent("VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
struct PortableFormatFixtureTests {
    @Test func pinnedFormatRepositoryIsCompleteAndUnchanged() throws {
        let frozen = try PortableFormatFixtures.frozen()
        let contractVersion = try PortableFormatFixtures.contractVersion()
        #expect(!PortableFormatFixtures.positive.isEmpty)
        #expect(!PortableFormatFixtures.negative.isEmpty)
        for (version, files) in frozen.versions {
            #expect(version.compare(contractVersion, options: .numeric) != .orderedDescending)
            for (relativePath, sha256) in files {
                let data = try Data(contentsOf: PortableFormatFixtures.root.appendingPathComponent(relativePath))
                #expect(Self.hex(SHA256.hash(data: data)) == sha256, "\(relativePath) differs from contract \(version)")
            }
        }
        let notebookVersions = Set(PortableFormatFixtures.positive.filter { $0.kind == "notebook" }.map(\.introducedIn))
        #expect(notebookVersions == Set(frozen.versions.keys))
    }

    @Test(arguments: PortableFormatFixtures.positive)
    func readsPositiveFixture(_ fixture: PortableFormatFixture) throws {
        try withDirectory { root in
            switch fixture.kind {
            case "envelope":
                let plaintext = root.appendingPathComponent("plaintext")
                try NotebookBackupEnvelope.decrypt(
                    from: fixture.url, to: plaintext, passphrase: try #require(fixture.passphrase), maximumPlaintextBytes: 1 << 26
                )
                #expect(String(decoding: try Data(contentsOf: plaintext), as: UTF8.self) == fixture.expectedPlaintextUtf8)
            case "payload":
                let manifest = try NotebookBackupPayload.extract(
                    from: fixture.url, into: root.appendingPathComponent("extracted"), maximumExtractedBytes: 1 << 26
                )
                #expect(manifest.metadata.platform.rawValue == fixture.expectedPlatform)
                #expect(manifest.entries.map(\.path) == fixture.expectedEntryPaths)
            case "encrypted-payload":
                let payload = root.appendingPathComponent("payload")
                try NotebookBackupEnvelope.decrypt(
                    from: fixture.url, to: payload, passphrase: try #require(fixture.passphrase), maximumPlaintextBytes: 1 << 26
                )
                let manifest = try NotebookBackupPayload.extract(
                    from: payload, into: root.appendingPathComponent("extracted"), maximumExtractedBytes: 1 << 26
                )
                #expect(manifest.metadata.platform.rawValue == fixture.expectedPlatform)
                #expect(manifest.entries.map(\.path) == fixture.expectedEntryPaths)
            case "notebook":
                try restoreNotebook(fixture, into: root)
            default:
                Issue.record("Unknown fixture kind \(fixture.kind)")
            }
        }
    }

    @Test(arguments: PortableFormatFixtures.negative)
    func rejectsNegativeFixture(_ fixture: PortableFormatFixture) throws {
        try withDirectory { root in
            do {
                switch fixture.kind {
                case "envelope":
                    try NotebookBackupEnvelope.decrypt(
                        from: fixture.url, to: root.appendingPathComponent("plaintext"),
                        passphrase: try #require(fixture.passphrase), maximumPlaintextBytes: 1 << 26
                    )
                case "payload":
                    _ = try NotebookBackupPayload.extract(
                        from: fixture.url, into: root.appendingPathComponent("extracted"), maximumExtractedBytes: 1 << 26
                    )
                case "notebook":
                    let restored = try NotebookBackupRestore.restore(
                        from: fixture.url, passphrase: try #require(fixture.passphrase), into: root, label: fixture.id
                    )
                    PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey)
                default:
                    Issue.record("Unknown fixture kind \(fixture.kind)")
                    return
                }
                Issue.record("\(fixture.id) was accepted but should fail with \(fixture.expectedError ?? "")")
            } catch {
                let name = String(describing: error).split(separator: "(").first.map(String.init) ?? ""
                #expect(name == fixture.expectedError, "\(fixture.id) failed with \(error)")
            }
        }
    }

    private func restoreNotebook(_ fixture: PortableFormatFixture, into root: URL) throws {
        let expectedURL = PortableFormatFixtures.root.appendingPathComponent(fixture.major).appendingPathComponent(try #require(fixture.expectedFile))
        let expected = try JSONDecoder().decode(PortableFormatExpectedNotebook.self, from: Data(contentsOf: expectedURL))
        let restored = try NotebookBackupRestore.restore(
            from: fixture.url, passphrase: try #require(fixture.passphrase), into: root, label: fixture.id
        )
        let contextKey = restored.metadata.summary.attachmentContextKey
        defer { PendingAnnotationFileStorage.removeContext(contextKey) }

        #expect(restored.metadata.sourcePlatform.rawValue == expected.platform)
        let actualCounts = restored.metadata.recordCounts.filter { $0.value > 0 }
        let expectedCounts = expected.recordCounts.filter { $0.value > 0 }
        let differing = Set(actualCounts.keys).union(expectedCounts.keys).sorted().filter { actualCounts[$0] != expectedCounts[$0] }
        #expect(differing.isEmpty, "\(differing.map { "\($0): restored \(actualCounts[$0] ?? 0), expected \(expectedCounts[$0] ?? 0)" })")
        #expect(Set(restored.metadata.excludedAttachmentIDs) == Set(expected.excludedAttachments))

        let directory = PendingAnnotationFileStorage.directory(forContextKey: contextKey)
        let stored = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for (attachmentID, sha256) in expected.attachmentsSha256 {
            let name = try #require(stored.first { $0.lowercased().hasPrefix(attachmentID.lowercased()) }, "attachment \(attachmentID) not restored")
            let data = try Data(contentsOf: directory.appendingPathComponent(name))
            #expect(Self.hex(SHA256.hash(data: data)) == sha256)
        }
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-format-fixture-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }
}
