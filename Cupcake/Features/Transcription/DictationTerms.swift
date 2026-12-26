import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import CupcakeTranscription
import Foundation
import SwiftData

struct DictationTermParent: Equatable {
    var scope: TranscriptionTermScope
    var projectClientID: UUID?
    var projectServerID: Int64?
    var protocolClientID: UUID?
    var protocolServerID: Int64?

    static let global = DictationTermParent(scope: .global)

    static func project(_ project: CachedProject) -> DictationTermParent {
        DictationTermParent(scope: .project, projectClientID: project.clientID, projectServerID: project.serverID)
    }

    static func protocolModel(_ protocolModel: CachedProtocol) -> DictationTermParent {
        DictationTermParent(scope: .protocol, protocolClientID: protocolModel.clientID, protocolServerID: protocolModel.serverID)
    }

    func contains(_ term: CachedTranscriptionTerm) -> Bool {
        guard term.scope == scope else { return false }
        switch scope {
        case .global:
            return true
        case .project:
            return (projectClientID != nil && term.projectClientID == projectClientID)
                || (projectServerID != nil && term.projectServerID == projectServerID)
        case .protocol:
            return (protocolClientID != nil && term.protocolClientID == protocolClientID)
                || (protocolServerID != nil && term.protocolServerID == protocolServerID)
        }
    }
}

enum DictationTermError: LocalizedError {
    case notAllowed

    var errorDescription: String? {
        switch self {
        case .notAllowed:
            return "You can't change dictation terms here. Ask the owner or an editor."
        }
    }
}

@MainActor
enum DictationTerms {
    private static let legacyImportPrefix = "cupcake.transcriptionVocabularyImported."

    static func activeTerms(in context: ModelContext) -> [CachedTranscriptionTerm] {
        let all = (try? context.fetch(FetchDescriptor<CachedTranscriptionTerm>())) ?? []
        return all.filter { !$0.pendingDeletion }.sorted { $0.createdAt < $1.createdAt }
    }

    static func terms(for parent: DictationTermParent, in context: ModelContext) -> [CachedTranscriptionTerm] {
        activeTerms(in: context).filter(parent.contains)
    }

    static func globalTexts(in context: ModelContext) -> [String] {
        terms(for: .global, in: context).map(\.text)
    }

    static func vocabulary(
        in context: ModelContext,
        protocols: [CachedProtocol],
        session: CachedSession?,
        automatic: [String]
    ) -> [String] {
        let all = activeTerms(in: context)
        let protocolParents = protocols.map(DictationTermParent.protocolModel)
        let protocolTerms = all.filter { term in protocolParents.contains { $0.contains(term) } }
        let projectServerIDs = Set(session?.projectServerIDs ?? [])
        let projectTerms = all.filter { $0.scope == .project && $0.projectServerID.map(projectServerIDs.contains) == true }
        let globalTerms = all.filter { $0.scope == .global }
        return TranscriptionHints.deduplicated((protocolTerms + projectTerms + globalTerms).map(\.text) + automatic)
    }

    static func vocabulary(in context: ModelContext, project: CachedProject?) -> [String] {
        let all = activeTerms(in: context)
        let projectTerms = project.map { project in all.filter(DictationTermParent.project(project).contains) } ?? []
        let globalTerms = all.filter { $0.scope == .global }
        return TranscriptionHints.deduplicated((projectTerms + globalTerms).map(\.text))
    }

    static func spokenForms(in context: ModelContext) -> [String: String] {
        var forms: [String: String] = [:]
        for term in activeTerms(in: context) where !term.spokenForm.isEmpty {
            forms[term.spokenForm] = term.text
        }
        return forms
    }

    static func normalized(_ text: String, vocabulary: [String], in context: ModelContext) -> String {
        SpokenTermNormalizer.normalize(text, terms: vocabulary, spokenForms: spokenForms(in: context))
    }

    static func normalized(_ segments: [TranscriptionSegment], vocabulary: [String], in context: ModelContext) -> [TranscriptionSegment] {
        let forms = spokenForms(in: context)
        return segments.map { segment in
            TranscriptionSegment(
                text: SpokenTermNormalizer.normalize(segment.text, terms: vocabulary, spokenForms: forms),
                timestamp: segment.timestamp,
                duration: segment.duration
            )
        }
    }

    static func add(
        text: String,
        spokenForm: String,
        parent: DictationTermParent,
        context: ModelContext,
        appSession: AppSession
    ) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let term = CachedTranscriptionTerm(
            text: trimmed,
            spokenForm: spokenForm.trimmingCharacters(in: .whitespacesAndNewlines),
            scope: parent.scope,
            projectClientID: parent.projectClientID,
            projectServerID: parent.projectServerID,
            protocolClientID: parent.protocolClientID,
            protocolServerID: parent.protocolServerID
        )
        context.insert(term)
        try context.save()
        guard appSession.isAuthenticated else { return }
        let clientID = term.clientID
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueCreateTranscriptionTerm(clientID: clientID)
            return
        }
        do {
            try await services.transcriptionTermSync.syncLocallyCreatedTerm(clientID: clientID)
        } catch APIError.http(status: 403, _) {
            context.delete(term)
            try? context.save()
            throw DictationTermError.notAllowed
        } catch {
            try? await services.outboxSync.enqueueCreateTranscriptionTerm(clientID: clientID)
        }
    }

    static func update(
        _ term: CachedTranscriptionTerm,
        text: String,
        spokenForm: String,
        context: ModelContext,
        appSession: AppSession
    ) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let previousText = term.text
        let previousSpokenForm = term.spokenForm
        term.text = trimmed
        term.spokenForm = spokenForm.trimmingCharacters(in: .whitespacesAndNewlines)
        term.pendingUpdate = term.serverID != nil
        try context.save()
        guard appSession.isAuthenticated, term.serverID != nil else { return }
        let clientID = term.clientID
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueUpdateTranscriptionTerm(clientID: clientID)
            return
        }
        do {
            try await services.transcriptionTermSync.syncLocalUpdate(clientID: clientID)
        } catch APIError.http(status: 403, _) {
            term.text = previousText
            term.spokenForm = previousSpokenForm
            term.pendingUpdate = false
            try? context.save()
            throw DictationTermError.notAllowed
        } catch {
            try? await services.outboxSync.enqueueUpdateTranscriptionTerm(clientID: clientID)
        }
    }

    static func delete(_ term: CachedTranscriptionTerm, context: ModelContext, appSession: AppSession) async throws {
        guard let serverID = term.serverID else {
            context.delete(term)
            try context.save()
            return
        }
        term.pendingDeletion = true
        try context.save()
        guard appSession.isAuthenticated else { return }
        let clientID = term.clientID
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueDeleteTranscriptionTerm(clientID: clientID, serverID: serverID)
            return
        }
        do {
            try await services.transcriptionTermSync.deleteTerm(serverID: serverID)
        } catch APIError.http(status: 403, _) {
            term.pendingDeletion = false
            try? context.save()
            throw DictationTermError.notAllowed
        } catch {
            try? await services.outboxSync.enqueueDeleteTranscriptionTerm(clientID: clientID, serverID: serverID)
        }
    }

    static func importDeviceListIfNeeded(context: ModelContext, appSession: AppSession, defaults: UserDefaults = .standard) async {
        let flag = legacyImportPrefix + appSession.activeAttachmentContextKey
        guard !defaults.bool(forKey: flag) else { return }
        let legacy = TranscriptionVocabularyStore.currentTexts(defaults: defaults)
        defaults.set(true, forKey: flag)
        guard !legacy.isEmpty else { return }
        let existing = Set(terms(for: .global, in: context).map { $0.text.lowercased() })
        for text in TranscriptionHints.deduplicated(legacy) where !existing.contains(text.lowercased()) {
            try? await add(text: text, spokenForm: "", parent: .global, context: context, appSession: appSession)
        }
    }
}
