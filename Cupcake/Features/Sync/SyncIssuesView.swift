import CupcakeModels
import CupcakeSync
import CupcakeTranscription
import SwiftData
import SwiftUI

struct SyncIssuesView: View {
    @Environment(AppSession.self) private var appSession
    @Query(sort: \OutboxEntry.sequence) private var entries: [OutboxEntry]
    @Query private var sections: [CachedProtocolSection]
    @Query private var steps: [CachedProtocolStep]
    @Query private var sessions: [CachedSession]
    @Query private var stepReagents: [CachedStepReagent]
    @Query private var reagents: [CachedReagent]
    @Query private var stepAnnotations: [CachedStepAnnotation]
    @Query private var sessionAnnotations: [CachedSessionAnnotation]
    @Query private var storedReagents: [CachedStoredReagent]
    @Query private var reagentActions: [CachedReagentAction]
    @Query private var instrumentUsages: [CachedInstrumentUsage]
    @Query private var jobs: [CachedInstrumentJob]
    @Query private var jobProjects: [CachedProject]
    @Query private var jobNotes: [CachedInstrumentJobNote]

    @State private var isRetrying = false

    private func title(for entry: OutboxEntry) -> String {
        guard let operation = OutboxOperationType(rawValue: entry.operationType) else { return entry.operationType }
        switch operation {
        case .createProtocol:
            guard let payload = try? JSONDecoder().decode(CreateProtocolPayload.self, from: entry.payloadJSON) else {
                return "Create protocol"
            }
            return "Create protocol: \(payload.title)"
        case .createSection:
            let name = sections.first(where: { $0.clientID == entry.relatedClientID })?.sectionDescription ?? "Untitled Section"
            return "Create section: \(name)"
        case .createStep:
            let description = steps.first(where: { $0.clientID == entry.relatedClientID })?.stepDescription
            return "Create step: \(description ?? "…")"
        case .createSession:
            let name = sessions.first(where: { $0.clientID == entry.relatedClientID })?.name ?? "Untitled Session"
            return "Create session: \(name)"
        case .createStepReagent:
            guard let stepReagent = stepReagents.first(where: { $0.clientID == entry.relatedClientID }),
                  let reagent = reagents.first(where: { $0.clientID == stepReagent.reagentClientID }) else {
                return "Attach reagent"
            }
            return "Attach reagent: \(reagent.name)"
        case .createTextAnnotation:
            let text = stepAnnotations.first(where: { $0.clientID == entry.relatedClientID })?.annotationText
            return "Add note: \(text ?? "…")"
        case .createStoredReagent:
            let name = storedReagents.first(where: { $0.clientID == entry.relatedClientID })?.reagentName ?? "Reagent"
            return "Add stock: \(name)"
        case .updateStoredReagent:
            let name = storedReagents.first(where: { $0.clientID == entry.relatedClientID })?.reagentName ?? "Reagent"
            return "Update reagent: \(name)"
        case .deleteStoredReagent:
            return "Delete stored reagent"
        case .createReagentAction:
            let action = reagentActions.first(where: { $0.clientID == entry.relatedClientID })
            return "Record \(action?.actionType ?? "action"): \(action?.quantity.formatted() ?? "…")"
        case .createInstrumentUsage:
            let usage = instrumentUsages.first(where: { $0.clientID == entry.relatedClientID })
            return "Book instrument: \(usage?.instrumentName ?? "…")"
        case .createProject:
            let name = jobProjects.first(where: { $0.clientID == entry.relatedClientID })?.projectName ?? "Project"
            return "Create project: \(name)"
        case .createInstrumentJob:
            let name = jobs.first(where: { $0.clientID == entry.relatedClientID })?.jobName ?? "Untitled Job"
            return "Create job: \(name)"
        case .createStepAudioAnnotation:
            let text = stepAnnotations.first(where: { $0.clientID == entry.relatedClientID })?.transcription
            return "Add audio note: \(text.map(WebVTTFormatter.extractPlainText) ?? "…")"
        case .createSessionAudioAnnotation:
            let text = sessionAnnotations.first(where: { $0.clientID == entry.relatedClientID })?.transcription
            return "Add session audio note: \(text.map(WebVTTFormatter.extractPlainText) ?? "…")"
        case .createStepImageAnnotation:
            return "Add photo note"
        case .createSessionImageAnnotation:
            return "Add session photo note"
        case .createStepVideoAnnotation:
            return "Add video note"
        case .createSessionVideoAnnotation:
            return "Add session video note"
        case .createStepSketchAnnotation:
            return "Add sketch note"
        case .createSessionSketchAnnotation:
            return "Add session sketch note"
        case .syncTimeKeeperAction:
            guard let payload = try? JSONDecoder().decode(TimeKeeperActionPayload.self, from: entry.payloadJSON) else {
                return "Sync timer"
            }
            return "Timer \(payload.action.rawValue)"
        case .createFavouriteMetadataOption:
            return "Save favourite metadata value"
        case .deleteFavouriteMetadataOption:
            return "Delete favourite metadata value"
        case .updateMetadataColumnValue:
            return "Update metadata value"
        case .bulkUpdateMetadataColumnValues:
            guard let payload = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON) else {
                return "Update metadata values"
            }
            let count = payload.updates.count
            return "Update metadata values (\(count) sample\(count == 1 ? "" : "s"))"
        case .addMetadataColumn:
            guard let payload = try? JSONDecoder().decode(AddMetadataColumnPayload.self, from: entry.payloadJSON) else {
                return "Add metadata column"
            }
            return "Add metadata column: \(payload.name)"
        case .updateStorageObjectAccess:
            return "Update storage access"
        case .createSessionTextAnnotation:
            let text = sessionAnnotations.first(where: { $0.clientID == entry.relatedClientID })?.annotationText
            return "Add session note: \(text ?? "…")"
        case .setSessionAnnotationMetadataValue:
            guard let payload = try? JSONDecoder().decode(SetSessionAnnotationMetadataValuePayload.self, from: entry.payloadJSON) else {
                return "Set session value"
            }
            return "Set \(payload.columnName) to \(payload.value)"
        case .createTranscriptionTerm:
            return "Add dictation term"
        case .updateTranscriptionTerm:
            return "Update dictation term"
        case .deleteTranscriptionTerm:
            return "Remove dictation term"
        case .updateStepAnnotationTranscription, .updateSessionAnnotationTranscription, .updateInstrumentJobNoteTranscription:
            return "Save transcript"
        case .requestStepAnnotationTranscription, .requestSessionAnnotationTranscription, .requestInstrumentJobNoteTranscription:
            return "Request server transcription"
        case .createInstrumentJobTextNote:
            let text = jobNotes.first(where: { $0.clientID == entry.relatedClientID })?.annotationText
            return "Add job note: \(text ?? "…")"
        case .createInstrumentJobFileNote:
            let type = jobNotes.first(where: { $0.clientID == entry.relatedClientID })?.annotationType ?? "file"
            return "Add job \(InstrumentJobNoteKind.label(for: type).lowercased())"
        case .attachLocalSdrfToJob:
            guard let payload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON) else {
                return "Attach SDRF file to job"
            }
            return "Attach SDRF: \(payload.fileName) -> \(payload.jobName)"
        }
    }

    private func statusText(for entry: OutboxEntry) -> String {
        switch entry.status {
        case OutboxEntryStatus.conflict.rawValue:
            return "Conflict with server"
        case OutboxEntryStatus.rejected.rawValue:
            return "Rejected by server"
        case OutboxEntryStatus.failed.rawValue:
            return "Failed"
        default:
            return "Waiting to sync"
        }
    }

    private func resolveConflictKeepMine(_ entryID: UUID) async {
        isRetrying = true
        defer { isRetrying = false }
        let services = appSession.makeSyncServices()
        try? await services.outboxSync.keepLocalMetadataConflict(entryID: entryID)
        await appSession.replayOutbox()
    }

    private func resolveConflictUseServer(_ entryID: UUID) async {
        isRetrying = true
        defer { isRetrying = false }
        let services = appSession.makeSyncServices()
        try? await services.outboxSync.useServerForMetadataConflict(entryID: entryID)
    }

    private func retryEntry(_ entryID: UUID) async {
        isRetrying = true
        defer { isRetrying = false }
        let services = appSession.makeSyncServices()
        try? await services.outboxSync.retry(entryID: entryID)
        await appSession.replayOutbox()
    }

    private func discardEntry(_ entryID: UUID) async {
        isRetrying = true
        defer { isRetrying = false }
        let services = appSession.makeSyncServices()
        try? await services.outboxSync.discard(entryID: entryID)
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Nothing Pending",
                    systemImage: "checkmark.icloud",
                    description: Text("Everything you've created has synced to the server.")
                )
            } else {
                List(entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title(for: entry))
                        HStack(spacing: 4) {
                            Text(statusText(for: entry))
                            if entry.retryCount > 0 {
                                Text("· \(entry.retryCount) retr\(entry.retryCount == 1 ? "y" : "ies")")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(entry.status == OutboxEntryStatus.conflict.rawValue ? .orange : .secondary)
                        if let lastError = entry.lastError {
                            Text(lastError)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                        if entry.status == OutboxEntryStatus.conflict.rawValue {
                            HStack(spacing: 12) {
                                Button("Keep Mine") {
                                    Task { await resolveConflictKeepMine(entry.id) }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(isRetrying)
                                .accessibilityIdentifier("keepMineConflictButton_\(entry.id.uuidString)")
                                Button("Use Server", role: .destructive) {
                                    Task { await resolveConflictUseServer(entry.id) }
                                }
                                .buttonStyle(.bordered)
                                .disabled(isRetrying)
                                .accessibilityIdentifier("useServerConflictButton_\(entry.id.uuidString)")
                            }
                            .padding(.top, 2)
                        } else if entry.status == OutboxEntryStatus.rejected.rawValue || entry.status == OutboxEntryStatus.failed.rawValue {
                            HStack(spacing: 12) {
                                Button("Retry") {
                                    Task { await retryEntry(entry.id) }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(isRetrying)
                                .accessibilityIdentifier("retryOutboxEntryButton_\(entry.id.uuidString)")
                                Button("Discard", role: .destructive) {
                                    Task { await discardEntry(entry.id) }
                                }
                                .buttonStyle(.bordered)
                                .disabled(isRetrying)
                                .accessibilityIdentifier("discardOutboxEntryButton_\(entry.id.uuidString)")
                            }
                            .padding(.top, 2)
                        }
                    }
                }
            }
        }
        .navigationTitle("Sync Issues")
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            isRetrying = true
                            await appSession.replayOutbox()
                            isRetrying = false
                        }
                    } label: {
                        if isRetrying {
                            ProgressView()
                        } else {
                            Text("Retry Now")
                        }
                    }
                    .disabled(isRetrying)
                    .accessibilityIdentifier("retrySyncButton")
                }
            }
        }
        .closableWindowToolbar(id: "sync-issues")
    }
}
