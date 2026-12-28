import CryptoKit
import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

@MainActor
enum NotebookReconciliation {
    enum ServerIdentityMatch: Equatable {
        case exactMatch
        case sameServerDifferentAccount(sourceUser: String, targetUser: String)
        case standaloneSource
        case differentServer(source: String, target: String)

        var sharesServer: Bool {
            switch self {
            case .exactMatch, .sameServerDifferentAccount: return true
            case .standaloneSource, .differentServer: return false
            }
        }
    }

    enum OperationDisposition: Equatable {
        case ready
        case blockedServerMismatch
        case blockedMissingAttachment
        case blockedUnlinkedRecord
        case blockedAccountApproval
        case blockedParentUnavailable
        case unsupportedCrossPlatform(NotebookBackupPayload.Platform)
        case unsupportedOperation
    }

    struct Candidate: Identifiable, Equatable {
        let operation: PortablePendingOperationV1
        let disposition: OperationDisposition
        let reason: String
        var recreation: Recreation? = nil

        var id: String { operation.id }
        var isEligibleForReplay: Bool { disposition == .ready }
    }

    struct Plan: Equatable {
        let serverMatch: ServerIdentityMatch
        let candidates: [Candidate]
        let newLocalRecordCount: Int
    }

    struct ApplyResult: Equatable {
        let updatedMetadata: RestoredNotebookMetadata
        let copiedRecordCount: Int
        let skippedRecordCount: Int
        let copiedAttachmentCount: Int
        let enqueuedOperationCount: Int
        let discardedOperationCount: Int
        var relinkedOperationCount: Int = 0
        var recreatedSessionCount: Int = 0
        var enqueuedOperationIDs: [String] = []
    }

    private static let serverBoundOperations: Set<OutboxOperationType> = [
        .updateStoredReagent,
        .deleteStoredReagent,
        .createReagentAction,
        .createInstrumentUsage,
        .deleteFavouriteMetadataOption,
        .updateTranscriptionTerm,
        .deleteTranscriptionTerm,
        .updateMetadataColumnValue,
        .bulkUpdateMetadataColumnValues,
        .addMetadataColumn,
        .updateStorageObjectAccess,
        .syncTimeKeeperAction,
    ]

    private static let uploadOperations: Set<OutboxOperationType> = [
        .createStepAudioAnnotation,
        .createSessionAudioAnnotation,
        .createStepImageAnnotation,
        .createSessionImageAnnotation,
        .createStepVideoAnnotation,
        .createSessionVideoAnnotation,
        .createStepSketchAnnotation,
        .createSessionSketchAnnotation,
        .createInstrumentJobFileNote,
        .attachLocalSdrfToJob,
    ]

    static func classifyServerMatch(
        sourceBaseURL: String?,
        sourceUsername: String?,
        targetBaseURL: String,
        targetUsername: String?
    ) -> ServerIdentityMatch {
        guard let sourceBaseURL, !sourceBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .standaloneSource
        }
        let normalizedSource = normalizeServerURL(sourceBaseURL)
        let normalizedTarget = normalizeServerURL(targetBaseURL)
        guard normalizedSource == normalizedTarget else {
            return .differentServer(source: sourceBaseURL, target: targetBaseURL)
        }
        let srcUser = sourceUsername?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tgtUser = targetUsername?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if srcUser.isEmpty || tgtUser.isEmpty || srcUser.caseInsensitiveCompare(tgtUser) != .orderedSame {
            return .sameServerDifferentAccount(sourceUser: srcUser, targetUser: tgtUser)
        }
        return .exactMatch
    }

    struct ServerParent: Hashable {
        let type: String
        let id: Int64
        let needsChange: Bool
    }

    struct ParentBlock: Equatable {
        let parent: ServerParent
        let reason: String
    }

    struct Recreation: Equatable {
        let originalSessionClientID: UUID
        let newSessionClientID: UUID
        let operationID: String
        let name: String
    }

    struct Relink: Equatable {
        let parentClientID: UUID
        let parent: ServerParent
        let label: String
        let replacedParent: ServerParent
        var recreation: Recreation? = nil
    }

    struct RelinkOption: Identifiable, Equatable {
        let parentClientID: UUID
        let parent: ServerParent
        let label: String
        var recreation: Recreation? = nil
        var requiredParents: [ServerParent] = []
        var requiredOwnerID: Int64? = nil

        var id: UUID { parentClientID }

        var checkedParents: [ServerParent] { recreation == nil ? [parent] : requiredParents }

        var availabilityItems: [ServerParent] { recreation == nil ? [parent] : requiredParents + [parent] }
    }

    static let recoveredSessionSuffix = " (Recovered from backup)"

    static func recreation(restoredID: UUID, session: CachedSession) -> Recreation {
        func derivedID(_ purpose: String) -> UUID {
            var bytes = Array(SHA256.hash(data: Data("\(purpose):\(restoredID.uuidString.lowercased()):\(session.clientID.uuidString.lowercased())".utf8)).prefix(16))
            bytes[6] = (bytes[6] & 0x0f) | 0x50
            bytes[8] = (bytes[8] & 0x3f) | 0x80
            return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                               bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
        }
        let baseName = session.name?.isEmpty == false ? session.name! : "Session"
        return Recreation(
            originalSessionClientID: session.clientID,
            newSessionClientID: derivedID("recreated-session"),
            operationID: derivedID("recreate-session-operation").uuidString.lowercased(),
            name: baseName + recoveredSessionSuffix
        )
    }

    private static func recreationOption(
        blockedSessionID: Int64,
        restoredID: UUID,
        restored: ModelContext,
        target: ModelContext
    ) throws -> RelinkOption? {
        guard let session = try restored.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.serverID == blockedSessionID })).first,
              let backupUserID = try restored.fetch(FetchDescriptor<InstanceMetadata>()).first?.currentUserID else { return nil }
        var required: [ServerParent] = []
        for protocolClientID in session.protocolClientIDs {
            let original = try restored.fetch(FetchDescriptor<CachedProtocol>(predicate: #Predicate { $0.clientID == protocolClientID })).first
            guard let protocolServerID = original?.serverID else { continue }
            let inTarget = try target.fetchCount(FetchDescriptor<CachedProtocol>(predicate: #Predicate { $0.clientID == protocolClientID })) > 0
            guard inTarget else { return nil }
            required.append(ServerParent(type: "protocol", id: protocolServerID, needsChange: false))
        }
        let recreation = recreation(restoredID: restoredID, session: session)
        return RelinkOption(
            parentClientID: recreation.newSessionClientID,
            parent: ServerParent(type: "session", id: blockedSessionID, needsChange: false),
            label: "New Session: \(recreation.name)",
            recreation: recreation,
            requiredParents: required,
            requiredOwnerID: backupUserID
        )
    }

    static func parentBlocks(
        parents: [String: [ServerParent]],
        availability: [ResourceAvailabilityDTO]
    ) -> [String: ParentBlock] {
        var byKey: [String: ResourceAvailabilityDTO] = [:]
        for row in availability {
            byKey["\(row.type):\(row.id)"] = row
        }
        var blocks: [String: ParentBlock] = [:]
        for (operationID, operationParents) in parents {
            for parent in operationParents {
                guard let row = byKey["\(parent.type):\(parent.id)"], let reason = parentBlockReason(parent, row) else { continue }
                blocks[operationID] = ParentBlock(parent: parent, reason: reason)
                break
            }
        }
        return blocks
    }

    static func parentBlockReasons(
        parents: [String: [ServerParent]],
        availability: [ResourceAvailabilityDTO]
    ) -> [String: String] {
        parentBlocks(parents: parents, availability: availability).mapValues(\.reason)
    }

    static func gatedForParents(_ plan: Plan, blockReasons: [String: String]) -> Plan {
        guard !blockReasons.isEmpty else { return plan }
        let candidates = plan.candidates.map { candidate -> Candidate in
            let gateable: [OperationDisposition] = [.ready, .blockedAccountApproval, .blockedUnlinkedRecord]
            guard gateable.contains(candidate.disposition), let reason = blockReasons[candidate.id] else { return candidate }
            return Candidate(operation: candidate.operation, disposition: .blockedParentUnavailable, reason: reason, recreation: candidate.recreation)
        }
        return Plan(serverMatch: plan.serverMatch, candidates: candidates, newLocalRecordCount: plan.newLocalRecordCount)
    }

    static func relinkableParentType(for operation: PortablePendingOperationV1, blockedBy parent: ServerParent) -> String? {
        guard let type = OutboxOperationType(rawValue: operation.operation) else { return nil }
        switch (type, parent.type) {
        case (.createTextAnnotation, "session"), (.createStepAudioAnnotation, "session"), (.createStepImageAnnotation, "session"),
             (.createStepVideoAnnotation, "session"), (.createStepSketchAnnotation, "session"),
             (.createSessionAudioAnnotation, "session"), (.createSessionImageAnnotation, "session"),
             (.createSessionVideoAnnotation, "session"), (.createSessionSketchAnnotation, "session"),
             (.createSessionTextAnnotation, "session"):
            return "session"
        case (.createReagentAction, "stored_reagent"):
            return "stored_reagent"
        case (.createInstrumentJob, "project"):
            return "project"
        default:
            return nil
        }
    }

    static func relinkOptions(
        for operation: PortablePendingOperationV1,
        blockedBy parent: ServerParent,
        restoredStoreURL: URL,
        targetStoreURL: URL,
        restoredID: UUID? = nil
    ) throws -> [RelinkOption] {
        guard let parentType = relinkableParentType(for: operation, blockedBy: parent),
              let relatedID = UUID(uuidString: operation.relatedId) else { return [] }
        let targetURL = NotebookStoreUpdates.liveStoreURL(for: targetStoreURL)
        guard FileManager.default.fileExists(atPath: targetURL.path) else { return [] }
        var options: [RelinkOption] = []
        var recreationOptions: [RelinkOption] = []
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let restored = ModelContext(try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: NotebookStoreUpdates.liveStoreURL(for: restoredStoreURL))]
            ))
            let target = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetURL)]))
            switch parentType {
            case "session":
                var requiredProtocol: Int64?
                if let note = try restored.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == relatedID })).first {
                    let stepID = note.stepClientID
                    let step = try restored.fetch(FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.clientID == stepID })).first
                    guard let protocolServerID = step?.section?.protocolModel?.serverID else { return }
                    requiredProtocol = protocolServerID
                }
                if let restoredID, let option = try recreationOption(
                    blockedSessionID: parent.id,
                    restoredID: restoredID,
                    restored: restored,
                    target: target
                ) {
                    recreationOptions.append(option)
                }
                for session in try target.fetch(FetchDescriptor<CachedSession>()) {
                    guard let serverID = session.serverID, serverID != parent.id else { continue }
                    if let requiredProtocol, !session.protocolServerIDs.contains(requiredProtocol) { continue }
                    options.append(RelinkOption(
                        parentClientID: session.clientID,
                        parent: ServerParent(type: "session", id: serverID, needsChange: true),
                        label: session.name?.isEmpty == false ? session.name! : "Session \(serverID)"
                    ))
                }
            case "stored_reagent":
                for stored in try target.fetch(FetchDescriptor<CachedStoredReagent>()) {
                    guard let serverID = stored.serverID, serverID != parent.id else { continue }
                    let name = stored.reagentName ?? "Stored reagent \(serverID)"
                    options.append(RelinkOption(
                        parentClientID: stored.clientID,
                        parent: ServerParent(type: "stored_reagent", id: serverID, needsChange: true),
                        label: stored.barcode.map { "\(name) (\($0))" } ?? name
                    ))
                }
            case "project":
                for project in try target.fetch(FetchDescriptor<CachedProject>()) {
                    guard let serverID = project.serverID, serverID != parent.id else { continue }
                    options.append(RelinkOption(
                        parentClientID: project.clientID,
                        parent: ServerParent(type: "project", id: serverID, needsChange: false),
                        label: project.projectName
                    ))
                }
            default:
                break
            }
        }
        return recreationOptions + options.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    static func confirmedRelinkOptions(
        _ options: [RelinkOption],
        availability: [ResourceAvailabilityDTO],
        ownerMustBeConfirmed: Bool = true
    ) -> [RelinkOption] {
        var byKey: [String: ResourceAvailabilityDTO] = [:]
        for row in availability {
            byKey["\(row.type):\(row.id)"] = row
        }
        return options.filter { option in
            if option.recreation != nil, ownerMustBeConfirmed {
                guard let owner = byKey["\(option.parent.type):\(option.parent.id)"]?.ownerId,
                      owner == option.requiredOwnerID else { return false }
            }
            return option.checkedParents.allSatisfy { parent in
                guard let row = byKey["\(parent.type):\(parent.id)"], row.isAvailable else { return false }
                return !parent.needsChange || row.canChange
            }
        }
    }

    private static func parentOverrides(
        _ relinks: [String: Relink],
        operations: [PortablePendingOperationV1]
    ) -> [UUID: UUID] {
        var overrides: [UUID: UUID] = [:]
        for operation in operations {
            guard let relink = relinks[operation.id], let relatedID = UUID(uuidString: operation.relatedId) else { continue }
            overrides[relatedID] = relink.parentClientID
        }
        return overrides
    }

    private static func parentBlockReason(_ parent: ServerParent, _ row: ResourceAvailabilityDTO) -> String? {
        let kind = parentKindNames[parent.type] ?? "record"
        if row.isDeleted {
            let date = row.deletedDate.map { $0.formatted(date: .abbreviated, time: .omitted) }
            let who = row.deletedBy.map { " by \($0)" } ?? ""
            if let date {
                return "The \(kind) this change belongs to was deleted on \(date)\(who)."
            }
            return "The \(kind) this change belongs to was deleted\(who)."
        }
        if !row.isAvailable {
            return "The \(kind) this change belongs to is no longer available to you."
        }
        if parent.needsChange && !row.canChange {
            return "You can no longer add to the \(kind) this change belongs to."
        }
        return nil
    }

    private static let parentKindNames: [String: String] = [
        "project": "project",
        "protocol": "protocol",
        "section": "protocol section",
        "step": "protocol step",
        "step_reagent": "step reagent",
        "session": "session",
        "time_keeper": "timer",
        "reagent": "reagent",
        "stored_reagent": "stored reagent",
        "instrument": "instrument",
        "instrument_job": "instrument job",
    ]

    static func serverParents(
        of operations: [PortablePendingOperationV1],
        restoredStoreURL: URL
    ) throws -> [String: [ServerParent]] {
        var result: [String: [ServerParent]] = [:]
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: NotebookStoreUpdates.liveStoreURL(for: restoredStoreURL))]
            )
            let ctx = ModelContext(container)
            var refs: [UUID: (type: String, id: Int64)] = [:]
            func index<T: PersistentModel>(_ rows: [T], _ type: String, _ key: (T) -> (UUID, Int64?)) {
                for row in rows {
                    let (clientID, serverID) = key(row)
                    if let serverID { refs[clientID] = (type, serverID) }
                }
            }
            let sections = try ctx.fetch(FetchDescriptor<CachedProtocolSection>())
            let steps = try ctx.fetch(FetchDescriptor<CachedProtocolStep>())
            let sessions = try ctx.fetch(FetchDescriptor<CachedSession>())
            let stepReagents = try ctx.fetch(FetchDescriptor<CachedStepReagent>())
            let storedReagents = try ctx.fetch(FetchDescriptor<CachedStoredReagent>())
            let timeKeepers = try ctx.fetch(FetchDescriptor<CachedTimeKeeper>())
            let jobs = try ctx.fetch(FetchDescriptor<CachedInstrumentJob>())
            let stepAnnotations = try ctx.fetch(FetchDescriptor<CachedStepAnnotation>())
            let sessionAnnotations = try ctx.fetch(FetchDescriptor<CachedSessionAnnotation>())
            let reagentActions = try ctx.fetch(FetchDescriptor<CachedReagentAction>())
            let usages = try ctx.fetch(FetchDescriptor<CachedInstrumentUsage>())
            let jobNotes = try ctx.fetch(FetchDescriptor<CachedInstrumentJobNote>())
            index(try ctx.fetch(FetchDescriptor<CachedProject>()), "project") { ($0.clientID, $0.serverID) }
            index(jobs, "instrument_job") { ($0.clientID, $0.serverID) }
            index(try ctx.fetch(FetchDescriptor<CachedProtocol>()), "protocol") { ($0.clientID, $0.serverID) }
            index(try ctx.fetch(FetchDescriptor<CachedReagent>()), "reagent") { ($0.clientID, $0.serverID) }
            index(sections, "section") { ($0.clientID, $0.serverID) }
            index(steps, "step") { ($0.clientID, $0.serverID) }
            index(sessions, "session") { ($0.clientID, $0.serverID) }
            index(stepReagents, "step_reagent") { ($0.clientID, $0.serverID) }
            index(storedReagents, "stored_reagent") { ($0.clientID, $0.serverID) }
            index(timeKeepers, "time_keeper") { ($0.clientID, $0.serverID) }

            func byID<T>(_ rows: [T], _ key: (T) -> UUID) -> [UUID: T] {
                Dictionary(rows.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
            }
            let sectionByID = byID(sections) { $0.clientID }
            let stepByID = byID(steps) { $0.clientID }
            let sessionByID = byID(sessions) { $0.clientID }
            let stepReagentByID = byID(stepReagents) { $0.clientID }
            let storedReagentByID = byID(storedReagents) { $0.clientID }
            let timeKeeperByID = byID(timeKeepers) { $0.clientID }
            let jobByID = byID(jobs) { $0.clientID }
            let stepAnnotationByID = byID(stepAnnotations) { $0.clientID }
            let sessionAnnotationByID = byID(sessionAnnotations) { $0.clientID }
            let jobNoteByID = byID(jobNotes) { $0.clientID }
            let reagentActionByID = byID(reagentActions) { $0.clientID }
            let usageByID = byID(usages) { $0.clientID }

            for op in operations {
                guard let type = OutboxOperationType(rawValue: op.operation), let id = UUID(uuidString: op.relatedId) else { continue }
                var parents: [ServerParent] = []
                func link(_ clientID: UUID?, change: Bool) {
                    guard let clientID, let ref = refs[clientID] else { return }
                    parents.append(ServerParent(type: ref.type, id: ref.id, needsChange: change))
                }
                func server(_ type: String, _ serverID: Int64?, change: Bool) {
                    guard let serverID else { return }
                    parents.append(ServerParent(type: type, id: serverID, needsChange: change))
                }
                switch type {
                case .createSection:
                    link(sectionByID[id]?.protocolModel?.clientID, change: true)
                case .createStep:
                    link(stepByID[id]?.section?.clientID, change: true)
                case .createSession:
                    for protocolID in sessionByID[id]?.protocolServerIDs ?? [] {
                        server("protocol", protocolID, change: false)
                    }
                case .createStepReagent:
                    link(stepReagentByID[id]?.stepClientID, change: true)
                    link(stepReagentByID[id]?.reagentClientID, change: false)
                case .createTextAnnotation, .createStepAudioAnnotation, .createStepImageAnnotation,
                     .createStepVideoAnnotation, .createStepSketchAnnotation:
                    link(stepAnnotationByID[id]?.sessionClientID, change: true)
                    link(stepAnnotationByID[id]?.stepClientID, change: false)
                case .createSessionAudioAnnotation, .createSessionImageAnnotation,
                     .createSessionVideoAnnotation, .createSessionSketchAnnotation, .createSessionTextAnnotation:
                    link(sessionAnnotationByID[id]?.sessionClientID, change: true)
                case .setSessionAnnotationMetadataValue:
                    link(sessionAnnotationByID[id]?.sessionClientID, change: true)
                case .createStoredReagent:
                    link(storedReagentByID[id]?.reagentClientID, change: false)
                case .updateStoredReagent, .deleteStoredReagent:
                    link(id, change: true)
                case .createReagentAction:
                    link(reagentActionByID[id]?.storedReagentClientID, change: true)
                case .createInstrumentJob:
                    link(jobByID[id]?.projectClientID, change: false)
                    server("instrument", jobByID[id]?.instrumentServerID, change: false)
                case .createInstrumentUsage:
                    server("instrument", usageByID[id]?.instrumentServerID, change: true)
                case .createInstrumentJobTextNote, .createInstrumentJobFileNote:
                    link(jobNoteByID[id]?.instrumentJobClientID, change: false)
                case .syncTimeKeeperAction:
                    link(id, change: true)
                    link(timeKeeperByID[id]?.sessionClientID, change: true)
                    link(timeKeeperByID[id]?.stepClientID, change: false)
                default:
                    break
                }
                if !parents.isEmpty {
                    result[op.id] = parents
                }
            }
        }
        return result
    }

    static let accountApprovalReason = "Made under another account. A staff member must approve this change before it can be sent."

    static func gatedForAccount(_ plan: Plan, accountApprovedOperationIDs: Set<String>) -> Plan {
        guard case .sameServerDifferentAccount = plan.serverMatch else { return plan }
        let candidates = plan.candidates.map { candidate -> Candidate in
            guard candidate.disposition == .ready, !accountApprovedOperationIDs.contains(candidate.id) else { return candidate }
            return Candidate(
                operation: candidate.operation,
                disposition: .blockedAccountApproval,
                reason: accountApprovalReason,
                recreation: candidate.recreation
            )
        }
        return Plan(serverMatch: plan.serverMatch, candidates: candidates, newLocalRecordCount: plan.newLocalRecordCount)
    }

    static func operationsNeedingAccountApproval(in plan: Plan) -> [PortablePendingOperationV1] {
        plan.candidates.filter { $0.disposition == .blockedAccountApproval }.map(\.operation)
    }

    static func approvalCoverage(
        in plan: Plan,
        requestedOperationIDs: [String]
    ) -> (uncovered: [PortablePendingOperationV1], replacement: [PortablePendingOperationV1]) {
        let requested = Set(requestedOperationIDs)
        let uncovered = operationsNeedingAccountApproval(in: plan).filter { !requested.contains($0.id) }
        let uncoveredIDs = Set(uncovered.map(\.id))
        let replacement = plan.candidates.map(\.operation).filter { requested.contains($0.id) || uncoveredIDs.contains($0.id) }
        return (uncovered, replacement)
    }

    static func recreations(in relinks: [String: Relink]) -> [Recreation] {
        var seen: Set<String> = []
        return relinks.values.compactMap(\.recreation)
            .sorted { $0.operationID < $1.operationID }
            .filter { seen.insert($0.operationID).inserted }
    }

    private static func recreationCandidate(_ recreation: Recreation, sourcePlatform: NotebookBackupPayload.Platform) -> Candidate {
        Candidate(
            operation: PortablePendingOperationV1(
                id: recreation.operationID,
                sourcePlatform: sourcePlatform,
                operation: OutboxOperationType.createSession.rawValue,
                targetKind: .local,
                relatedId: recreation.newSessionClientID.uuidString.lowercased(),
                payloadBase64: nil,
                sourceState: .pending,
                dispatch: .paused,
                retryCount: 0,
                createdAtUnixMs: 0,
                sequence: "0"
            ),
            disposition: .ready,
            reason: "Creates the new session \"\(recreation.name)\" from the backed-up copy, for the changes moved to it.",
            recreation: recreation
        )
    }

    private static func gatedForRecreations(_ plan: Plan, relinks: [String: Relink]) -> Plan {
        let readyRecreations = Set(plan.candidates.filter { $0.recreation != nil && $0.isEligibleForReplay }.map(\.id))
        let candidates = plan.candidates.map { candidate -> Candidate in
            guard candidate.disposition == .ready,
                  let recreation = relinks[candidate.id]?.recreation,
                  !readyRecreations.contains(recreation.operationID) else { return candidate }
            return Candidate(
                operation: candidate.operation,
                disposition: .blockedParentUnavailable,
                reason: "Waits for the new session \"\(recreation.name)\", which cannot be created yet."
            )
        }
        return Plan(serverMatch: plan.serverMatch, candidates: candidates, newLocalRecordCount: plan.newLocalRecordCount)
    }

    static func evaluate(
        restoredMetadata: RestoredNotebookMetadata,
        restoredStoreURL: URL,
        targetInstance: KnownInstance,
        targetStoreURL: URL,
        accountApprovedOperationIDs: Set<String> = [],
        parentBlockReasons: [String: String] = [:],
        relinks: [String: Relink] = [:]
    ) throws -> Plan {
        let serverMatch = classifyServerMatch(
            sourceBaseURL: restoredMetadata.sourceBaseURL,
            sourceUsername: restoredMetadata.sourceUsername,
            targetBaseURL: targetInstance.baseURLString,
            targetUsername: targetInstance.lastUsername
        )
        let restoredContextKey = restoredMetadata.summary.attachmentContextKey

        var restoredAnnotationFiles: [String: String] = [:]
        var selection = CopySelection()
        let overrides = parentOverrides(relinks, operations: restoredMetadata.pausedPendingOperations)
        let recreationList = serverMatch.sharesServer ? recreations(in: relinks) : []
        let recreatedIDs = Set(recreationList.map(\.newSessionClientID))
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: NotebookStoreUpdates.liveStoreURL(for: restoredStoreURL))]
            )
            let ctx = ModelContext(container)
            for ann in try ctx.fetch(FetchDescriptor<CachedStepAnnotation>()) {
                if let file = ann.pendingFileName {
                    restoredAnnotationFiles[ann.clientID.uuidString.lowercased()] = file
                }
            }
            for ann in try ctx.fetch(FetchDescriptor<CachedSessionAnnotation>()) {
                if let file = ann.pendingFileName {
                    restoredAnnotationFiles[ann.clientID.uuidString.lowercased()] = file
                }
            }
            for note in try ctx.fetch(FetchDescriptor<CachedInstrumentJobNote>()) {
                if let file = note.pendingFileName {
                    restoredAnnotationFiles[note.clientID.uuidString.lowercased()] = file
                }
            }
            let targetURL = NotebookStoreUpdates.liveStoreURL(for: targetStoreURL)
            if FileManager.default.fileExists(atPath: targetURL.path) {
                let targetContainer = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: targetURL)])
                selection = try selectRecordsToCopy(
                    from: ctx,
                    to: ModelContext(targetContainer),
                    overrides: overrides,
                    sharesServer: serverMatch.sharesServer,
                    extraPresent: recreatedIDs
                )
            } else {
                selection = try selectRecordsToCopy(
                    from: ctx,
                    to: nil,
                    overrides: overrides,
                    sharesServer: serverMatch.sharesServer,
                    extraPresent: recreatedIDs
                )
            }
        }

        let recreationCandidates = recreationList.map { recreationCandidate($0, sourcePlatform: restoredMetadata.sourcePlatform) }
        let candidates = recreationCandidates + restoredMetadata.pausedPendingOperations.map { op -> Candidate in
            let candidate = classifyOperation(
                op,
                serverMatch: serverMatch,
                restoredContextKey: restoredContextKey,
                restoredAnnotationFiles: restoredAnnotationFiles,
                selection: selection
            )
            guard let relink = relinks[op.id], candidate.disposition == .ready else { return candidate }
            return Candidate(operation: op, disposition: .ready, reason: "Moves to \(relink.label).")
        }
        let accountGated = gatedForAccount(
            Plan(serverMatch: serverMatch, candidates: candidates, newLocalRecordCount: selection.toCopy.count),
            accountApprovedOperationIDs: accountApprovedOperationIDs
        )
        return gatedForRecreations(gatedForParents(accountGated, blockReasons: parentBlockReasons), relinks: relinks)
    }

    static func apply(
        restoredMetadata: RestoredNotebookMetadata,
        restoredStoreURL: URL,
        targetInstance: KnownInstance,
        targetStoreURL: URL,
        approvedOperationIDs: Set<String>,
        discardedOperationIDs: Set<String> = [],
        accountApprovedOperationIDs: Set<String> = [],
        parentBlockReasons: [String: String] = [:],
        relinks: [String: Relink] = [:],
        checklistStore: BenchChecklistStore = .shared
    ) throws -> ApplyResult {
        let plan = try evaluate(
            restoredMetadata: restoredMetadata,
            restoredStoreURL: restoredStoreURL,
            targetInstance: targetInstance,
            targetStoreURL: targetStoreURL,
            accountApprovedOperationIDs: accountApprovedOperationIDs,
            parentBlockReasons: parentBlockReasons,
            relinks: relinks
        )
        let eligibleByID = Dictionary(
            uniqueKeysWithValues: plan.candidates.filter(\.isEligibleForReplay).map { ($0.id, $0.operation) }
        )
        let recreationsToCreate = plan.candidates.compactMap { candidate -> Recreation? in
            guard let recreation = candidate.recreation, candidate.isEligibleForReplay,
                  approvedOperationIDs.contains(candidate.id) else { return nil }
            return recreation
        }
        let createdRecreationIDs = Set(recreationsToCreate.map(\.operationID))
        let toEnqueue = restoredMetadata.pausedPendingOperations.filter { op in
            guard approvedOperationIDs.contains(op.id), eligibleByID[op.id] != nil else { return false }
            guard let recreation = relinks[op.id]?.recreation else { return true }
            return createdRecreationIDs.contains(recreation.operationID)
        }

        let restoredContextKey = restoredMetadata.summary.attachmentContextKey
        let targetContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: targetInstance.storeFileName)

        var copiedRecords = 0
        var copiedAttachments = 0
        var enqueuedCount = 0
        var enqueuedIDs: [String] = []

        var skippedRecords = 0
        var relinkedCount = 0
        var recreatedCount = 0

        let hasRestoredChecklistProgress = !checklistStore.sessions(for: restoredContextKey).isEmpty

        if !toEnqueue.isEmpty || !recreationsToCreate.isEmpty || plan.newLocalRecordCount > 0 || hasRestoredChecklistProgress {
            try autoreleasepool {
                let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
                let sourceContainer = try ModelContainer(
                    for: schema,
                    configurations: [ModelConfiguration(schema: schema, url: NotebookStoreUpdates.liveStoreURL(for: restoredStoreURL))]
                )
                let targetContainer = try ModelContainer(
                    for: schema,
                    configurations: [ModelConfiguration(schema: schema, url: NotebookStoreUpdates.liveStoreURL(for: targetStoreURL))]
                )
                let sourceCtx = ModelContext(sourceContainer)
                let targetCtx = ModelContext(targetContainer)

                let enqueuedRelinks = relinks.filter { relink in toEnqueue.contains { $0.id == relink.key } }
                let overrides = parentOverrides(enqueuedRelinks, operations: toEnqueue)
                let selection = try selectRecordsToCopy(
                    from: sourceCtx,
                    to: targetCtx,
                    overrides: overrides,
                    sharesServer: plan.serverMatch.sharesServer,
                    extraPresent: Set(recreationsToCreate.map(\.newSessionClientID))
                )
                skippedRecords = selection.skippedCount
                let (recordsCopied, attachmentsCopied) = try copyMissingLocalRecords(
                    from: sourceCtx,
                    to: targetCtx,
                    selection: selection,
                    keepServerReferences: plan.serverMatch.sharesServer,
                    sourceContextKey: restoredContextKey,
                    targetContextKey: targetContextKey,
                    overrides: overrides
                )
                try applyOverridesToExistingRecords(overrides, in: targetCtx, skipping: selection.toCopy)
                relinkedCount = enqueuedRelinks.count
                copiedRecords = recordsCopied
                copiedAttachments = attachmentsCopied

                let existingOutbox = try targetCtx.fetch(FetchDescriptor<OutboxEntry>())
                var existingOutboxIDs = Set(existingOutbox.map(\.id))
                var nextSequence = (existingOutbox.map(\.sequence).max() ?? 0) + 1

                for recreation in recreationsToCreate {
                    guard let entryID = UUID(uuidString: recreation.operationID),
                          existingOutboxIDs.insert(entryID).inserted,
                          try insertRecreatedSession(recreation, from: sourceCtx, into: targetCtx) else { continue }
                    targetCtx.insert(OutboxEntry(
                        id: entryID,
                        operationType: OutboxOperationType.createSession.rawValue,
                        payloadJSON: Data("{}".utf8),
                        relatedClientID: recreation.newSessionClientID,
                        status: OutboxEntryStatus.pending.rawValue,
                        retryCount: 0,
                        lastError: nil,
                        createdAt: Date(),
                        sequence: nextSequence
                    ))
                    nextSequence += 1
                    enqueuedCount += 1
                    enqueuedIDs.append(recreation.operationID)
                    recreatedCount += 1
                }

                for op in toEnqueue {
                    guard let entryID = UUID(uuidString: op.id),
                          let relatedID = UUID(uuidString: op.relatedId),
                          existingOutboxIDs.insert(entryID).inserted else { continue }
                    let payload = op.payloadBase64.flatMap { Data(base64Encoded: $0) } ?? Data("{}".utf8)
                    targetCtx.insert(OutboxEntry(
                        id: entryID,
                        operationType: op.operation,
                        payloadJSON: payload,
                        relatedClientID: relatedID,
                        status: OutboxEntryStatus.pending.rawValue,
                        retryCount: 0,
                        lastError: nil,
                        createdAt: Date(timeIntervalSince1970: Double(op.createdAtUnixMs) / 1_000.0),
                        sequence: nextSequence
                    ))
                    nextSequence += 1
                    enqueuedCount += 1
                    enqueuedIDs.append(op.id)
                }
                try targetCtx.save()
                if hasRestoredChecklistProgress {
                    try transferChecklistProgress(
                        from: sourceCtx,
                        to: targetCtx,
                        sourceContextKey: restoredContextKey,
                        targetContextKey: targetContextKey,
                        recreations: recreationsToCreate,
                        sharesServer: plan.serverMatch.sharesServer,
                        checklistStore: checklistStore
                    )
                }
            }
        }

        let removedIDs = Set(toEnqueue.map(\.id)).union(discardedOperationIDs)
        let remainingOps = restoredMetadata.pausedPendingOperations.filter { !removedIDs.contains($0.id) }
        let updatedMetadata = withPausedOperations(remainingOps, from: restoredMetadata)
        try updatedMetadata.save(forStoreURL: restoredStoreURL)

        let actualDiscarded = discardedOperationIDs.subtracting(Set(toEnqueue.map(\.id))).filter { id in
            restoredMetadata.pausedPendingOperations.contains { $0.id == id }
        }.count

        return ApplyResult(
            updatedMetadata: updatedMetadata,
            copiedRecordCount: copiedRecords,
            skippedRecordCount: skippedRecords,
            copiedAttachmentCount: copiedAttachments,
            enqueuedOperationCount: enqueuedCount,
            discardedOperationCount: actualDiscarded,
            relinkedOperationCount: relinkedCount,
            recreatedSessionCount: recreatedCount,
            enqueuedOperationIDs: enqueuedIDs
        )
    }

    private static func transferChecklistProgress(
        from source: ModelContext,
        to target: ModelContext,
        sourceContextKey: String,
        targetContextKey: String,
        recreations: [Recreation],
        sharesServer: Bool,
        checklistStore: BenchChecklistStore
    ) throws {
        let sourceProgressBySession = checklistStore.sessions(for: sourceContextKey)
        guard !sourceProgressBySession.isEmpty else { return }

        let targetSteps = try target.fetch(FetchDescriptor<CachedProtocolStep>())
        let targetStepClientIDs = Set(targetSteps.map { $0.clientID.uuidString.lowercased() })
        var targetStepIDByServerID: [Int64: String] = [:]
        for step in targetSteps {
            if let serverID = step.serverID {
                targetStepIDByServerID[serverID] = step.clientID.uuidString.lowercased()
            }
        }

        let sourceSteps = try source.fetch(FetchDescriptor<CachedProtocolStep>())
        var sourceStepServerIDByClientID: [String: Int64] = [:]
        for step in sourceSteps {
            if let serverID = step.serverID {
                sourceStepServerIDByClientID[step.clientID.uuidString.lowercased()] = serverID
            }
        }

        let targetReagents = try target.fetch(FetchDescriptor<CachedStepReagent>())
        let targetReagentClientIDs = Set(targetReagents.map { $0.clientID.uuidString.lowercased() })
        var targetReagentIDByServerID: [Int64: String] = [:]
        for reagent in targetReagents {
            if let serverID = reagent.serverID {
                targetReagentIDByServerID[serverID] = reagent.clientID.uuidString.lowercased()
            }
        }

        let sourceReagents = try source.fetch(FetchDescriptor<CachedStepReagent>())
        var sourceReagentServerIDByClientID: [String: Int64] = [:]
        for reagent in sourceReagents {
            if let serverID = reagent.serverID {
                sourceReagentServerIDByClientID[reagent.clientID.uuidString.lowercased()] = serverID
            }
        }

        func remapStepID(_ rawID: String) -> String? {
            let lowered = rawID.lowercased()
            if targetStepClientIDs.contains(lowered) { return lowered }
            if sharesServer,
               let serverID = sourceStepServerIDByClientID[lowered],
               let mapped = targetStepIDByServerID[serverID] {
                return mapped
            }
            return nil
        }

        func remapReagentID(_ rawID: String) -> String? {
            let lowered = rawID.lowercased()
            if targetReagentClientIDs.contains(lowered) { return lowered }
            if sharesServer,
               let serverID = sourceReagentServerIDByClientID[lowered],
               let mapped = targetReagentIDByServerID[serverID] {
                return mapped
            }
            return nil
        }

        func remapProgress(_ progress: BenchSessionChecklistProgress) -> BenchSessionChecklistProgress {
            BenchSessionChecklistProgress(
                completedStepIDs: Set(progress.completedStepIDs.compactMap(remapStepID)),
                completedReagentIDs: Set(progress.completedReagentIDs.compactMap(remapReagentID))
            )
        }

        let targetSessions = try target.fetch(FetchDescriptor<CachedSession>())
        let targetSessionIDs = Set(targetSessions.map(\.clientID))
        var targetSessionByServerID: [Int64: UUID] = [:]
        for session in targetSessions {
            if let serverID = session.serverID {
                targetSessionByServerID[serverID] = session.clientID
            }
        }

        let recreationsByOriginal = Dictionary(
            grouping: recreations,
            by: \.originalSessionClientID
        )

        for sourceSession in try source.fetch(FetchDescriptor<CachedSession>()) {
            let progress = checklistStore.progress(for: sourceSession.clientID, contextKey: sourceContextKey)
            guard !progress.isEmpty else { continue }
            let remapped = remapProgress(progress)
            guard !remapped.isEmpty else { continue }

            var targetDestinations: [UUID] = []
            if let created = recreationsByOriginal[sourceSession.clientID] {
                targetDestinations.append(contentsOf: created.map(\.newSessionClientID))
            }
            if targetSessionIDs.contains(sourceSession.clientID) {
                targetDestinations.append(sourceSession.clientID)
            } else if sharesServer,
                      let serverID = sourceSession.serverID,
                      let matchedTargetID = targetSessionByServerID[serverID] {
                targetDestinations.append(matchedTargetID)
            }

            for destinationID in Set(targetDestinations) {
                checklistStore.mergeProgress(remapped, into: destinationID, contextKey: targetContextKey)
            }
        }
    }

    private static func insertRecreatedSession(_ recreation: Recreation, from source: ModelContext, into target: ModelContext) throws -> Bool {
        let originalID = recreation.originalSessionClientID
        let newID = recreation.newSessionClientID
        guard let original = try source.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == originalID })).first,
              try target.fetchCount(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == newID })) == 0 else { return false }
        let cachedProjects = Set(try target.fetch(FetchDescriptor<CachedProject>()).compactMap(\.serverID))
        let projects = (original.projectServerIDs ?? []).filter(cachedProjects.contains)
        target.insert(CachedSession(
            clientID: newID,
            name: recreation.name,
            enabled: original.enabled,
            isRunning: false,
            status: original.status,
            projectServerIDs: projects.isEmpty ? nil : projects,
            protocolServerIDs: original.protocolServerIDs,
            protocolClientIDs: original.protocolClientIDs
        ))
        return true
    }

    private static func classifyOperation(
        _ op: PortablePendingOperationV1,
        serverMatch: ServerIdentityMatch,
        restoredContextKey: String,
        restoredAnnotationFiles: [String: String],
        selection: CopySelection
    ) -> Candidate {
        guard op.sourcePlatform == .apple else {
            return Candidate(
                operation: op,
                disposition: .unsupportedCrossPlatform(op.sourcePlatform),
                reason: "Created on Android. Review and re-apply manually or discard."
            )
        }
        guard let opType = OutboxOperationType(rawValue: op.operation),
              op.targetKind == .local,
              UUID(uuidString: op.relatedId) != nil else {
            return Candidate(
                operation: op,
                disposition: .unsupportedOperation,
                reason: "Unsupported operation type for automatic replay."
            )
        }
        if case .differentServer = serverMatch, serverBoundOperations.contains(opType) {
            return Candidate(
                operation: op,
                disposition: .blockedServerMismatch,
                reason: "Targets a server-scoped record from a different server. Blocked to prevent unintended edits."
            )
        }
        if let relatedID = UUID(uuidString: op.relatedId),
           selection.restoredIDs.contains(relatedID),
           !selection.linkableIDs.contains(relatedID) {
            return Candidate(
                operation: op,
                disposition: .blockedUnlinkedRecord,
                reason: "This change belongs to a record that already reached a server, or depends on one, so it cannot be linked in the target notebook. Re-create it manually or discard."
            )
        }
        if uploadOperations.contains(opType) {
            let fileName = restoredAnnotationFiles[op.relatedId]
            let exists = fileName.map { name in
                let url = PendingAnnotationFileStorage.url(
                    forFileName: name,
                    contextKey: restoredContextKey,
                    allowLegacyFallback: false
                )
                return FileManager.default.fileExists(atPath: url.path)
            } ?? false
            if !exists {
                return Candidate(
                    operation: op,
                    disposition: .blockedMissingAttachment,
                    reason: "Required local attachment file is missing in this restored notebook."
                )
            }
        }
        if case .differentServer = serverMatch {
            return Candidate(
                operation: op,
                disposition: .ready,
                reason: "Local creation ready to import to the selected server."
            )
        }
        return Candidate(
            operation: op,
            disposition: .ready,
            reason: "Ready to enqueue into the target server outbox."
        )
    }

    static func moveBack(
        _ operations: [PortablePendingOperationV1],
        restoredMetadata: RestoredNotebookMetadata,
        restoredStoreURL: URL
    ) throws -> RestoredNotebookMetadata {
        let current = RestoredNotebookMetadata.load(forStoreURL: restoredStoreURL) ?? restoredMetadata
        let existingIDs = Set(current.pausedPendingOperations.map(\.id))
        let returning = operations.filter { !existingIDs.contains($0.id) }
        guard !returning.isEmpty else { return current }
        let merged = (current.pausedPendingOperations + returning).enumerated().sorted { lhs, rhs in
            (lhs.element.createdAtUnixMs, lhs.offset) < (rhs.element.createdAtUnixMs, rhs.offset)
        }.map(\.element)
        let updated = withPausedOperations(merged, from: current)
        try updated.save(forStoreURL: restoredStoreURL)
        return updated
    }

    private static func withPausedOperations(
        _ operations: [PortablePendingOperationV1],
        from metadata: RestoredNotebookMetadata
    ) -> RestoredNotebookMetadata {
        var counts = metadata.recordCounts
        if operations.isEmpty {
            counts.removeValue(forKey: "pending_operations")
        } else {
            counts["pending_operations"] = operations.count
        }
        return RestoredNotebookMetadata(
            id: metadata.id,
            label: metadata.label,
            storeFileName: metadata.storeFileName,
            restoredAt: metadata.restoredAt,
            sourcePlatform: metadata.sourcePlatform,
            sourceAppVersion: metadata.sourceAppVersion,
            sourceSchemaVersion: metadata.sourceSchemaVersion,
            sourceBaseURL: metadata.sourceBaseURL,
            sourceUsername: metadata.sourceUsername,
            excludedAttachmentIDs: metadata.excludedAttachmentIDs,
            pausedPendingOperations: operations,
            recordCounts: counts
        )
    }

    struct CopySelection {
        var toCopy: Set<UUID> = []
        var restoredIDs: Set<UUID> = []
        var linkableIDs: Set<UUID> = []
        var skippedCount = 0
    }

    private static func applyOverridesToExistingRecords(_ overrides: [UUID: UUID], in target: ModelContext, skipping copied: Set<UUID>) throws {
        for (recordID, parentID) in overrides where !copied.contains(recordID) {
            if let note = try target.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == recordID })).first {
                note.sessionClientID = parentID
            } else if let note = try target.fetch(FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == recordID })).first {
                note.sessionClientID = parentID
            } else if let action = try target.fetch(FetchDescriptor<CachedReagentAction>(predicate: #Predicate { $0.clientID == recordID })).first {
                action.storedReagentClientID = parentID
            } else if let job = try target.fetch(FetchDescriptor<CachedInstrumentJob>(predicate: #Predicate { $0.clientID == recordID })).first {
                job.projectClientID = parentID
            }
        }
    }

    private static func copyLocalMetadataTable(forAnnotation annotationClientID: UUID, from source: ModelContext, to target: ModelContext) throws {
        guard let link = try source.fetch(FetchDescriptor<CachedSessionAnnotationMetadataLink>(
            predicate: #Predicate { $0.sessionAnnotationClientID == annotationClientID }
        )).first else { return }
        let sourceTableID = link.metadataTableServerID
        guard let table = try source.fetch(FetchDescriptor<CachedMetadataTable>(predicate: #Predicate { $0.serverID == sourceTableID })).first else { return }
        let tableID = min(try target.fetch(FetchDescriptor<CachedMetadataTable>()).map(\.serverID).min() ?? 0, 0) - 1
        var columnID = min(try target.fetch(FetchDescriptor<CachedMetadataColumn>()).map(\.serverID).min() ?? 0, 0) - 1
        target.insert(CachedMetadataTable(
            serverID: tableID,
            name: table.name,
            tableDescription: table.tableDescription,
            sampleCount: table.sampleCount,
            version: table.version,
            canEdit: true
        ))
        let columns = try source.fetch(FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.metadataTableServerID == sourceTableID }))
        for column in columns.sorted(by: { $0.columnPosition < $1.columnPosition }) {
            target.insert(CachedMetadataColumn(
                serverID: columnID,
                metadataTableServerID: tableID,
                name: column.name,
                displayName: column.displayName,
                type: column.type,
                columnPosition: column.columnPosition,
                value: column.value,
                notApplicable: column.notApplicable,
                notAvailable: column.notAvailable,
                mandatory: column.mandatory,
                hidden: column.hidden,
                readonly: column.readonly,
                ontologyType: column.ontologyType,
                staffOnly: column.staffOnly,
                modifiers: column.modifiers
            ))
            columnID -= 1
        }
        target.insert(CachedSessionAnnotationMetadataLink(sessionAnnotationClientID: annotationClientID, metadataTableServerID: tableID))
    }

    private static func selectRecordsToCopy(
        from source: ModelContext,
        to target: ModelContext?,
        overrides: [UUID: UUID] = [:],
        sharesServer: Bool = true,
        extraPresent: Set<UUID> = []
    ) throws -> CopySelection {
        var present: Set<UUID> = extraPresent
        if let target {
            present.formUnion(try target.fetch(FetchDescriptor<CachedProject>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedReagent>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedProtocol>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedProtocolSection>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedProtocolStep>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedStepReagent>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedSession>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedStepAnnotation>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedSessionAnnotation>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedTimeKeeper>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedStoredReagent>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedReagentAction>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedInstrumentJob>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedInstrumentUsage>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedFavouriteMetadataOption>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedTranscriptionTerm>()).map(\.clientID))
            present.formUnion(try target.fetch(FetchDescriptor<CachedInstrumentJobNote>()).map(\.clientID))
        }
        var selection = CopySelection()

        func consider(_ id: UUID, serverID: Int64?, parents: [UUID?], children: [UUID] = []) {
            selection.restoredIDs.insert(id)
            selection.restoredIDs.formUnion(children)
            guard !present.contains(id) else { return }
            let parentsLinked = parents.allSatisfy { parent in parent.map(present.contains) ?? true }
            guard serverID == nil, parentsLinked else {
                selection.skippedCount += 1
                return
            }
            selection.toCopy.insert(id)
            present.insert(id)
            present.formUnion(children)
        }

        for item in try source.fetch(FetchDescriptor<CachedProject>()) {
            consider(item.clientID, serverID: item.serverID, parents: [])
        }
        for item in try source.fetch(FetchDescriptor<CachedReagent>()) {
            consider(item.clientID, serverID: item.serverID, parents: [])
        }
        for item in try source.fetch(FetchDescriptor<CachedProtocol>()) {
            let children = item.sections.flatMap { [$0.clientID] + $0.steps.map(\.clientID) }
            consider(item.clientID, serverID: item.serverID, parents: [], children: children)
        }
        for item in try source.fetch(FetchDescriptor<CachedStepReagent>()) {
            consider(item.clientID, serverID: item.serverID, parents: [item.stepClientID, item.reagentClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedSession>()) {
            consider(item.clientID, serverID: item.serverID, parents: item.protocolClientIDs.map { Optional($0) } + [item.primaryProtocolClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedStepAnnotation>()) {
            consider(item.clientID, serverID: item.serverID, parents: [overrides[item.clientID] ?? item.sessionClientID, item.stepClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedSessionAnnotation>()) {
            consider(item.clientID, serverID: item.serverID, parents: [overrides[item.clientID] ?? item.sessionClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedTimeKeeper>()) {
            consider(item.clientID, serverID: item.serverID, parents: [item.sessionClientID, item.stepClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedStoredReagent>()) {
            consider(item.clientID, serverID: item.serverID, parents: [item.reagentClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedReagentAction>()) {
            consider(item.clientID, serverID: item.serverID, parents: [overrides[item.clientID] ?? item.storedReagentClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedInstrumentJob>()) {
            consider(item.clientID, serverID: item.serverID, parents: [overrides[item.clientID] ?? item.projectClientID])
        }
        for item in try source.fetch(FetchDescriptor<CachedInstrumentJobNote>()) {
            consider(item.clientID, serverID: item.serverID, parents: [item.instrumentJobClientID])
        }
        let otherServer = UUID()
        for item in try source.fetch(FetchDescriptor<CachedInstrumentUsage>()) {
            consider(item.clientID, serverID: item.serverID, parents: [sharesServer ? nil : otherServer])
        }
        for item in try source.fetch(FetchDescriptor<CachedFavouriteMetadataOption>()) {
            consider(item.clientID, serverID: item.serverID, parents: [])
        }
        for item in try source.fetch(FetchDescriptor<CachedTranscriptionTerm>()) {
            let serverOnlyParent = (item.scope == .project && item.projectClientID == nil)
                || (item.scope == .protocol && item.protocolClientID == nil)
            let parents = [item.projectClientID, item.protocolClientID] + (serverOnlyParent && !sharesServer ? [otherServer] : [])
            consider(item.clientID, serverID: item.serverID, parents: parents)
        }
        selection.linkableIDs = present
        return selection
    }

    private static func copyMissingLocalRecords(
        from source: ModelContext,
        to target: ModelContext,
        selection: CopySelection,
        keepServerReferences refs: Bool,
        sourceContextKey: String,
        targetContextKey: String,
        overrides: [UUID: UUID] = [:]
    ) throws -> (records: Int, attachments: Int) {
        var records = 0
        var attachments = 0

        for item in try source.fetch(FetchDescriptor<CachedProject>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedProject(
                clientID: item.clientID,
                serverID: nil,
                projectName: item.projectName,
                projectDescription: item.projectDescription,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedReagent>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedReagent(
                clientID: item.clientID,
                serverID: nil,
                name: item.name,
                unit: item.unit,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            ))
            records += 1
        }

        for proto in try source.fetch(FetchDescriptor<CachedProtocol>()) where selection.toCopy.contains(proto.clientID) {
            let clonedProto = CachedProtocol(
                clientID: proto.clientID,
                serverID: nil,
                protocolTitle: proto.protocolTitle,
                protocolDescription: proto.protocolDescription,
                enabled: proto.enabled,
                isLocallyAuthored: proto.isLocallyAuthored,
                createdAt: proto.createdAt,
                updatedAt: proto.updatedAt,
                ownerServerID: refs ? proto.ownerServerID : nil,
                editorServerIDs: refs ? proto.editorServerIDs : [],
                viewerServerIDs: refs ? proto.viewerServerIDs : []
            )
            var clonedSections: [CachedProtocolSection] = []
            for sec in proto.sections {
                let clonedSec = CachedProtocolSection(
                    clientID: sec.clientID,
                    serverID: nil,
                    sectionDescription: sec.sectionDescription,
                    order: sec.order,
                    sectionDuration: sec.sectionDuration,
                    protocolModel: clonedProto
                )
                clonedSec.steps = sec.steps.map { step in
                    CachedProtocolStep(
                        clientID: step.clientID,
                        serverID: nil,
                        stepDescription: step.stepDescription,
                        order: step.order,
                        stepDuration: step.stepDuration,
                        section: clonedSec
                    )
                }
                clonedSections.append(clonedSec)
            }
            clonedProto.sections = clonedSections
            target.insert(clonedProto)
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedStepReagent>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedStepReagent(
                clientID: item.clientID,
                serverID: nil,
                stepClientID: item.stepClientID,
                reagentClientID: item.reagentClientID,
                quantity: item.quantity,
                scalable: item.scalable,
                scalableFactor: item.scalableFactor
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedSession>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedSession(
                clientID: item.clientID,
                serverID: nil,
                uniqueID: item.uniqueID,
                name: item.name,
                enabled: item.enabled,
                isRunning: item.isRunning,
                status: item.status,
                projectServerIDs: refs ? item.projectServerIDs : nil,
                protocolServerIDs: refs ? item.protocolServerIDs : [],
                protocolClientIDs: item.protocolClientIDs,
                primaryProtocolClientID: item.primaryProtocolClientID,
                createdAt: item.createdAt,
                ownerServerID: refs ? item.ownerServerID : nil,
                editorServerIDs: refs ? item.editorServerIDs : [],
                viewerServerIDs: refs ? item.viewerServerIDs : []
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedStepAnnotation>()) where selection.toCopy.contains(item.clientID) {
            let copiedFile = try copyAttachmentIfPresent(
                fileName: item.pendingFileName,
                clientID: item.clientID,
                sourceContextKey: sourceContextKey,
                targetContextKey: targetContextKey
            )
            if copiedFile != nil { attachments += 1 }
            target.insert(CachedStepAnnotation(
                clientID: item.clientID,
                serverID: nil,
                sessionClientID: overrides[item.clientID] ?? item.sessionClientID,
                stepClientID: item.stepClientID,
                annotationText: item.annotationText,
                annotationType: item.annotationType,
                order: item.order,
                transcription: item.transcription,
                language: item.language,
                translation: item.translation,
                pendingFileName: copiedFile,
                scratched: item.scratched,
                instrumentUsageServerID: refs ? item.instrumentUsageServerID : nil,
                createdAt: item.createdAt
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedSessionAnnotation>()) where selection.toCopy.contains(item.clientID) {
            let copiedFile = try copyAttachmentIfPresent(
                fileName: item.pendingFileName,
                clientID: item.clientID,
                sourceContextKey: sourceContextKey,
                targetContextKey: targetContextKey
            )
            if copiedFile != nil { attachments += 1 }
            target.insert(CachedSessionAnnotation(
                clientID: item.clientID,
                serverID: nil,
                sessionClientID: overrides[item.clientID] ?? item.sessionClientID,
                annotationText: item.annotationText,
                annotationType: item.annotationType,
                order: item.order,
                transcription: item.transcription,
                language: item.language,
                translation: item.translation,
                pendingFileName: copiedFile,
                scratched: item.scratched,
                createdAt: item.createdAt
            ))
            records += 1
            try copyLocalMetadataTable(forAnnotation: item.clientID, from: source, to: target)
        }

        for item in try source.fetch(FetchDescriptor<CachedTimeKeeper>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedTimeKeeper(
                clientID: item.clientID,
                serverID: nil,
                sessionClientID: item.sessionClientID,
                stepClientID: item.stepClientID,
                started: item.started,
                startTime: item.startTime,
                currentDuration: item.currentDuration,
                originalDuration: item.originalDuration
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedStoredReagent>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedStoredReagent(
                clientID: item.clientID,
                serverID: nil,
                reagentServerID: refs ? item.reagentServerID : nil,
                reagentClientID: item.reagentClientID,
                reagentName: item.reagentName,
                reagentUnit: item.reagentUnit,
                storageObjectServerID: refs ? item.storageObjectServerID : nil,
                storageObjectName: item.storageObjectName,
                quantity: item.quantity,
                currentQuantity: item.currentQuantity,
                barcode: item.barcode,
                expirationDate: item.expirationDate,
                lowStockThreshold: item.lowStockThreshold,
                molecularWeight: item.molecularWeight,
                notes: item.notes,
                shareable: item.shareable,
                accessAll: item.accessAll,
                accessUsers: refs ? item.accessUsers : [],
                accessLabGroups: refs ? item.accessLabGroups : [],
                notifyOnLowStock: item.notifyOnLowStock,
                pngBase64: item.pngBase64,
                metadataTableServerID: refs ? item.metadataTableServerID : nil,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedReagentAction>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedReagentAction(
                clientID: item.clientID,
                serverID: nil,
                storedReagentClientID: overrides[item.clientID] ?? item.storedReagentClientID,
                actionType: item.actionType,
                quantity: item.quantity,
                notes: item.notes,
                sessionServerID: refs ? item.sessionServerID : nil,
                stepServerID: refs ? item.stepServerID : nil,
                stepReagentServerID: refs ? item.stepReagentServerID : nil,
                createdAt: item.createdAt
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedInstrumentJob>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedInstrumentJob(
                clientID: item.clientID,
                serverID: nil,
                jobName: item.jobName,
                jobType: item.jobType,
                status: item.status,
                projectClientID: overrides[item.clientID] ?? item.projectClientID,
                instrumentServerID: refs ? item.instrumentServerID : nil,
                submittedAt: item.submittedAt,
                completedAt: item.completedAt,
                metadataTableServerID: refs ? item.metadataTableServerID : nil,
                labGroupServerID: refs ? item.labGroupServerID : nil,
                staffServerIDs: refs ? item.staffServerIDs : [],
                staffUsernames: refs ? item.staffUsernames : [],
                canEditStaffOnlyColumns: item.canEditStaffOnlyColumns,
                funder: item.funder,
                costCenter: item.costCenter,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt,
                ownerServerID: refs ? item.ownerServerID : nil,
                ownerUsername: refs ? item.ownerUsername : nil
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedInstrumentJobNote>()) where selection.toCopy.contains(item.clientID) {
            let copiedFile = try copyAttachmentIfPresent(
                fileName: item.pendingFileName,
                clientID: item.clientID,
                sourceContextKey: sourceContextKey,
                targetContextKey: targetContextKey
            )
            if copiedFile != nil { attachments += 1 }
            target.insert(CachedInstrumentJobNote(
                clientID: item.clientID,
                instrumentJobClientID: item.instrumentJobClientID,
                annotationText: item.annotationText,
                annotationType: item.annotationType,
                role: item.role,
                order: item.order,
                authorUsername: item.authorUsername,
                transcription: item.transcription,
                language: item.language,
                translation: item.translation,
                transcribed: item.transcribed,
                pendingFileName: copiedFile,
                hasFile: copiedFile != nil,
                scratched: item.scratched,
                createdAt: item.createdAt
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedInstrumentUsage>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedInstrumentUsage(
                clientID: item.clientID,
                serverID: nil,
                instrumentServerID: item.instrumentServerID,
                instrumentName: item.instrumentName,
                timeStarted: item.timeStarted,
                timeEnded: item.timeEnded,
                usageDescription: item.usageDescription,
                approved: item.approved,
                maintenance: item.maintenance
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedFavouriteMetadataOption>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedFavouriteMetadataOption(
                clientID: item.clientID,
                serverID: nil,
                name: item.name,
                type: item.type,
                value: item.value,
                displayValue: item.displayValue,
                userID: refs ? item.userID : nil,
                userUsername: refs ? item.userUsername : nil,
                labGroupID: refs ? item.labGroupID : nil,
                labGroupName: refs ? item.labGroupName : nil,
                isGlobal: item.isGlobal,
                pendingDeletion: false
            ))
            records += 1
        }

        for item in try source.fetch(FetchDescriptor<CachedTranscriptionTerm>()) where selection.toCopy.contains(item.clientID) {
            target.insert(CachedTranscriptionTerm(
                clientID: item.clientID,
                serverID: nil,
                text: item.text,
                spokenForm: item.spokenForm,
                scope: item.scope,
                projectClientID: item.projectClientID,
                projectServerID: refs ? item.projectServerID : nil,
                protocolClientID: item.protocolClientID,
                protocolServerID: refs ? item.protocolServerID : nil,
                canEdit: true,
                pendingDeletion: false,
                pendingUpdate: false,
                createdAt: item.createdAt
            ))
            records += 1
        }

        return (records, attachments)
    }

    private static func copyAttachmentIfPresent(
        fileName: String?,
        clientID: UUID,
        sourceContextKey: String,
        targetContextKey: String
    ) throws -> String? {
        guard let fileName else { return nil }
        let sourceURL = PendingAnnotationFileStorage.url(
            forFileName: fileName,
            contextKey: sourceContextKey,
            allowLegacyFallback: false
        )
        guard FileManager.default.fileExists(atPath: sourceURL.path) else { return nil }
        let ext = (fileName as NSString).pathExtension
        return try PendingAnnotationFileStorage.persist(
            sourceURL,
            clientID: clientID,
            fileExtension: ext.isEmpty ? "bin" : ext,
            contextKey: targetContextKey
        )
    }

    private static func normalizeServerURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed) else {
            return trimmed.lowercased()
        }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if path.lowercased().hasSuffix("/api/v1") {
            path.removeLast("/api/v1".count)
        }
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.string ?? trimmed.lowercased()
    }
}
