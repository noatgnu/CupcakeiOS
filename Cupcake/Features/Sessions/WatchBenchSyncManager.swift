import CupcakeModels
import CupcakeSync
import CupcakeTranscription
import CupcakeWatchShared
import Foundation
import SwiftData
#if os(iOS)
import WatchConnectivity
#endif

@MainActor
@Observable
final class WatchBenchSyncManager {
    private static let pinnedSessionsKey = "cupcake.watch.pinnedSessionClientIDs"
    private static let recentActiveSessionKey = "cupcake.watch.recentActiveSessionClientID"
    private static let deduplicatorKey = "cupcake.watch.processedActionIDs"

    private(set) var pinnedSessionClientIDs: [UUID] = []
    private(set) var recentActiveSessionClientID: UUID?
    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    private(set) var isReachable = false
    private(set) var lastPushedAt: Date?
    private(set) var lastReceivedActionAt: Date?
    private(set) var lastSyncError: String?

    @ObservationIgnored private weak var appSession: AppSession?
    @ObservationIgnored private var deduplicator: WatchBenchActionDeduplicator
    #if os(iOS)
    @ObservationIgnored private var delegateProxy: SessionDelegateProxy?
    #endif

    init() {
        let defaults = UserDefaults.standard
        if let rawIDs = defaults.stringArray(forKey: Self.pinnedSessionsKey) {
            self.pinnedSessionClientIDs = rawIDs.compactMap(UUID.init(uuidString:))
        }
        if let rawRecent = defaults.string(forKey: Self.recentActiveSessionKey) {
            self.recentActiveSessionClientID = UUID(uuidString: rawRecent)
        }
        if let data = defaults.data(forKey: Self.deduplicatorKey),
           let loaded = try? JSONDecoder().decode(WatchBenchActionDeduplicator.self, from: data) {
            self.deduplicator = loaded
        } else {
            self.deduplicator = WatchBenchActionDeduplicator()
        }
    }

    var statusSummary: String {
        #if os(iOS)
        if !WCSession.isSupported() {
            return "Apple Watch not supported on this device"
        }
        if !isPaired {
            return "No Apple Watch paired"
        }
        if !isWatchAppInstalled {
            return "Install Cupcake on Apple Watch"
        }
        if let lastPushedAt {
            let formatted = lastPushedAt.formatted(date: .omitted, time: .shortened)
            return isReachable ? "Watch connected · Synced \(formatted)" : "Synced to Watch \(formatted)"
        }
        return isReachable ? "Watch connected" : "Watch paired"
        #else
        return "Available on iPhone"
        #endif
    }

    func activate(appSession: AppSession) {
        guard !appSession.isTutorialNotebook else { return }
        self.appSession = appSession
        #if os(iOS)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if delegateProxy == nil {
            let proxy = SessionDelegateProxy(owner: self)
            delegateProxy = proxy
            session.delegate = proxy
        }
        if session.activationState != .activated {
            session.activate()
        } else {
            refreshSessionFlags(session)
        }
        #endif
    }

    func isPinned(_ sessionClientID: UUID) -> Bool {
        pinnedSessionClientIDs.contains(sessionClientID)
    }

    @discardableResult
    func togglePinned(_ sessionClientID: UUID, appSession: AppSession) -> Bool {
        guard !appSession.isTutorialNotebook else { return false }
        if let idx = pinnedSessionClientIDs.firstIndex(of: sessionClientID) {
            pinnedSessionClientIDs.remove(at: idx)
            persistPins()
            pushSnapshot(appSession: appSession)
            return false
        } else {
            pinnedSessionClientIDs.insert(sessionClientID, at: 0)
            if pinnedSessionClientIDs.count > WatchBenchWireKeys.maxPinnedSessions {
                pinnedSessionClientIDs = Array(pinnedSessionClientIDs.prefix(WatchBenchWireKeys.maxPinnedSessions))
            }
            persistPins()
            pushSnapshot(appSession: appSession)
            return true
        }
    }

    func pushSnapshot(
        appSession: AppSession,
        activeSessionClientID: UUID? = nil,
        activeStepIndex: Int? = nil
    ) {
        guard !appSession.isTutorialNotebook else { return }
        self.appSession = appSession
        if let activeSessionClientID {
            recentActiveSessionClientID = activeSessionClientID
            UserDefaults.standard.set(activeSessionClientID.uuidString, forKey: Self.recentActiveSessionKey)
        }
        var overrides: [UUID: Int] = [:]
        if let activeSessionClientID, let activeStepIndex {
            overrides[activeSessionClientID] = activeStepIndex
        }
        let snapshot = buildSnapshot(from: appSession, activeStepOverrides: overrides)
        #if os(iOS)
        guard WCSession.isSupported() else { return }
        let wcSession = WCSession.default
        if wcSession.activationState != .activated {
            activate(appSession: appSession)
            return
        }
        refreshSessionFlags(wcSession)
        guard wcSession.isPaired else { return }
        do {
            let context = try WatchBenchCodec.encodeSnapshotToContext(snapshot)
            try wcSession.updateApplicationContext(context)
            lastPushedAt = Date()
            lastSyncError = nil
        } catch {
            lastSyncError = error.localizedDescription
        }
        #else
        _ = snapshot
        #endif
    }

    func buildSnapshot(
        from appSession: AppSession,
        activeStepOverrides: [UUID: Int] = [:]
    ) -> WatchBenchSnapshot {
        let context = ModelContext(appSession.modelContainer)
        let allSessions = (try? context.fetch(FetchDescriptor<CachedSession>())) ?? []
        let allProtocols = (try? context.fetch(FetchDescriptor<CachedProtocol>())) ?? []
        let allStepReagents = (try? context.fetch(FetchDescriptor<CachedStepReagent>())) ?? []
        let allReagents = (try? context.fetch(FetchDescriptor<CachedReagent>())) ?? []
        let allStoredReagents = (try? context.fetch(FetchDescriptor<CachedStoredReagent>())) ?? []
        let allStorageObjects = (try? context.fetch(FetchDescriptor<CachedStorageObject>())) ?? []
        let allTimeKeepers = (try? context.fetch(FetchDescriptor<CachedTimeKeeper>())) ?? []
        let allStepAnnotations = (try? context.fetch(FetchDescriptor<CachedStepAnnotation>())) ?? []
        let allMetadataColumns = (try? context.fetch(FetchDescriptor<CachedMetadataColumn>())) ?? []

        let protocolsByClientID = Dictionary(uniqueKeysWithValues: allProtocols.map { ($0.clientID, $0) })
        let protocolsByServerID: [Int64: CachedProtocol] = Dictionary(
            allProtocols.compactMap { proto in proto.serverID.map { ($0, proto) } },
            uniquingKeysWith: { first, _ in first }
        )
        let reagentsByClientID: [UUID: CachedReagent] = Dictionary(
            uniqueKeysWithValues: allReagents.map { ($0.clientID, $0) }
        )
        let storageByServerID: [Int64: CachedStorageObject] = Dictionary(
            allStorageObjects.map { ($0.serverID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let storedByReagentServerID: [Int64: [CachedStoredReagent]] = Dictionary(
            grouping: allStoredReagents.filter { $0.reagentServerID != nil },
            by: { $0.reagentServerID! }
        )

        let pinnedSet = Set(pinnedSessionClientIDs)
        let candidateIDs = Set(pinnedSessionClientIDs + [recentActiveSessionClientID].compactMap { $0 })
        let matchingSessions = allSessions.filter { candidateIDs.contains($0.clientID) }

        let builtSessions: [WatchBenchSession] = matchingSessions.map { session in
            let linkedProtocols = resolveProtocols(
                for: session,
                byClientID: protocolsByClientID,
                byServerID: protocolsByServerID
            )
            let orderedStepEntries: [(String, CachedProtocolStep)] = linkedProtocols.flatMap { proto in
                proto.sections
                    .sorted { $0.order < $1.order }
                    .flatMap { section in
                        let title = (section.sectionDescription?.isEmpty == false)
                            ? section.sectionDescription!
                            : proto.protocolTitle
                        return section.steps
                            .sorted { $0.order < $1.order }
                            .map { (title, $0) }
                    }
            }

            let stepIndex: Int = {
                if let override = activeStepOverrides[session.clientID], !orderedStepEntries.isEmpty {
                    return min(max(0, override), orderedStepEntries.count - 1)
                }
                if let viewedID = session.lastViewedStepClientID,
                   let idx = orderedStepEntries.firstIndex(where: { $0.1.clientID == viewedID }) {
                    return idx
                }
                return 0
            }()

            let watchSteps: [WatchBenchStep] = orderedStepEntries.enumerated().map { index, pair in
                let (sectionTitle, step) = pair
                let attachedStepReagents = allStepReagents.filter { $0.stepClientID == step.clientID }
                let pairs: [(stepReagent: CachedStepReagent, reagent: CachedReagent)] = attachedStepReagents.compactMap { sr in
                    guard let reagent = reagentsByClientID[sr.reagentClientID] else { return nil }
                    return (sr, reagent)
                }
                let plainText = StepTemplateRenderer.renderPlainText(
                    stepDescription: step.stepDescription,
                    reagents: pairs
                )

                let watchReagents: [WatchBenchStepReagent] = pairs.map { sr, reagent in
                    let bestStored = reagent.serverID
                        .flatMap { storedByReagentServerID[$0] }?
                        .sorted { $0.currentQuantity > $1.currentQuantity }
                        .first
                    let crumb = bestStored?.storageObjectServerID.flatMap {
                        breadcrumb(for: $0, byID: storageByServerID)
                    } ?? bestStored?.storageObjectName
                    return WatchBenchStepReagent(
                        stepReagentServerID: sr.serverID,
                        reagentName: reagent.name,
                        requiredQuantity: sr.quantity,
                        unit: reagent.unit,
                        linkedStoredReagentClientID: bestStored?.clientID,
                        storedReagentCurrentQuantity: bestStored?.currentQuantity,
                        storedReagentUnit: bestStored?.reagentUnit ?? reagent.unit,
                        locationBreadcrumb: crumb
                    )
                }

                let existingTK = allTimeKeepers.first {
                    $0.sessionClientID == session.clientID && $0.stepClientID == step.clientID
                }
                let timerState: WatchBenchTimerState? = {
                    guard let preset = step.stepDuration, preset > 0 else { return nil }
                    if let tk = existingTK {
                        let startEpochMs: Int64? = tk.startTime.flatMap { Self.parseEpochMs($0) }
                        return WatchBenchTimerState(
                            timeKeeperClientID: tk.clientID,
                            started: tk.started,
                            startTimeEpochMs: startEpochMs,
                            currentDurationSeconds: tk.currentDuration,
                            originalDurationSeconds: tk.originalDuration > 0 ? tk.originalDuration : preset
                        )
                    }
                    return WatchBenchTimerState(
                        timeKeeperClientID: nil,
                        started: false,
                        startTimeEpochMs: nil,
                        currentDurationSeconds: preset,
                        originalDurationSeconds: preset
                    )
                }()

                let notes = allStepAnnotations
                    .filter { $0.sessionClientID == session.clientID && $0.stepClientID == step.clientID && !$0.scratched }
                    .sorted { $0.createdAt > $1.createdAt }
                    .prefix(WatchBenchWireKeys.maxRecentNotesPerStep)
                    .map { note in
                        let display = !note.annotationText.isEmpty
                            ? note.annotationText
                            : (note.transcription?.isEmpty == false ? note.transcription! : "[\(note.annotationType)]")
                        return WatchBenchNote(
                            id: note.clientID,
                            text: display,
                            createdAtEpochMs: Self.parseEpochMs(note.createdAt) ?? 0
                        )
                    }

                return WatchBenchStep(
                    stepClientID: step.clientID,
                    stepServerID: step.serverID,
                    sectionTitle: sectionTitle,
                    stepNumber: index + 1,
                    plainInstructions: plainText,
                    presetDurationSeconds: step.stepDuration,
                    timer: timerState,
                    reagents: watchReagents,
                    recentNotes: Array(notes)
                )
            }

            let metadataSummary: [WatchBenchMetadataItem] = allMetadataColumns
                .filter { !$0.hidden && ($0.value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
                .prefix(8)
                .map { col in
                    WatchBenchMetadataItem(
                        label: col.displayName ?? col.name,
                        value: col.value ?? ""
                    )
                }

            return WatchBenchSession(
                sessionClientID: session.clientID,
                sessionServerID: session.serverID,
                name: session.name ?? "Untitled Session",
                activeStepIndex: stepIndex,
                isPinned: pinnedSet.contains(session.clientID),
                metadataSummary: metadataSummary,
                steps: watchSteps
            )
        }

        let selected = WatchBenchReconciler.selectCachedSessions(
            pinnedIDs: pinnedSessionClientIDs,
            recentActiveID: recentActiveSessionClientID,
            allAvailable: builtSessions
        )

        let instanceLabel: String = {
            if let name = appSession.activeInstance?.label, !name.isEmpty {
                return name
            }
            if let restoredName = appSession.activeRestoredNotebook?.label, !restoredName.isEmpty {
                return restoredName
            }
            return appSession.isStandalone ? "Offline Notebook" : "Cupcake LIMS"
        }()

        return WatchBenchSnapshot(
            instanceLabel: instanceLabel,
            sessions: selected
        )
    }

    func ingestActions(
        _ actions: [WatchBenchAction],
        audioFileURLs: [UUID: URL] = [:],
        appSession: AppSession
    ) async {
        let context = ModelContext(appSession.modelContainer)
        let services = appSession.makeSyncServices()
        var didMutate = false

        for action in actions.sorted(by: { $0.occurredAtEpochMs < $1.occurredAtEpochMs }) {
            guard deduplicator.markIfNew(action.actionID) else { continue }
            didMutate = true

            switch action.kind {
            case .timer(let operation):
                await ingestTimerAction(action: action, operation: operation, context: context, services: services, appSession: appSession)
            case .addNote(let text):
                await ingestTextNote(sessionClientID: action.sessionClientID, stepClientID: action.stepClientID, text: "[Watch] \(text)", context: context, services: services, appSession: appSession)
            case .addVariation(let text):
                await ingestTextNote(sessionClientID: action.sessionClientID, stepClientID: action.stepClientID, text: "[Variation] [Watch] \(text)", context: context, services: services, appSession: appSession)
            case .deductReagent(let stepReagentServerID, let storedReagentClientID, let reagentName, let quantity, let unit):
                await ingestReagentDeduction(
                    action: action,
                    stepReagentServerID: stepReagentServerID,
                    storedReagentClientID: storedReagentClientID,
                    reagentName: reagentName,
                    quantity: quantity,
                    unit: unit,
                    context: context,
                    services: services,
                    appSession: appSession
                )
            case .audioNote:
                if let fileURL = audioFileURLs[action.actionID] {
                    await ingestAudioNote(action: action, fileURL: fileURL, services: services, appSession: appSession)
                }
            case .stepProgress(let activeStepIndex):
                updateSessionStepCursor(sessionClientID: action.sessionClientID, activeStepIndex: activeStepIndex, context: context)
            }
        }

        if didMutate {
            persistDeduplicator()
            lastReceivedActionAt = Date()
            pushSnapshot(appSession: appSession)
        }
    }

    private func ingestTimerAction(
        action: WatchBenchAction,
        operation: WatchBenchTimerOperation,
        context: ModelContext,
        services: SyncServices,
        appSession: AppSession
    ) async {
        let allSteps = (try? context.fetch(FetchDescriptor<CachedProtocolStep>())) ?? []
        guard let step = allSteps.first(where: { $0.clientID == action.stepClientID }),
              let preset = step.stepDuration, preset > 0 else {
            return
        }
        let allKeepers = (try? context.fetch(FetchDescriptor<CachedTimeKeeper>())) ?? []
        let existing = allKeepers.first {
            $0.sessionClientID == action.sessionClientID && $0.stepClientID == action.stepClientID
        }
        guard appSession.isEditableInContext(serverID: existing?.serverID) else { return }
        let currentState: WatchBenchTimerState? = existing.map { tk in
            let startMs = tk.startTime
                .flatMap { ISO8601DateFormatter().date(from: $0) }
                .map { Int64($0.timeIntervalSince1970 * 1000) }
            return WatchBenchTimerState(
                timeKeeperClientID: tk.clientID,
                started: tk.started,
                startTimeEpochMs: startMs,
                currentDurationSeconds: tk.currentDuration,
                originalDurationSeconds: tk.originalDuration > 0 ? tk.originalDuration : preset
            )
        }
        guard let reconciled = WatchBenchReconciler.reconcileTimer(
            current: currentState,
            presetDurationSeconds: preset,
            operation: operation,
            occurredAtEpochMs: action.occurredAtEpochMs
        ) else {
            return
        }

        let startISO: String? = reconciled.startTimeEpochMs.map {
            ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double($0) / 1000.0))
        }
        let target: CachedTimeKeeper
        if let existing {
            existing.started = reconciled.started
            existing.startTime = startISO
            existing.currentDuration = reconciled.currentDurationSeconds
            existing.originalDuration = reconciled.originalDurationSeconds
            target = existing
        } else {
            let created = CachedTimeKeeper(
                serverID: nil,
                sessionClientID: action.sessionClientID,
                stepClientID: action.stepClientID,
                started: reconciled.started,
                startTime: startISO,
                currentDuration: reconciled.currentDurationSeconds,
                originalDuration: reconciled.originalDurationSeconds
            )
            context.insert(created)
            target = created
        }
        try? context.save()

        let tkAction: TimeKeeperActionKind
        switch operation {
        case .start:
            tkAction = .start
            let remaining = reconciled.remainingSeconds(at: Int64(Date().timeIntervalSince1970 * 1000))
            if remaining > 0 {
                LocalTimerAlertScheduler.schedule(timerClientID: target.clientID, stepDescription: step.stepDescription, remainingSeconds: remaining)
            }
        case .pause:
            tkAction = .stop
            LocalTimerAlertScheduler.cancel(timerClientID: target.clientID)
        case .reset:
            tkAction = .reset
            LocalTimerAlertScheduler.cancel(timerClientID: target.clientID)
        }

        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueTimeKeeperAction(clientID: target.clientID, action: tkAction)
        } else {
            do {
                try await services.timeKeeperSync.syncLocalAction(clientID: target.clientID, action: tkAction)
            } catch {
                try? await services.outboxSync.enqueueTimeKeeperAction(clientID: target.clientID, action: tkAction)
            }
        }
    }

    private func ingestTextNote(
        sessionClientID: UUID,
        stepClientID: UUID,
        text: String,
        context: ModelContext,
        services: SyncServices,
        appSession: AppSession
    ) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let note = CachedStepAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            annotationText: trimmed,
            annotationType: "text"
        )
        context.insert(note)
        try? context.save()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
        } else {
            do {
                try await services.stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: note.clientID)
            } catch {
                try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
            }
        }
    }

    private func ingestReagentDeduction(
        action: WatchBenchAction,
        stepReagentServerID: Int64?,
        storedReagentClientID: UUID,
        reagentName: String,
        quantity: Double,
        unit: String,
        context: ModelContext,
        services: SyncServices,
        appSession: AppSession
    ) async {
        let allStored = (try? context.fetch(FetchDescriptor<CachedStoredReagent>())) ?? []
        guard let stored = allStored.first(where: { $0.clientID == storedReagentClientID }) else { return }
        let allSessions = (try? context.fetch(FetchDescriptor<CachedSession>())) ?? []
        let allSteps = (try? context.fetch(FetchDescriptor<CachedProtocolStep>())) ?? []
        let sessionServerID = allSessions.first(where: { $0.clientID == action.sessionClientID })?.serverID
        let stepServerID = allSteps.first(where: { $0.clientID == action.stepClientID })?.serverID

        stored.currentQuantity = max(0, stored.currentQuantity - quantity)
        let record = CachedReagentAction(
            storedReagentClientID: stored.clientID,
            actionType: "reserve",
            quantity: quantity,
            notes: "[Watch] Reserved \(quantity.formatted()) \(unit) of \(reagentName)",
            sessionServerID: sessionServerID,
            stepServerID: stepServerID,
            stepReagentServerID: stepReagentServerID
        )
        context.insert(record)
        try? context.save()

        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueCreateReagentAction(clientID: record.clientID)
        } else {
            do {
                try await services.inventorySync.syncLocallyCreatedReagentAction(clientID: record.clientID)
            } catch {
                try? await services.outboxSync.enqueueCreateReagentAction(clientID: record.clientID)
            }
        }
    }

    private func ingestAudioNote(
        action: WatchBenchAction,
        fileURL: URL,
        services: SyncServices,
        appSession: AppSession
    ) async {
        var vttTranscription: String?
        var language: String?
        let languageCode = UserDefaults.standard.string(forKey: "spokenLanguageCode") ?? Locale.current.identifier
        let engineKind = appSession.transcriptionEngineOverride ?? TranscriptionEngineFactory.selectedEngineKind
        let engine = TranscriptionEngineFactory.makeEngine(kind: engineKind)
        let vocabularyContext = appSession.modelContainer.mainContext
        let vocab = protocolVocabulary(for: action, context: vocabularyContext)
        if let result = try? await engine.transcribe(fileURL: fileURL, languageCode: languageCode, vocabulary: vocab),
           !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let text = DictationTerms.normalized(result.text, vocabulary: vocab, in: vocabularyContext)
            let segments = DictationTerms.normalized(result.segments, vocabulary: vocab, in: vocabularyContext)
            vttTranscription = segments.isEmpty ? text : WebVTTFormatter.format(segments: segments)
            language = Locale(identifier: languageCode).language.languageCode?.identifier
        }
        guard let clientID = try? await services.stepAnnotationSync.createAudioAnnotation(
            sessionClientID: action.sessionClientID,
            stepClientID: action.stepClientID,
            recordedFileURL: fileURL,
            transcription: vttTranscription,
            language: language,
            translation: nil
        ) else {
            return
        }
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueCreateStepAudioAnnotation(clientID: clientID)
        } else {
            do {
                try await services.stepAnnotationSync.syncLocallyCreatedAudioAnnotation(clientID: clientID)
            } catch {
                try? await services.outboxSync.enqueueCreateStepAudioAnnotation(clientID: clientID)
            }
        }
    }

    private func protocolVocabulary(for action: WatchBenchAction, context: ModelContext) -> [String] {
        let allSessions = (try? context.fetch(FetchDescriptor<CachedSession>())) ?? []
        guard let session = allSessions.first(where: { $0.clientID == action.sessionClientID }) else {
            return DictationTerms.globalTexts(in: context)
        }
        let allProtocols = (try? context.fetch(FetchDescriptor<CachedProtocol>())) ?? []
        let byClientID = Dictionary(allProtocols.map { ($0.clientID, $0) }, uniquingKeysWith: { first, _ in first })
        let byServerID: [Int64: CachedProtocol] = Dictionary(
            allProtocols.compactMap { p in p.serverID.map { ($0, p) } },
            uniquingKeysWith: { first, _ in first }
        )
        let protocols = resolveProtocols(for: session, byClientID: byClientID, byServerID: byServerID)
        let currentStep = protocols
            .flatMap(\.sections)
            .flatMap(\.steps)
            .first { $0.clientID == action.stepClientID }
        let automatic = ProtocolTranscriptionContext.vocabulary(
            protocols: protocols,
            stepReagents: (try? context.fetch(FetchDescriptor<CachedStepReagent>())) ?? [],
            reagents: (try? context.fetch(FetchDescriptor<CachedReagent>())) ?? [],
            currentStep: currentStep
        )
        return DictationTerms.vocabulary(in: context, protocols: protocols, session: session, automatic: automatic)
    }

    private func updateSessionStepCursor(sessionClientID: UUID, activeStepIndex: Int, context: ModelContext) {
        let allSessions = (try? context.fetch(FetchDescriptor<CachedSession>())) ?? []
        let allProtocols = (try? context.fetch(FetchDescriptor<CachedProtocol>())) ?? []
        guard let session = allSessions.first(where: { $0.clientID == sessionClientID }) else { return }
        let byClientID = Dictionary(uniqueKeysWithValues: allProtocols.map { ($0.clientID, $0) })
        let byServerID: [Int64: CachedProtocol] = Dictionary(
            allProtocols.compactMap { p in p.serverID.map { ($0, p) } },
            uniquingKeysWith: { first, _ in first }
        )
        let orderedSteps = resolveProtocols(for: session, byClientID: byClientID, byServerID: byServerID)
            .flatMap { $0.sections.sorted { $0.order < $1.order } }
            .flatMap { $0.steps.sorted { $0.order < $1.order } }
        guard orderedSteps.indices.contains(activeStepIndex) else { return }
        session.lastViewedStepClientID = orderedSteps[activeStepIndex].clientID
        try? context.save()
    }

    private func resolveProtocols(
        for session: CachedSession,
        byClientID: [UUID: CachedProtocol],
        byServerID: [Int64: CachedProtocol]
    ) -> [CachedProtocol] {
        var result: [CachedProtocol] = []
        var seen: Set<UUID> = []
        for cid in session.protocolClientIDs {
            if let proto = byClientID[cid], seen.insert(proto.clientID).inserted {
                result.append(proto)
            }
        }
        for sid in session.protocolServerIDs {
            if let proto = byServerID[sid], seen.insert(proto.clientID).inserted {
                result.append(proto)
            }
        }
        return result
    }

    private func breadcrumb(for storageID: Int64, byID: [Int64: CachedStorageObject]) -> String? {
        guard var cursor = byID[storageID] else { return nil }
        var parts = [cursor.objectName]
        var visited: Set<Int64> = [cursor.serverID]
        while let parentID = cursor.storedAtServerID, !visited.contains(parentID), let parent = byID[parentID] {
            visited.insert(parentID)
            parts.append(parent.objectName)
            cursor = parent
        }
        return parts.reversed().joined(separator: " > ")
    }

    private static func parseEpochMs(_ iso: String) -> Int64? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: iso) {
            return Int64(date.timeIntervalSince1970 * 1000)
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: iso).map { Int64($0.timeIntervalSince1970 * 1000) }
    }

    private func persistPins() {
        UserDefaults.standard.set(pinnedSessionClientIDs.map(\.uuidString), forKey: Self.pinnedSessionsKey)
    }

    private func persistDeduplicator() {
        if let data = try? JSONEncoder().encode(deduplicator) {
            UserDefaults.standard.set(data, forKey: Self.deduplicatorKey)
        }
    }

    #if os(iOS)
    private func refreshSessionFlags(_ session: WCSession) {
        isPaired = session.isPaired
        isWatchAppInstalled = session.isWatchAppInstalled
        isReachable = session.isReachable
    }

    private func handleIncomingUserInfo(_ userInfo: [String: Any]) {
        guard let appSession,
              let actions = try? WatchBenchCodec.decodeActions(fromUserInfo: userInfo),
              !actions.isEmpty else {
            return
        }
        Task {
            await ingestActions(actions, appSession: appSession)
        }
    }

    private func handleIncomingAudioFile(tempURL: URL, metadata: [String: Any]?) {
        guard let appSession,
              let action = try? WatchBenchCodec.decodeAudioActionMetadata(from: metadata) else {
            return
        }
        Task {
            await ingestActions([action], audioFileURLs: [action.actionID: tempURL], appSession: appSession)
            try? FileManager.default.removeItem(at: tempURL)
        }
    }

    private final class SessionDelegateProxy: NSObject, WCSessionDelegate, @unchecked Sendable {
        weak var owner: WatchBenchSyncManager?

        init(owner: WatchBenchSyncManager) {
            self.owner = owner
        }

        func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
            Task { @MainActor [weak self] in
                guard let owner = self?.owner else { return }
                owner.refreshSessionFlags(session)
                if let error {
                    owner.lastSyncError = error.localizedDescription
                } else if let appSession = owner.appSession, session.isPaired {
                    owner.pushSnapshot(appSession: appSession)
                }
            }
        }

        func sessionDidBecomeInactive(_ session: WCSession) {}

        func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }

        func sessionWatchStateDidChange(_ session: WCSession) {
            Task { @MainActor [weak self] in
                self?.owner?.refreshSessionFlags(session)
            }
        }

        func sessionReachabilityDidChange(_ session: WCSession) {
            Task { @MainActor [weak self] in
                self?.owner?.refreshSessionFlags(session)
            }
        }

        func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
            let copied = userInfo
            Task { @MainActor [weak self] in
                self?.owner?.handleIncomingUserInfo(copied)
            }
        }

        func session(_ session: WCSession, didReceive file: WCSessionFile) {
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("watch_audio_\(UUID().uuidString).m4a")
            let copiedOK = (try? FileManager.default.copyItem(at: file.fileURL, to: destination)) != nil
            guard copiedOK else { return }
            let metadata = file.metadata
            Task { @MainActor [weak self] in
                self?.owner?.handleIncomingAudioFile(tempURL: destination, metadata: metadata)
            }
        }
    }
    #endif
}
