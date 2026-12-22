import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookReconciliationTests {
    @Test func reconcilesExactServerMatchCopiesAttachmentsEnqueuesOnceAndUpdatesSidecar() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let targetInstance = KnownInstance(
            label: "Lab Server",
            baseURLString: "https://lab.example.org/api/v1/",
            lastUsername: "researcher"
        )
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let targetContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: targetInstance.storeFileName)
        defer { PendingAnnotationFileStorage.removeContext(targetContextKey) }

        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)
        let restoredContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: restoredStoreName)
        defer { PendingAnnotationFileStorage.removeContext(restoredContextKey) }

        let photoID = UUID()
        let photoBytes = Data([0xff, 0xd8, 10, 20, 30, 0xff, 0xd9])
        let photoFile = try PendingAnnotationFileStorage.persist(
            photoBytes,
            clientID: photoID,
            fileExtension: "jpg",
            contextKey: restoredContextKey
        )

        var sessionID = UUID()
        var uploadOpID = ""
        var deleteOpID = ""

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)])
            let ctx = ModelContext(container)
            let proto = CachedProtocol(protocolTitle: "Offline Proto", enabled: true)
            let sec = CachedProtocolSection(order: 0, protocolModel: proto)
            let step = CachedProtocolStep(stepDescription: "Capture image", order: 0, section: sec)
            proto.sections = [sec]
            sec.steps = [step]
            let session = CachedSession(name: "Restored Run", enabled: true, isRunning: nil, status: "active")
            sessionID = session.clientID
            let ann = CachedStepAnnotation(
                clientID: photoID,
                sessionClientID: session.clientID,
                stepClientID: step.clientID,
                annotationText: "Bench photo",
                annotationType: "image",
                pendingFileName: photoFile
            )
            ctx.insert(proto)
            ctx.insert(session)
            ctx.insert(ann)
            try ctx.save()
        }

        let uploadEntry = OutboxEntry(
            operationType: OutboxOperationType.createStepImageAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: photoID,
            sequence: 1
        )
        let deleteEntry = OutboxEntry(
            operationType: OutboxOperationType.deleteStoredReagent.rawValue,
            payloadJSON: Data(#"{"serverID":200}"#.utf8),
            relatedClientID: UUID(),
            sequence: 2
        )
        let uploadOp = try PortablePendingOperationV1(exporting: uploadEntry)
        let deleteOp = try PortablePendingOperationV1(exporting: deleteEntry)
        uploadOpID = uploadOp.id
        deleteOpID = deleteOp.id

        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored lab.example.org",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "researcher",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [uploadOp, deleteOp],
            recordCounts: ["sessions": 1, "protocols": 1, "annotations": 1, "pending_operations": 2]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let plan = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL
        )
        #expect(plan.serverMatch == .exactMatch)
        #expect(plan.candidates.count == 2)
        #expect(plan.candidates.allSatisfy { $0.isEligibleForReplay })

        let applied = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [uploadOpID, deleteOpID]
        )
        #expect(applied.enqueuedOperationCount == 2)
        #expect(applied.copiedAttachmentCount == 1)
        #expect(applied.updatedMetadata.pausedPendingOperations.isEmpty)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)])
            let ctx = ModelContext(container)
            let outbox = try ctx.fetch(FetchDescriptor<OutboxEntry>())
            #expect(outbox.count == 2)
            let sessions = try ctx.fetch(FetchDescriptor<CachedSession>())
            #expect(sessions.contains { $0.clientID == sessionID })
            let targetPhotoURL = PendingAnnotationFileStorage.url(
                forFileName: photoFile,
                contextKey: targetContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: targetPhotoURL) == photoBytes)
        }
    }

    @Test func treatsAMissingOrDifferentAccountAsADifferentAccount() {
        let server = "https://lab.example.org/api/v1/"
        #expect(NotebookReconciliation.classifyServerMatch(sourceBaseURL: server, sourceUsername: "Jane.Doe", targetBaseURL: server, targetUsername: "jane.doe") == .exactMatch)
        #expect(NotebookReconciliation.classifyServerMatch(sourceBaseURL: server, sourceUsername: "john.doe", targetBaseURL: server, targetUsername: "jane.doe") == .sameServerDifferentAccount(sourceUser: "john.doe", targetUser: "jane.doe"))
        #expect(NotebookReconciliation.classifyServerMatch(sourceBaseURL: server, sourceUsername: nil, targetBaseURL: server, targetUsername: "jane.doe") == .sameServerDifferentAccount(sourceUser: "", targetUser: "jane.doe"))
        #expect(NotebookReconciliation.classifyServerMatch(sourceBaseURL: server, sourceUsername: "jane.doe", targetBaseURL: server, targetUsername: nil) == .sameServerDifferentAccount(sourceUser: "jane.doe", targetUser: ""))
        #expect(NotebookReconciliation.classifyServerMatch(sourceBaseURL: nil, sourceUsername: nil, targetBaseURL: server, targetUsername: "jane.doe") == .standaloneSource)
    }

    @Test func differentAccountChangesNeedApprovalAndOnlyApprovedOnesBecomeReady() throws {
        func op(_ sequence: Int) throws -> PortablePendingOperationV1 {
            try PortablePendingOperationV1(exporting: OutboxEntry(
                operationType: OutboxOperationType.createTextAnnotation.rawValue,
                payloadJSON: Data("{}".utf8),
                relatedClientID: UUID(),
                sequence: sequence
            ))
        }
        let first = try op(1)
        let second = try op(2)
        let blocked = try op(3)
        let candidates = [
            NotebookReconciliation.Candidate(operation: first, disposition: .ready, reason: ""),
            NotebookReconciliation.Candidate(operation: second, disposition: .ready, reason: ""),
            NotebookReconciliation.Candidate(operation: blocked, disposition: .blockedMissingAttachment, reason: "missing"),
        ]
        let differentAccount = NotebookReconciliation.Plan(
            serverMatch: .sameServerDifferentAccount(sourceUser: "john.doe", targetUser: "jane.doe"),
            candidates: candidates,
            newLocalRecordCount: 0
        )

        let unapproved = NotebookReconciliation.gatedForAccount(differentAccount, accountApprovedOperationIDs: [])
        #expect(unapproved.candidates.map(\.disposition) == [.blockedAccountApproval, .blockedAccountApproval, .blockedMissingAttachment])
        #expect(NotebookReconciliation.operationsNeedingAccountApproval(in: unapproved).map(\.id) == [first.id, second.id])

        let approved = NotebookReconciliation.gatedForAccount(differentAccount, accountApprovedOperationIDs: [first.id])
        #expect(approved.candidates.map(\.disposition) == [.ready, .blockedAccountApproval, .blockedMissingAttachment])

        let sameAccount = NotebookReconciliation.Plan(serverMatch: .exactMatch, candidates: candidates, newLocalRecordCount: 0)
        #expect(NotebookReconciliation.gatedForAccount(sameAccount, accountApprovedOperationIDs: []) == sameAccount)
    }

    @Test func blocksChangesWhoseServerParentIsGoneHiddenOrReadOnly() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-parents-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let restoredStoreURL = root.appendingPathComponent(RestoredNotebookSummary.storeFileName(for: UUID()))

        let sharedSession = CachedSession(serverID: 501, name: "Shared", enabled: true, isRunning: nil, status: "active")
        let note = CachedSessionAnnotation(sessionClientID: sharedSession.clientID, annotationText: "note", annotationType: "image")
        let newSession = CachedSession(name: "New", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [77, 78])
        let localSession = CachedSession(name: "Local", enabled: true, isRunning: nil, status: "active")
        let localNote = CachedSessionAnnotation(sessionClientID: localSession.clientID, annotationText: "local", annotationType: "image")
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)])
            let ctx = ModelContext(container)
            for model in [sharedSession, newSession, localSession] { ctx.insert(model) }
            ctx.insert(note)
            ctx.insert(localNote)
            try ctx.save()
        }
        func op(_ type: OutboxOperationType, _ related: UUID, _ sequence: Int) throws -> PortablePendingOperationV1 {
            try PortablePendingOperationV1(exporting: OutboxEntry(
                operationType: type.rawValue,
                payloadJSON: Data("{}".utf8),
                relatedClientID: related,
                sequence: sequence
            ))
        }
        let noteOp = try op(.createSessionImageAnnotation, note.clientID, 1)
        let sessionOp = try op(.createSession, newSession.clientID, 2)
        let localOp = try op(.createSessionImageAnnotation, localNote.clientID, 3)

        let parents = try NotebookReconciliation.serverParents(of: [noteOp, sessionOp, localOp], restoredStoreURL: restoredStoreURL)
        #expect(parents[noteOp.id] == [.init(type: "session", id: 501, needsChange: true)])
        #expect(parents[sessionOp.id] == [.init(type: "protocol", id: 77, needsChange: false), .init(type: "protocol", id: 78, needsChange: false)])
        #expect(parents[localOp.id] == nil)

        let readOnly = NotebookReconciliation.parentBlockReasons(parents: parents, availability: [
            ResourceAvailabilityDTO(type: "session", id: 501, status: "available", canChange: false),
            ResourceAvailabilityDTO(type: "protocol", id: 77, status: "available", canChange: false),
            ResourceAvailabilityDTO(type: "protocol", id: 78, status: "deleted", canChange: false, deletedAt: "2026-12-01T09:00:00Z", deletedBy: "john.doe"),
        ])
        #expect(readOnly[noteOp.id] == "You can no longer add to the session this change belongs to.")
        #expect(readOnly[sessionOp.id]?.hasPrefix("The protocol this change belongs to was deleted on ") == true)
        #expect(readOnly[sessionOp.id]?.hasSuffix(" by john.doe.") == true)

        let hidden = NotebookReconciliation.parentBlockReasons(parents: parents, availability: [
            ResourceAvailabilityDTO(type: "session", id: 501, status: "unavailable", canChange: false),
            ResourceAvailabilityDTO(type: "protocol", id: 77, status: "available", canChange: false),
            ResourceAvailabilityDTO(type: "protocol", id: 78, status: "available", canChange: true),
        ])
        #expect(hidden == [noteOp.id: "The session this change belongs to is no longer available to you."])

        let plan = NotebookReconciliation.Plan(
            serverMatch: .sameServerDifferentAccount(sourceUser: "john.doe", targetUser: "jane.doe"),
            candidates: [
                .init(operation: noteOp, disposition: .blockedAccountApproval, reason: ""),
                .init(operation: sessionOp, disposition: .ready, reason: ""),
                .init(operation: localOp, disposition: .blockedMissingAttachment, reason: "missing"),
            ],
            newLocalRecordCount: 0
        )
        let gated = NotebookReconciliation.gatedForParents(plan, blockReasons: hidden.merging([localOp.id: "ignored"]) { first, _ in first })
        #expect(gated.candidates.map(\.disposition) == [.blockedParentUnavailable, .ready, .blockedMissingAttachment])
        #expect(NotebookReconciliation.operationsNeedingAccountApproval(in: gated).isEmpty)
    }

    @Test func aRefusedChangeMovedBackCanBeRelinkedAndAppliedAgain() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-move-back-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let targetInstance = KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "jane.doe")
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)

        let protocolID = UUID(), sectionID = UUID(), stepID = UUID()
        let goneSessionID = UUID(), sameProtocolSessionID = UUID(), otherSessionID = UUID()
        let noteID = UUID()
        func insertProtocol(_ ctx: ModelContext) {
            let proto = CachedProtocol(clientID: protocolID, serverID: 9, protocolTitle: "Lysis", enabled: true)
            let section = CachedProtocolSection(clientID: sectionID, serverID: 19, order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: stepID, serverID: 29, stepDescription: "Spin", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            ctx.insert(proto)
        }
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            insertProtocol(ctx)
            ctx.insert(CachedSession(clientID: goneSessionID, serverID: 501, name: "Gone", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9]))
            ctx.insert(CachedStepAnnotation(clientID: noteID, sessionClientID: goneSessionID, stepClientID: stepID, annotationText: "Pellet looked small", annotationType: "text"))
            try ctx.save()
        }
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            insertProtocol(ctx)
            ctx.insert(CachedSession(clientID: sameProtocolSessionID, serverID: 600, name: "Run 2", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9]))
            ctx.insert(CachedSession(clientID: otherSessionID, serverID: 700, name: "Unrelated", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [3]))
            ctx.insert(CachedSession(clientID: goneSessionID, serverID: 501, name: "Gone", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9]))
            try ctx.save()
        }

        let noteOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createTextAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: noteID,
            sequence: 1
        ))
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [noteOp],
            recordCounts: [:]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let first = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [noteOp.id]
        )
        #expect(first.enqueuedOperationIDs == [noteOp.id])
        #expect(first.updatedMetadata.pausedPendingOperations.isEmpty)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            for entry in try ctx.fetch(FetchDescriptor<OutboxEntry>()) {
                ctx.delete(entry)
            }
            try ctx.save()
        }

        let movedBack = try NotebookReconciliation.moveBack([noteOp], restoredMetadata: metadata, restoredStoreURL: restoredStoreURL)
        #expect(movedBack.pausedPendingOperations.map(\.id) == [noteOp.id])
        #expect(movedBack.recordCounts["pending_operations"] == 1)
        #expect(RestoredNotebookMetadata.load(forStoreURL: restoredStoreURL)?.pausedPendingOperations.map(\.id) == [noteOp.id])
        let again = try NotebookReconciliation.moveBack([noteOp], restoredMetadata: metadata, restoredStoreURL: restoredStoreURL)
        #expect(again.pausedPendingOperations.count == 1)

        let gone = NotebookReconciliation.ServerParent(type: "session", id: 501, needsChange: true)
        let options = try NotebookReconciliation.relinkOptions(for: noteOp, blockedBy: gone, restoredStoreURL: restoredStoreURL, targetStoreURL: targetStoreURL)
        #expect(options.map(\.parent.id) == [600])
        let relink = NotebookReconciliation.Relink(parentClientID: sameProtocolSessionID, parent: options[0].parent, label: "Run 2", replacedParent: gone)
        let second = try NotebookReconciliation.apply(
            restoredMetadata: movedBack,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [noteOp.id],
            relinks: [noteOp.id: relink]
        )
        #expect(second.enqueuedOperationIDs == [noteOp.id])
        #expect(second.updatedMetadata.pausedPendingOperations.isEmpty)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            let notes = try ctx.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == noteID }))
            #expect(notes.count == 1)
            #expect(notes.first?.sessionClientID == sameProtocolSessionID)
            #expect(try ctx.fetch(FetchDescriptor<OutboxEntry>()).map { $0.id.uuidString.lowercased() } == [noteOp.id.lowercased()])
        }
    }

    @Test func relinksANoteFromAGoneSessionToAnotherSessionOfTheSameProtocol() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-relink-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let targetInstance = KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "jane.doe")
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)

        let protocolID = UUID(), sectionID = UUID(), stepID = UUID()
        let goneSessionID = UUID(), sameProtocolSessionID = UUID(), otherSessionID = UUID()
        let noteID = UUID()
        func insertProtocol(_ ctx: ModelContext) {
            let proto = CachedProtocol(clientID: protocolID, serverID: 9, protocolTitle: "Lysis", enabled: true)
            let section = CachedProtocolSection(clientID: sectionID, serverID: 19, order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: stepID, serverID: 29, stepDescription: "Spin", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            ctx.insert(proto)
        }
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            insertProtocol(ctx)
            ctx.insert(CachedSession(clientID: goneSessionID, serverID: 501, name: "Gone", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9]))
            ctx.insert(CachedStepAnnotation(clientID: noteID, sessionClientID: goneSessionID, stepClientID: stepID, annotationText: "Pellet looked small", annotationType: "text"))
            try ctx.save()
        }
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            insertProtocol(ctx)
            ctx.insert(CachedSession(clientID: sameProtocolSessionID, serverID: 600, name: "Run 2", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9]))
            ctx.insert(CachedSession(clientID: otherSessionID, serverID: 700, name: "Unrelated", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [3]))
            try ctx.save()
        }

        let noteOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createTextAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: noteID,
            sequence: 1
        ))
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [noteOp],
            recordCounts: [:]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let gone = NotebookReconciliation.ServerParent(type: "session", id: 501, needsChange: true)
        let blocked = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            parentBlockReasons: [noteOp.id: "The session this change belongs to was deleted."]
        )
        #expect(blocked.candidates.first?.disposition == .blockedParentUnavailable)

        let options = try NotebookReconciliation.relinkOptions(for: noteOp, blockedBy: gone, restoredStoreURL: restoredStoreURL, targetStoreURL: targetStoreURL)
        #expect(options.map(\.parent.id) == [600])
        let confirmed = NotebookReconciliation.confirmedRelinkOptions(options, availability: [
            ResourceAvailabilityDTO(type: "session", id: 600, status: "available", canChange: true),
        ])
        #expect(confirmed == options)
        #expect(NotebookReconciliation.confirmedRelinkOptions(options, availability: [
            ResourceAvailabilityDTO(type: "session", id: 600, status: "available", canChange: false),
        ]).isEmpty)

        let relink = NotebookReconciliation.Relink(parentClientID: sameProtocolSessionID, parent: options[0].parent, label: "Run 2", replacedParent: gone)
        let relinked = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            relinks: [noteOp.id: relink]
        )
        #expect(relinked.candidates.first?.disposition == .ready)
        #expect(relinked.candidates.first?.reason == "Moves to Run 2.")

        let result = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [noteOp.id],
            relinks: [noteOp.id: relink]
        )
        #expect(result.enqueuedOperationCount == 1)
        #expect(result.relinkedOperationCount == 1)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            let note = try ctx.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == noteID })).first
            #expect(note?.sessionClientID == sameProtocolSessionID)
            #expect(note?.stepClientID == stepID)
            #expect(try ctx.fetch(FetchDescriptor<OutboxEntry>()).map(\.relatedClientID) == [noteID])
        }
    }

    @Test func recreatesADeletedSessionOwnedByTheBackupAccountForItsNotes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-recreate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let targetInstance = KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "jane.doe")
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)

        let protocolID = UUID(), sectionID = UUID(), stepID = UUID()
        let mineID = UUID(), sharedID = UUID(), noteID = UUID(), sharedNoteID = UUID()
        func insertProtocol(_ ctx: ModelContext) {
            let proto = CachedProtocol(clientID: protocolID, serverID: 9, protocolTitle: "Lysis", enabled: true)
            let section = CachedProtocolSection(clientID: sectionID, serverID: 19, order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: stepID, serverID: 29, stepDescription: "Spin", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            ctx.insert(proto)
        }
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            ctx.insert(InstanceMetadata(currentUserID: 42, username: "jane.doe"))
            insertProtocol(ctx)
            ctx.insert(CachedSession(
                clientID: mineID, serverID: 501, name: "Digest", enabled: true, isRunning: nil, status: "active",
                projectServerIDs: [77, 88], protocolServerIDs: [9], protocolClientIDs: [protocolID]
            ))
            ctx.insert(CachedSession(
                clientID: sharedID, serverID: 502, name: "Shared", enabled: true, isRunning: nil, status: "active",
                protocolServerIDs: [9], protocolClientIDs: [protocolID]
            ))
            ctx.insert(CachedStepAnnotation(clientID: noteID, sessionClientID: mineID, stepClientID: stepID, annotationText: "Pellet looked small", annotationType: "text"))
            ctx.insert(CachedStepAnnotation(clientID: sharedNoteID, sessionClientID: sharedID, stepClientID: stepID, annotationText: "Cloudy", annotationType: "text"))
            try ctx.save()
        }
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            insertProtocol(ctx)
            ctx.insert(CachedProject(clientID: UUID(), serverID: 77, projectName: "Kinase screen"))
            try ctx.save()
        }

        func noteOp(_ related: UUID, _ sequence: Int) throws -> PortablePendingOperationV1 {
            try PortablePendingOperationV1(exporting: OutboxEntry(
                operationType: OutboxOperationType.createTextAnnotation.rawValue,
                payloadJSON: Data("{}".utf8),
                relatedClientID: related,
                sequence: sequence
            ))
        }
        let mineOp = try noteOp(noteID, 1)
        let sharedOp = try noteOp(sharedNoteID, 2)
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [mineOp, sharedOp],
            recordCounts: [:]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let goneMine = NotebookReconciliation.ServerParent(type: "session", id: 501, needsChange: true)
        let goneShared = NotebookReconciliation.ServerParent(type: "session", id: 502, needsChange: true)
        let options = try NotebookReconciliation.relinkOptions(
            for: mineOp, blockedBy: goneMine, restoredStoreURL: restoredStoreURL, targetStoreURL: targetStoreURL, restoredID: restoredID
        )
        let recreate = try #require(options.first)
        #expect(options.count == 1)
        #expect(recreate.label == "New Session: Digest (Recovered from backup)")
        #expect(recreate.checkedParents == [NotebookReconciliation.ServerParent(type: "protocol", id: 9, needsChange: false)])
        let liveProtocol = ResourceAvailabilityDTO(type: "protocol", id: 9, status: "available", canChange: false)
        #expect(NotebookReconciliation.confirmedRelinkOptions(options, availability: [
            ResourceAvailabilityDTO(type: "protocol", id: 9, status: "deleted", canChange: false),
            ResourceAvailabilityDTO(type: "session", id: 501, status: "deleted", canChange: false, ownerId: 42),
        ]).isEmpty)
        #expect(NotebookReconciliation.confirmedRelinkOptions(options, availability: [
            liveProtocol,
            ResourceAvailabilityDTO(type: "session", id: 501, status: "deleted", canChange: false, ownerId: 42),
        ]) == options)
        #expect(NotebookReconciliation.confirmedRelinkOptions(options, availability: [liveProtocol]).isEmpty)
        let again = try NotebookReconciliation.relinkOptions(
            for: mineOp, blockedBy: goneMine, restoredStoreURL: restoredStoreURL, targetStoreURL: targetStoreURL, restoredID: restoredID
        )
        #expect(again.first?.recreation == recreate.recreation)
        let sharedOptions = try NotebookReconciliation.relinkOptions(
            for: sharedOp, blockedBy: goneShared, restoredStoreURL: restoredStoreURL, targetStoreURL: targetStoreURL, restoredID: restoredID
        )
        #expect(NotebookReconciliation.confirmedRelinkOptions(sharedOptions, availability: [
            liveProtocol,
            ResourceAvailabilityDTO(type: "session", id: 502, status: "deleted", canChange: false, ownerId: 7),
        ]).isEmpty)
        #expect(NotebookReconciliation.confirmedRelinkOptions(sharedOptions, availability: [liveProtocol], ownerMustBeConfirmed: false) == sharedOptions)

        let recreation = try #require(recreate.recreation)
        let relink = NotebookReconciliation.Relink(
            parentClientID: recreate.parentClientID, parent: recreate.parent, label: recreate.label, replacedParent: goneMine, recreation: recreation
        )
        let blockReasons = [sharedOp.id: "The session this change belongs to was deleted."]
        let plan = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            parentBlockReasons: blockReasons,
            relinks: [mineOp.id: relink]
        )
        #expect(plan.candidates.map(\.id) == [recreation.operationID, mineOp.id, sharedOp.id])
        #expect(plan.candidates.map(\.disposition) == [.ready, .ready, .blockedParentUnavailable])

        let withoutSession = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [mineOp.id],
            parentBlockReasons: blockReasons,
            relinks: [mineOp.id: relink]
        )
        #expect(withoutSession.enqueuedOperationCount == 0)
        #expect(withoutSession.updatedMetadata.pausedPendingOperations.map(\.id) == [mineOp.id, sharedOp.id])

        let result = try NotebookReconciliation.apply(
            restoredMetadata: withoutSession.updatedMetadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [recreation.operationID, mineOp.id],
            parentBlockReasons: blockReasons,
            relinks: [mineOp.id: relink]
        )
        #expect(result.recreatedSessionCount == 1)
        #expect(result.relinkedOperationCount == 1)
        #expect(result.enqueuedOperationCount == 2)
        #expect(result.enqueuedOperationIDs == [recreation.operationID, mineOp.id])
        #expect(result.updatedMetadata.pausedPendingOperations.map(\.id) == [sharedOp.id])
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            let newID = recreation.newSessionClientID
            let session = try #require(try ctx.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == newID })).first)
            #expect(session.serverID == nil)
            #expect(session.name == "Digest (Recovered from backup)")
            #expect(session.protocolClientIDs == [protocolID])
            #expect(session.projectServerIDs == [77])
            let note = try ctx.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == noteID })).first
            #expect(note?.sessionClientID == newID)
            let outbox = try ctx.fetch(FetchDescriptor<OutboxEntry>(sortBy: [SortDescriptor(\.sequence)]))
            #expect(outbox.map(\.operationType) == [OutboxOperationType.createSession.rawValue, OutboxOperationType.createTextAnnotation.rawValue])
            #expect(outbox.map(\.relatedClientID) == [newID, noteID])
        }
    }

    @Test func recreatingASessionUnderAnotherAccountNeedsTheSameApprovalAsItsNotes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-recreate-acct-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)
        let sessionID = UUID(), noteID = UUID()
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            let proto = CachedProtocol(clientID: UUID(), protocolTitle: "Draft", enabled: true)
            let section = CachedProtocolSection(clientID: UUID(), order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: UUID(), stepDescription: "Mix", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            ctx.insert(proto)
            ctx.insert(CachedSession(
                clientID: sessionID, serverID: 501, name: "Digest", enabled: true, isRunning: nil, status: "active",
                protocolClientIDs: [proto.clientID]
            ))
            ctx.insert(CachedStepAnnotation(clientID: noteID, sessionClientID: sessionID, stepClientID: step.clientID, annotationText: "Mixed", annotationType: "text"))
            try ctx.save()
        }
        let noteOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createTextAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: noteID,
            sequence: 1
        ))
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [noteOp],
            recordCounts: [:]
        )
        try metadata.save(forStoreURL: restoredStoreURL)
        let session = try autoreleasepool { () -> CachedSession in
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            return try #require(try ctx.fetch(FetchDescriptor<CachedSession>()).first)
        }
        let recreation = NotebookReconciliation.recreation(restoredID: restoredID, session: session)
        let relink = NotebookReconciliation.Relink(
            parentClientID: recreation.newSessionClientID,
            parent: NotebookReconciliation.ServerParent(type: "session", id: 501, needsChange: false),
            label: "New Session: \(recreation.name)",
            replacedParent: NotebookReconciliation.ServerParent(type: "session", id: 501, needsChange: true),
            recreation: recreation
        )
        let otherAccount = KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "john.doe")
        let targetStoreURL = root.appendingPathComponent(otherAccount.storeFileName)
        let pending = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: otherAccount,
            targetStoreURL: targetStoreURL,
            relinks: [noteOp.id: relink]
        )
        #expect(pending.candidates.map(\.disposition) == [.blockedAccountApproval, .blockedAccountApproval])
        #expect(Set(NotebookReconciliation.operationsNeedingAccountApproval(in: pending).map(\.id)) == [recreation.operationID, noteOp.id])

        let onlyNote = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: otherAccount,
            targetStoreURL: targetStoreURL,
            accountApprovedOperationIDs: [noteOp.id],
            relinks: [noteOp.id: relink]
        )
        #expect(onlyNote.candidates.map(\.disposition) == [.blockedAccountApproval, .blockedParentUnavailable])

        let approved = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: otherAccount,
            targetStoreURL: targetStoreURL,
            accountApprovedOperationIDs: [recreation.operationID, noteOp.id],
            relinks: [noteOp.id: relink]
        )
        #expect(approved.candidates.map(\.disposition) == [.ready, .ready])

        let afterNoteOnlyApproval = NotebookReconciliation.approvalCoverage(in: onlyNote, requestedOperationIDs: [noteOp.id])
        #expect(afterNoteOnlyApproval.uncovered.map(\.id) == [recreation.operationID])
        #expect(afterNoteOnlyApproval.replacement.map(\.id) == [recreation.operationID, noteOp.id])
        let whilePending = NotebookReconciliation.approvalCoverage(in: pending, requestedOperationIDs: [noteOp.id])
        #expect(whilePending.uncovered.map(\.id) == [recreation.operationID])
        #expect(whilePending.replacement.map(\.id) == [recreation.operationID, noteOp.id])
        #expect(NotebookReconciliation.approvalCoverage(in: approved, requestedOperationIDs: [recreation.operationID, noteOp.id]).uncovered.isEmpty)
    }

    @Test func copiesInstrumentUsagesAndFavouritesOnlyWhereTheyCanBeSent() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-usage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)
        let usageID = UUID(), favouriteID = UUID()
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            ctx.insert(CachedInstrumentUsage(clientID: usageID, instrumentServerID: 8, instrumentName: "Orbitrap", usageDescription: "Run", approved: false, maintenance: false))
            ctx.insert(CachedFavouriteMetadataOption(clientID: favouriteID, name: "organism", type: "characteristics", value: "human", labGroupID: 4, labGroupName: "Lab"))
            try ctx.save()
        }
        func op(_ type: OutboxOperationType, _ related: UUID, _ sequence: Int) throws -> PortablePendingOperationV1 {
            try PortablePendingOperationV1(exporting: OutboxEntry(operationType: type.rawValue, payloadJSON: Data("{}".utf8), relatedClientID: related, sequence: sequence))
        }
        let usageOp = try op(.createInstrumentUsage, usageID, 1)
        let favouriteOp = try op(.createFavouriteMetadataOption, favouriteID, 2)
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [usageOp, favouriteOp],
            recordCounts: [:]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let sameServer = KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "jane.doe")
        let sameStoreURL = root.appendingPathComponent(sameServer.storeFileName)
        let result = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: sameServer,
            targetStoreURL: sameStoreURL,
            approvedOperationIDs: [usageOp.id, favouriteOp.id]
        )
        #expect(result.enqueuedOperationCount == 2)
        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: NotebookStoreUpdates.liveStoreURL(for: sameStoreURL))]))
            #expect(try ctx.fetch(FetchDescriptor<CachedInstrumentUsage>()).map(\.clientID) == [usageID])
            let favourite = try ctx.fetch(FetchDescriptor<CachedFavouriteMetadataOption>()).first
            #expect(favourite?.clientID == favouriteID)
            #expect(favourite?.labGroupID == 4)
        }

        let otherServer = KnownInstance(label: "Other", baseURLString: "https://other.example.org", lastUsername: "jane.doe")
        let otherPlan = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: otherServer,
            targetStoreURL: root.appendingPathComponent(otherServer.storeFileName)
        )
        #expect(otherPlan.candidates.map(\.disposition) == [.blockedServerMismatch, .ready])
    }

    @Test func exportsARejectedOutboxEntryAsFailed() throws {
        let entry = OutboxEntry(
            operationType: OutboxOperationType.createSession.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: UUID(),
            sequence: 1
        )
        entry.status = OutboxEntryStatus.rejected.rawValue
        #expect(try PortablePendingOperationV1(exporting: entry).sourceState == .failed)
    }

    @Test func copiesOnlyNeverSyncedRecordsAndClearsForeignServerLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-synced-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let targetInstance = KnownInstance(label: "Other", baseURLString: "https://other.example.org", lastUsername: "someone")
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)

        let syncedSession = CachedSession(serverID: 501, name: "Synced", enabled: true, isRunning: nil, status: "active")
        let syncedAnnotation = CachedSessionAnnotation(sessionClientID: syncedSession.clientID, annotationText: "child of synced", annotationType: "text")
        let localSession = CachedSession(
            name: "Offline",
            enabled: true,
            isRunning: nil,
            status: "active",
            projectServerIDs: [42],
            ownerServerID: 7,
            editorServerIDs: [8]
        )
        let localAnnotation = CachedSessionAnnotation(sessionClientID: localSession.clientID, annotationText: "child of offline", annotationType: "text")

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)])
            let ctx = ModelContext(container)
            ctx.insert(syncedSession)
            ctx.insert(syncedAnnotation)
            ctx.insert(localSession)
            ctx.insert(localAnnotation)
            try ctx.save()
        }

        let blockedOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createTextAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: syncedAnnotation.clientID,
            sequence: 1
        ))
        let readyOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createTextAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: localAnnotation.clientID,
            sequence: 2
        ))
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "researcher",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [blockedOp, readyOp],
            recordCounts: [:]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let plan = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL
        )
        #expect(plan.newLocalRecordCount == 2)
        #expect(plan.candidates.first { $0.id == blockedOp.id }?.disposition == .blockedUnlinkedRecord)
        #expect(plan.candidates.first { $0.id == readyOp.id }?.disposition == .ready)

        let applied = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [blockedOp.id, readyOp.id]
        )
        #expect(applied.copiedRecordCount == 2)
        #expect(applied.skippedRecordCount == 2)
        #expect(applied.enqueuedOperationCount == 1)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)])
            let ctx = ModelContext(container)
            let sessions = try ctx.fetch(FetchDescriptor<CachedSession>())
            #expect(sessions.map(\.clientID) == [localSession.clientID])
            #expect(sessions.first?.serverID == nil)
            #expect(sessions.first?.projectServerIDs == nil)
            #expect(sessions.first?.ownerServerID == nil)
            #expect(sessions.first?.editorServerIDs == [])
            let annotations = try ctx.fetch(FetchDescriptor<CachedSessionAnnotation>())
            #expect(annotations.map(\.clientID) == [localAnnotation.clientID])
            #expect(try ctx.fetch(FetchDescriptor<OutboxEntry>()).map(\.relatedClientID) == [localAnnotation.clientID])
        }
    }

    @Test func blocksServerBoundOperationsOnDifferentServerAndFlagsCrossPlatformOperations() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-block-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let targetInstance = KnownInstance(label: "Other Server", baseURLString: "https://other.example.org/api/v1/")
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)])
            try ModelContext(container).save()
        }

        let serverDeleteOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.deleteStoredReagent.rawValue,
            payloadJSON: Data(#"{"serverID":99}"#.utf8),
            relatedClientID: UUID(),
            sequence: 1
        ))
        let missingUploadOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createStepImageAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: UUID(),
            sequence: 2
        ))
        let androidOp = try PortablePendingOperationV1.decode(line: Data(
            #"{"id":"00000000-0000-4000-8000-000000000009","sourcePlatform":"android","operation":"createSession","targetKind":"local","relatedId":"00000000-0000-4000-8000-000000000010","sourceState":"pending","dispatch":"paused","retryCount":0,"createdAtUnixMs":1700000000000,"sequence":"3"}"#.utf8
        ))

        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored source.example.org",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://source.example.org",
            sourceUsername: "user",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [serverDeleteOp, missingUploadOp, androidOp],
            recordCounts: ["pending_operations": 3]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let plan = try NotebookReconciliation.evaluate(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL
        )
        #expect(plan.serverMatch == .differentServer(source: "https://source.example.org", target: "https://other.example.org/api/v1/"))
        #expect(plan.candidates[0].disposition == .blockedServerMismatch)
        #expect(plan.candidates[1].disposition == .blockedMissingAttachment)
        #expect(plan.candidates[2].disposition == .unsupportedCrossPlatform(.android))

        let applied = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [serverDeleteOp.id, missingUploadOp.id, androidOp.id],
            discardedOperationIDs: [androidOp.id]
        )
        #expect(applied.enqueuedOperationCount == 0)
        #expect(applied.discardedOperationCount == 1)
        #expect(applied.updatedMetadata.pausedPendingOperations.count == 2)
    }

    @Test func reconciliationRemapsChecklistProgressForRecreatedSessionAndRenumberedSteps() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-reconcile-checklist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "cupcake-reconcile-checklist-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let checklistStore = BenchChecklistStore(defaults: defaults)

        let targetInstance = KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "jane.doe")
        let targetStoreURL = root.appendingPathComponent(targetInstance.storeFileName)
        let targetContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: targetInstance.storeFileName)
        let restoredID = UUID()
        let restoredStoreName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let restoredStoreURL = root.appendingPathComponent(restoredStoreName)
        let restoredContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: restoredStoreName)

        let protocolID = UUID()
        let restoredStepID = UUID()
        let targetStepID = UUID()
        let restoredStepReagentID = UUID()
        let targetStepReagentID = UUID()
        let unmappedStepID = UUID()
        let originalSessionID = UUID()
        let noteID = UUID()
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)

        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restoredStoreURL)]))
            let proto = CachedProtocol(clientID: protocolID, serverID: 9, protocolTitle: "Lysis", enabled: true)
            let sec = CachedProtocolSection(serverID: 19, order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: restoredStepID, serverID: 29, stepDescription: "Mix", order: 0, section: sec)
            let unmappedStep = CachedProtocolStep(clientID: unmappedStepID, serverID: 30, stepDescription: "Removed", order: 1, section: sec)
            proto.sections = [sec]
            sec.steps = [step, unmappedStep]
            let reagent = CachedReagent(serverID: 40, name: "Buffer", unit: "mL")
            let sr = CachedStepReagent(clientID: restoredStepReagentID, serverID: 50, stepClientID: restoredStepID, reagentClientID: reagent.clientID, quantity: 5)
            ctx.insert(proto)
            ctx.insert(reagent)
            ctx.insert(sr)
            ctx.insert(CachedSession(clientID: originalSessionID, serverID: 501, name: "Original", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9], protocolClientIDs: [protocolID]))
            ctx.insert(CachedStepAnnotation(clientID: noteID, sessionClientID: originalSessionID, stepClientID: restoredStepID, annotationText: "Done", annotationType: "text"))
            try ctx.save()
        }

        try autoreleasepool {
            let ctx = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetStoreURL)]))
            let proto = CachedProtocol(clientID: protocolID, serverID: 9, protocolTitle: "Lysis", enabled: true)
            let sec = CachedProtocolSection(serverID: 19, order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: targetStepID, serverID: 29, stepDescription: "Mix", order: 0, section: sec)
            proto.sections = [sec]
            sec.steps = [step]
            let reagent = CachedReagent(serverID: 40, name: "Buffer", unit: "mL")
            let sr = CachedStepReagent(clientID: targetStepReagentID, serverID: 50, stepClientID: targetStepID, reagentClientID: reagent.clientID, quantity: 5)
            ctx.insert(proto)
            ctx.insert(reagent)
            ctx.insert(sr)
            try ctx.save()
        }

        checklistStore.setStepCompleted(true, sessionClientID: originalSessionID, stepClientID: restoredStepID, contextKey: restoredContextKey)
        checklistStore.setStepCompleted(true, sessionClientID: originalSessionID, stepClientID: unmappedStepID, contextKey: restoredContextKey)
        checklistStore.setReagentCompleted(true, sessionClientID: originalSessionID, stepReagentClientID: restoredStepReagentID, contextKey: restoredContextKey)

        let recreatedSession = CachedSession(clientID: originalSessionID, serverID: 501, name: "Original", enabled: true, isRunning: nil, status: "active", protocolServerIDs: [9], protocolClientIDs: [protocolID])
        let recreation = NotebookReconciliation.recreation(restoredID: restoredID, session: recreatedSession)
        let noteOp = try PortablePendingOperationV1(exporting: OutboxEntry(
            operationType: OutboxOperationType.createTextAnnotation.rawValue,
            payloadJSON: Data("{}".utf8),
            relatedClientID: noteID,
            sequence: 1
        ))
        let relink = NotebookReconciliation.Relink(
            parentClientID: recreation.newSessionClientID,
            parent: .init(type: "session", id: 501, needsChange: false),
            label: "New Session: \(recreation.name)",
            replacedParent: .init(type: "session", id: 501, needsChange: true),
            recreation: recreation
        )
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Restored",
            storeFileName: restoredStoreName,
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.3.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [noteOp],
            recordCounts: ["pending_operations": 1]
        )
        try metadata.save(forStoreURL: restoredStoreURL)

        let applied = try NotebookReconciliation.apply(
            restoredMetadata: metadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            approvedOperationIDs: [recreation.operationID, noteOp.id],
            relinks: [noteOp.id: relink],
            checklistStore: checklistStore
        )
        #expect(applied.recreatedSessionCount == 1)
        #expect(checklistStore.isStepCompleted(sessionClientID: recreation.newSessionClientID, stepClientID: targetStepID, contextKey: targetContextKey) == true)
        #expect(checklistStore.isStepCompleted(sessionClientID: recreation.newSessionClientID, stepClientID: unmappedStepID, contextKey: targetContextKey) == false)
        #expect(checklistStore.isReagentCompleted(sessionClientID: recreation.newSessionClientID, stepReagentClientID: targetStepReagentID, contextKey: targetContextKey) == true)
    }
}
