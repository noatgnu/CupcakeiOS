import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import CupcakeTranscription
import SwiftData
import SwiftUI

struct JobNotesSection: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    let job: CachedInstrumentJob
    let project: CachedProject?
    let isLocked: Bool

    @Query private var notes: [CachedInstrumentJobNote]
    @State private var isShowingAddSheet = false
    @State private var postingRole: InstrumentJobNoteRole = .staff
    @State private var showsCrossedOut = false
    @State private var notePendingDelete: CachedInstrumentJobNote?
    @State private var isLoading = false
    @State private var errorMessage: String?

    init(job: CachedInstrumentJob, project: CachedProject?, isLocked: Bool) {
        self.job = job
        self.project = project
        self.isLocked = isLocked
        let jobClientID = job.clientID
        _notes = Query(
            filter: #Predicate<CachedInstrumentJobNote> { $0.instrumentJobClientID == jobClientID },
            sort: [SortDescriptor(\.order), SortDescriptor(\.createdAt)]
        )
    }

    private var isOwner: Bool {
        guard let ownerServerID = job.ownerServerID else { return job.serverID == nil }
        return ownerServerID == appSession.currentUserID
    }

    private var isAssignedStaff: Bool {
        guard let currentUserID = appSession.currentUserID else { return false }
        return job.staffServerIDs.contains(currentUserID)
    }

    private var runsJob: Bool {
        isAssignedStaff || job.canEditStaffOnlyColumns
    }

    private var canAdd: Bool {
        guard appSession.isAuthenticated, !isLocked else { return false }
        return isOwner || runsJob
    }

    private var resolvedRole: InstrumentJobNoteRole {
        switch (isOwner, runsJob) {
        case (true, true): postingRole
        case (false, true): .staff
        default: .user
        }
    }

    private var crossedOutCount: Int {
        notes.filter(\.scratched).count
    }

    private var visibleNotes: [CachedInstrumentJobNote] {
        showsCrossedOut ? notes : notes.filter { !$0.scratched }
    }

    private var vocabulary: [String] {
        DictationTerms.vocabulary(in: modelContext, project: project)
    }

    var body: some View {
        Section {
            if isOwner && runsJob && canAdd {
                Picker("Post As", selection: $postingRole) {
                    Text("Requester").tag(InstrumentJobNoteRole.user)
                    Text("Core Staff").tag(InstrumentJobNoteRole.staff)
                }
                .accessibilityIdentifier("jobNotePostingRolePicker")
            }
            if visibleNotes.isEmpty {
                Text(notes.isEmpty ? "No notes yet." : "All notes are crossed out.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("jobNotesEmpty")
            }
            ForEach(visibleNotes) { note in
                row(for: note)
            }
            if crossedOutCount > 0 {
                Toggle("Show Crossed-Out Notes (\(crossedOutCount))", isOn: $showsCrossedOut)
                    .accessibilityIdentifier("showCrossedOutJobNotesToggle")
            }
            if isLoading {
                ProgressView()
            }
            Button {
                isShowingAddSheet = true
            } label: {
                Label("Add Note…", systemImage: "plus")
            }
            .disabled(!canAdd)
            .accessibilityIdentifier("addJobNoteButton")
            .sheet(isPresented: $isShowingAddSheet) {
                addSheet
            }
            .alert("Couldn't update note", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
            .task(id: job.serverID) {
                await refresh()
            }
        } header: {
            Text("Notes")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Requesters and the core staff working on this job can both see these notes.")
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 8, height: 8)
                        Text("Requester")
                    }
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                        Text("Core Staff")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(for note: CachedInstrumentJobNote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content(for: note)
            metaLine(for: note)
        }
        .opacity(note.scratched ? 0.5 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("jobNoteRow_\(note.clientID.uuidString)")
        .contextMenu { actions(for: note) }
        .swipeActions(edge: .trailing) { actions(for: note) }
        .confirmationDialog(
            "Delete this note?",
            isPresented: Binding(get: { notePendingDelete?.clientID == note.clientID }, set: { if !$0 { notePendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task { await delete(note) }
            }
            .accessibilityIdentifier("confirmDeleteJobNoteButton")
        } message: {
            Text("It is removed for everyone on this job.")
        }
    }

    @ViewBuilder
    private func content(for note: CachedInstrumentJobNote) -> some View {
        switch note.annotationType {
        case "audio":
            AudioAnnotationPreview(
                annotationClientID: note.clientID.uuidString,
                annotationServerID: note.annotationServerID,
                transcription: note.transcription,
                translation: note.translation,
                language: note.language,
                refreshTranscription: refreshAction(for: note),
                onUpdateTranscription: updateTranscriptionAction(for: note),
                contextualVocabulary: vocabulary,
                loadData: { try await file(for: note) }
            )
        case "video":
            VideoAnnotationPreview(
                annotationClientID: note.clientID.uuidString,
                annotationServerID: note.annotationServerID,
                transcription: note.transcription,
                translation: note.translation,
                language: note.language,
                refreshTranscription: refreshAction(for: note),
                onUpdateTranscription: updateTranscriptionAction(for: note),
                contextualVocabulary: vocabulary,
                loadData: { try await file(for: note) }
            )
        case "image":
            PhotoAnnotationPreview(annotationClientID: note.clientID.uuidString, loadData: { try await file(for: note) })
        case "sketch":
            SketchAnnotationPreview(annotationClientID: note.clientID.uuidString, loadData: { try await file(for: note) })
        case "text":
            HTMLText(html: note.annotationText)
        default:
            Label(note.annotationText.isEmpty ? InstrumentJobNoteKind.label(for: note.annotationType) : note.annotationText,
                  systemImage: InstrumentJobNoteKind.systemImage(for: note.annotationType))
        }
    }

    private func metaLine(for note: CachedInstrumentJobNote) -> some View {
        let isStaff = note.role == InstrumentJobNoteRole.staff.rawValue
        let roleName = isStaff ? "Core Staff" : "Requester"
        let metaParts = [
            note.authorUsername ?? (note.serverID == nil ? appSession.currentUsername : nil),
            HumanReadableTime.format(note.createdAt)
        ].compactMap { $0 }
        return HStack(spacing: 6) {
            Circle()
                .fill(isStaff ? Color.orange : Color.accentColor)
                .frame(width: 8, height: 8)
                .help(roleName)
                .accessibilityElement()
                .accessibilityLabel(roleName)
                .accessibilityIdentifier("jobNoteRoleBadge")
            if !metaParts.isEmpty {
                Text(metaParts.joined(separator: " · "))
            }
            if note.serverID == nil {
                Label("Not synced yet", systemImage: "icloud.slash")
                    .labelStyle(.titleAndIcon)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func actions(for note: CachedInstrumentJobNote) -> some View {
        if canRetranscribe(note) {
            Button {
                Task { await retranscribe(note) }
            } label: {
                Label(note.transcribed ? "Transcribe Again" : "Transcribe on Server", systemImage: "waveform.badge.magnifyingglass")
            }
            .accessibilityIdentifier("retranscribeJobNoteButton")
        }
        if note.serverID != nil, note.canEdit, !isLocked {
            Button {
                Task { await toggleScratched(note) }
            } label: {
                Label(note.scratched ? "Restore" : "Cross Out", systemImage: note.scratched ? "arrow.uturn.backward" : "strikethrough")
            }
            .tint(.orange)
            .accessibilityIdentifier("crossOutJobNoteButton")
        }
        if (note.serverID == nil || note.canDelete), !isLocked {
            Button(role: .destructive) {
                notePendingDelete = note
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .accessibilityIdentifier("deleteJobNoteButton")
        }
    }

    private func canRetranscribe(_ note: CachedInstrumentJobNote) -> Bool {
        guard ["audio", "video"].contains(note.annotationType), note.serverID != nil, appSession.isAuthenticated, !isLocked else {
            return false
        }
        return appSession.isStaff || (note.canEdit && !note.transcribed)
    }

    private func refreshAction(for note: CachedInstrumentJobNote) -> (() async -> Void)? {
        guard let annotationServerID = note.annotationServerID else { return nil }
        return {
            _ = try? await appSession.makeSyncServices().instrumentJobNoteSync.refreshTranscription(annotationServerID: annotationServerID)
        }
    }

    private func updateTranscriptionAction(for note: CachedInstrumentJobNote) -> ((String?, String?, String?) async throws -> Void)? {
        guard note.serverID == nil || note.canEdit else { return nil }
        let clientID = note.clientID
        return { transcription, language, translation in
            let services = appSession.makeSyncServices()
            do {
                try await services.instrumentJobNoteSync.updateTranscription(
                    clientID: clientID,
                    transcription: transcription ?? "",
                    language: language,
                    translation: translation
                )
            } catch let error as APIError {
                guard case .transport = error else { throw error }
                try await services.outboxSync.enqueueUpdateInstrumentJobNoteTranscription(clientID: clientID)
            }
        }
    }

    private func file(for note: CachedInstrumentJobNote) async throws -> (data: Data, suggestedFilename: String?) {
        let service = appSession.makeSyncServices().instrumentJobNoteSync
        if let localURL = await service.pendingFileURL(clientID: note.clientID) {
            return (try Data(contentsOf: localURL), localURL.lastPathComponent)
        }
        return try await service.downloadFile(clientID: note.clientID)
    }

    private var addSheet: some View {
        let jobClientID = job.clientID
        let role = resolvedRole
        let saveRecording: (String, String) -> (URL, String?, String?, String?) async throws -> Void = { type, fileExtension in
            { url, transcription, language, translation in
                let clientID = try await appSession.makeSyncServices().instrumentJobNoteSync.createLocalFileNote(
                    jobClientID: jobClientID,
                    fileURL: url,
                    fileExtension: fileExtension,
                    annotationType: type,
                    role: role,
                    transcription: transcription,
                    language: language,
                    translation: translation
                )
                Task { await sync(clientID, isFile: true) }
            }
        }
        return AddAnnotationSheet(
            scope: .job,
            sessionName: job.jobName ?? "Job",
            sessionServerID: nil,
            sessionClientID: jobClientID,
            onSaveText: { text in Task { await addText(text, role: role) } },
            onPickPhoto: { data in Task { await addFile(data: data, fileExtension: "jpg", type: "image", role: role) } },
            onPickVideo: { data, fileExtension in Task { await addFile(data: data, fileExtension: fileExtension, type: "video", role: role) } },
            onSaveSketch: { data in Task { await addFile(data: data, fileExtension: "json", type: "sketch", role: role) } },
            onSaveAudio: saveRecording("audio", "m4a"),
            onSaveVideo: saveRecording("video", "mov"),
            onSaveCalculator: { _ in },
            onSaveMolarityCalculator: { _ in },
            contextualVocabulary: vocabulary,
            onSaveMediaToQueue: { mode, url, snapshot, translate, duration in
                try await queueRecording(mode: mode, url: url, snapshot: snapshot, translate: translate, duration: duration, role: role)
            }
        )
    }

    private func addText(_ text: String, role: InstrumentJobNoteRole) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let clientID = try await appSession.makeSyncServices().instrumentJobNoteSync.createLocalTextNote(
                jobClientID: job.clientID, text: trimmed, role: role
            )
            await sync(clientID, isFile: false)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func addFile(data: Data, fileExtension: String, type: String, role: InstrumentJobNoteRole) async {
        do {
            let clientID = try await appSession.makeSyncServices().instrumentJobNoteSync.createLocalFileNote(
                jobClientID: job.clientID, data: data, fileExtension: fileExtension, annotationType: type, role: role
            )
            await sync(clientID, isFile: true)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func queueRecording(
        mode: RecordingMode,
        url: URL,
        snapshot: TranscriptionSnapshot,
        translate: Bool,
        duration: Double,
        role: InstrumentJobNoteRole
    ) async throws {
        let isAudio = mode == .audio
        let fileExtension = isAudio ? "m4a" : (url.pathExtension.isEmpty ? "mov" : url.pathExtension)
        let clientID = try await appSession.makeSyncServices().instrumentJobNoteSync.createLocalFileNote(
            jobClientID: job.clientID,
            fileURL: url,
            fileExtension: fileExtension,
            annotationType: isAudio ? "audio" : "video",
            role: role
        )
        try await OnDeviceTranscriptionQueue.shared.enqueue(
            annotationClientID: clientID,
            audioURL: url,
            snapshot: snapshot,
            translateToEnglish: translate,
            clipDurationSeconds: duration,
            session: appSession
        )
        Task { await sync(clientID, isFile: true) }
    }

    private func sync(_ clientID: UUID, isFile: Bool) async {
        let services = appSession.makeSyncServices()
        do {
            if isFile {
                try await services.instrumentJobNoteSync.syncLocallyCreatedFileNote(clientID: clientID)
            } else {
                try await services.instrumentJobNoteSync.syncLocallyCreatedTextNote(clientID: clientID)
            }
        } catch let error as APIError {
            if case .transport = error {
                await enqueue(clientID, isFile: isFile, services: services)
            } else {
                errorMessage = "Saved on this device, but couldn't sync: \(error.userFacingMessage)"
            }
        } catch SyncDependencyError.parentNotSynced {
            await enqueue(clientID, isFile: isFile, services: services)
        } catch {
            errorMessage = "Saved on this device, but couldn't sync: \(error.userFacingMessage)"
        }
    }

    private func enqueue(_ clientID: UUID, isFile: Bool, services: SyncServices) async {
        if isFile {
            try? await services.outboxSync.enqueueCreateInstrumentJobFileNote(clientID: clientID)
        } else {
            try? await services.outboxSync.enqueueCreateInstrumentJobTextNote(clientID: clientID)
        }
    }

    private func refresh() async {
        guard let serverID = job.serverID, appSession.isAuthenticated else { return }
        isLoading = true
        defer { isLoading = false }
        try? await appSession.makeSyncServices().instrumentJobNoteSync.refetch(jobServerID: serverID, jobClientID: job.clientID)
    }

    private func toggleScratched(_ note: CachedInstrumentJobNote) async {
        do {
            try await appSession.makeSyncServices().instrumentJobNoteSync.setScratched(clientID: note.clientID, scratched: !note.scratched)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func delete(_ note: CachedInstrumentJobNote) async {
        let clientID = note.clientID
        let wasSynced = note.serverID != nil
        let services = appSession.makeSyncServices()
        do {
            try await services.instrumentJobNoteSync.deleteNote(clientID: clientID)
            if !wasSynced {
                try? await services.outboxSync.discardEntries(relatedClientID: clientID)
            }
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func retranscribe(_ note: CachedInstrumentJobNote) async {
        do {
            try await appSession.makeSyncServices().instrumentJobNoteSync.retranscribe(clientID: note.clientID)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
