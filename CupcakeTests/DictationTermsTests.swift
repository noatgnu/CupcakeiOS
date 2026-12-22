import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct DictationTermsTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }

    @Test func vocabularyPutsProtocolThenProjectThenPersonalTermsBeforeAutomaticOnes() throws {
        let context = try makeContext()
        let protocolModel = CachedProtocol(serverID: 4, protocolTitle: "Rab10", enabled: true)
        let otherProtocol = CachedProtocol(serverID: 5, protocolTitle: "Other", enabled: true)
        context.insert(protocolModel)
        context.insert(otherProtocol)
        let session = CachedSession(name: "Run", enabled: true, isRunning: nil, status: "active", projectServerIDs: [9])
        context.insert(session)
        let base = Date(timeIntervalSince1970: 0)
        context.insert(CachedTranscriptionTerm(text: "Personal", scope: .global, createdAt: base))
        context.insert(CachedTranscriptionTerm(text: "ProjectTerm", scope: .project, projectServerID: 9, createdAt: base.addingTimeInterval(1)))
        context.insert(CachedTranscriptionTerm(text: "OtherProject", scope: .project, projectServerID: 10, createdAt: base.addingTimeInterval(2)))
        context.insert(CachedTranscriptionTerm(text: "ProtocolTerm", scope: .protocol, protocolClientID: protocolModel.clientID, createdAt: base.addingTimeInterval(3)))
        context.insert(CachedTranscriptionTerm(text: "OtherProtocol", scope: .protocol, protocolServerID: 5, createdAt: base.addingTimeInterval(4)))
        context.insert(CachedTranscriptionTerm(text: "Deleted", scope: .global, pendingDeletion: true, createdAt: base.addingTimeInterval(5)))
        try context.save()

        let vocabulary = DictationTerms.vocabulary(in: context, protocols: [protocolModel], session: session, automatic: ["Superdex 75", "personal"])

        #expect(vocabulary == ["ProtocolTerm", "ProjectTerm", "Personal", "Superdex 75"])
    }

    @Test func normalisingUsesSpokenFormsFromAnyScope() throws {
        let context = try makeContext()
        context.insert(CachedTranscriptionTerm(text: "LRRK2", spokenForm: "lark two", scope: .project, projectServerID: 1))
        try context.save()
        let text = DictationTerms.normalized("the lark two inhibitor and rab thirty two", vocabulary: ["RAB32"], in: context)
        #expect(text == "the LRRK2 inhibitor and RAB32")
    }

    @Test func addingAPersonalTermOfflineKeepsItInTheStore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = try #require(UserDefaults(suiteName: "dictation-\(UUID().uuidString)"))
        let container = try CupcakeApp.makeCupcakeStore(storeFileName: "Standalone.store", inMemoryOnly: false, storeDirectory: root)
        let session = AppSession(modelContainer: container, activeContext: .standalone, isUITesting: false, storeDirectory: root, defaults: defaults)
        let context = container.mainContext

        try await DictationTerms.add(text: "cryo-EM", spokenForm: "", parent: .global, context: context, appSession: session)

        #expect(DictationTerms.terms(for: .global, in: context).map(\.text) == ["cryo-EM"])
        #expect(DictationTerms.terms(for: .global, in: ModelContext(container)).map(\.text) == ["cryo-EM"])
    }
}
