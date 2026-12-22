import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

@Suite("TranscriptionTermStore")
struct TranscriptionTermStoreTests {
    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            CachedRecordAuthor.self,
            CachedProtocol.self,
            CachedProtocolSection.self,
            CachedProtocolStep.self,
            CachedProject.self,
            CachedTranscriptionTerm.self,
        ])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    @Test("a refetch maps parents to local records, drops terms removed on the server and keeps pending local changes")
    func refetchReplacesServerTerms() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let protocolModel = CachedProtocol(serverID: 7, protocolTitle: "Rab10", enabled: true)
        let project = CachedProject(serverID: 3, projectName: "LRRK2")
        context.insert(protocolModel)
        context.insert(project)
        context.insert(CachedTranscriptionTerm(serverID: 90, text: "Stale", scope: .global))
        context.insert(CachedTranscriptionTerm(serverID: 91, text: "Edited offline", scope: .global, pendingUpdate: true))
        context.insert(CachedTranscriptionTerm(text: "Not yet sent", scope: .global))
        try context.save()

        let store = TranscriptionTermStore(modelContainer: container)
        try await store.replaceServerTerms([
            TranscriptionTermDTO(id: 1, text: "RAB8A", spokenForm: "rab eight a", scope: "global", canEdit: true),
            TranscriptionTermDTO(id: 2, text: "Superdex 75", scope: "protocol", protocol: 7, canEdit: false),
            TranscriptionTermDTO(id: 3, text: "MLi-2", scope: "project", project: 3, canEdit: true),
            TranscriptionTermDTO(id: 91, text: "Server text", scope: "global", canEdit: true),
        ])

        let terms = try ModelContext(container).fetch(FetchDescriptor<CachedTranscriptionTerm>())
        let byText = Dictionary(uniqueKeysWithValues: terms.map { ($0.text, $0) })
        #expect(byText["Stale"] == nil)
        #expect(byText["Edited offline"] != nil)
        #expect(byText["Server text"] == nil)
        #expect(byText["Not yet sent"] != nil)
        #expect(byText["RAB8A"]?.spokenForm == "rab eight a")
        #expect(byText["Superdex 75"]?.protocolClientID == protocolModel.clientID)
        #expect(byText["Superdex 75"]?.canEdit == false)
        #expect(byText["MLi-2"]?.projectClientID == project.clientID)
    }

    @Test("a protocol term waits for its protocol to reach the server before it is sent")
    func createWaitsForParent() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let protocolModel = CachedProtocol(protocolTitle: "Local protocol", enabled: true)
        context.insert(protocolModel)
        let term = CachedTranscriptionTerm(text: "RAB32", scope: .protocol, protocolClientID: protocolModel.clientID)
        context.insert(term)
        try context.save()

        let store = TranscriptionTermStore(modelContainer: container)
        await #expect(throws: SyncDependencyError.self) {
            _ = try await store.createFields(clientID: term.clientID)
        }

        protocolModel.serverID = 12
        try context.save()
        let request = try #require(try await store.createFields(clientID: term.clientID))
        #expect(request.protocol == 12)
        #expect(request.project == nil)
        #expect(request.scope == "protocol")
    }
}
