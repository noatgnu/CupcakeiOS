import CupcakeWatchShared
import Foundation
import WatchConnectivity
import WatchKit
import WidgetKit

@MainActor
@Observable
final class WatchBenchStore {
    private(set) var snapshot: WatchBenchSnapshot?
    private(set) var pendingActions: [WatchBenchAction] = []
    private(set) var isPhoneReachable = false
    private(set) var lastSyncedAt: Date?
    private(set) var lastError: String?

    @ObservationIgnored private var delegateProxy: SessionDelegateProxy?

    init() {
        loadFromDisk()
        injectPreviewIfRequested()
    }

    func activate() {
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
            isPhoneReachable = session.isReachable
            applyReceivedContextIfPresent(session.receivedApplicationContext)
            flushPendingActions()
        }
    }

    func session(for id: UUID) -> WatchBenchSession? {
        snapshot?.sessions.first(where: { $0.sessionClientID == id })
    }

    func setActiveStep(sessionID: UUID, index: Int) {
        guard let sess = session(for: sessionID), sess.steps.indices.contains(index) else { return }
        let stepID = sess.steps[index].stepClientID
        let action = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: stepID,
            kind: .stepProgress(activeStepIndex: index)
        )
        enqueueAndApply(action)
    }

    func toggleTimer(sessionID: UUID, step: WatchBenchStep) {
        guard step.hasPresetTimer else { return }
        let operation: WatchBenchTimerOperation = (step.timer?.started == true) ? .pause : .start
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let action = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: step.stepClientID,
            occurredAtEpochMs: nowMs,
            kind: .timer(operation: operation)
        )
        enqueueAndApply(action)
        if operation == .start {
            let remaining = WatchBenchReconciler.reconcileTimer(
                current: step.timer,
                presetDurationSeconds: step.presetDurationSeconds,
                operation: .start,
                occurredAtEpochMs: nowMs
            )?.remainingSeconds(at: nowMs) ?? (step.presetDurationSeconds ?? 0)
            WatchTimerNotifier.schedule(
                stepClientID: step.stepClientID,
                sectionTitle: step.sectionTitle,
                stepNumber: step.stepNumber,
                remainingSeconds: remaining
            )
            WatchTimerNotifier.playHaptic(.start)
        } else {
            WatchTimerNotifier.cancel(stepClientID: step.stepClientID)
            WatchTimerNotifier.playHaptic(.stop)
        }
    }

    func resetTimer(sessionID: UUID, step: WatchBenchStep) {
        guard step.hasPresetTimer else { return }
        let action = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: step.stepClientID,
            kind: .timer(operation: .reset)
        )
        enqueueAndApply(action)
        WatchTimerNotifier.cancel(stepClientID: step.stepClientID)
        WatchTimerNotifier.playHaptic(.retry)
    }

    func logNote(sessionID: UUID, stepID: UUID, text: String, isVariation: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let kind: WatchBenchActionKind = isVariation ? .addVariation(text: trimmed) : .addNote(text: trimmed)
        let action = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: stepID,
            kind: kind
        )
        enqueueAndApply(action)
        WatchTimerNotifier.playHaptic(.success)
    }

    func deductReagent(sessionID: UUID, stepID: UUID, reagent: WatchBenchStepReagent) {
        guard let storedID = reagent.linkedStoredReagentClientID else { return }
        let action = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: stepID,
            kind: .deductReagent(
                stepReagentServerID: reagent.stepReagentServerID,
                storedReagentClientID: storedID,
                reagentName: reagent.reagentName,
                quantity: reagent.requiredQuantity,
                unit: reagent.unit
            )
        )
        enqueueAndApply(action)
        WatchTimerNotifier.playHaptic(.success)
    }

    func queueAudioNote(sessionID: UUID, stepID: UUID, actionID: UUID, fileURL: URL, durationSeconds: Double) {
        let action = WatchBenchAction(
            actionID: actionID,
            sessionClientID: sessionID,
            stepClientID: stepID,
            kind: .audioNote(audioFileName: fileURL.lastPathComponent, durationSeconds: durationSeconds)
        )
        enqueueAndApply(action)
        WatchTimerNotifier.playHaptic(.success)
    }

    func flushPendingActions() {
        guard WCSession.isSupported() else { return }
        let wcSession = WCSession.default
        guard wcSession.activationState == .activated, !pendingActions.isEmpty else { return }

        var remaining: [WatchBenchAction] = []
        var nonAudioBatch: [WatchBenchAction] = []

        for action in pendingActions {
            if case .audioNote(let fileName, _) = action.kind {
                let fileURL = WatchAudioRecorder.pendingAudioDirectory().appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: fileURL.path),
                   let metadata = try? WatchBenchCodec.encodeAudioActionMetadata(action) {
                    wcSession.transferFile(fileURL, metadata: metadata)
                } else {
                    remaining.append(action)
                }
            } else {
                nonAudioBatch.append(action)
            }
        }

        if !nonAudioBatch.isEmpty {
            do {
                let userInfo = try WatchBenchCodec.encodeActionsToUserInfo(nonAudioBatch)
                wcSession.transferUserInfo(userInfo)
            } catch {
                lastError = error.localizedDescription
                remaining.append(contentsOf: nonAudioBatch)
            }
        }

        pendingActions = remaining
        saveToDisk()
    }

    private func enqueueAndApply(_ action: WatchBenchAction) {
        if let current = snapshot {
            snapshot = WatchBenchReconciler.apply(action: action, to: current)
        }
        pendingActions.append(action)
        saveToDisk()
        flushPendingActions()
    }

    private func applyReceivedContextIfPresent(_ context: [String: Any]) {
        guard let decoded = try? WatchBenchCodec.decodeSnapshot(fromContext: context) else { return }
        var merged = decoded
        for pending in pendingActions {
            merged = WatchBenchReconciler.apply(action: pending, to: merged)
        }
        snapshot = merged
        lastSyncedAt = Date(timeIntervalSince1970: Double(decoded.generatedAtEpochMs) / 1000.0)
        lastError = nil
        saveToDisk()
    }

    private func injectPreviewIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard env["CUPCAKE_WATCH_PREVIEW_SNAPSHOT"] == "1" else { return }
        let previewScreen = env["CUPCAKE_WATCH_PREVIEW_SCREEN"] ?? "sessions"
        let session1ID = UUID(uuidString: "11111111-1111-1111-1111-111111111111") ?? UUID()
        let session2ID = UUID(uuidString: "22222222-2222-2222-2222-222222222222") ?? UUID()
        let step1ID = UUID(uuidString: "33333333-3333-3333-3333-333333333333") ?? UUID()
        let step2ID = UUID(uuidString: "44444444-4444-4444-4444-444444444444") ?? UUID()
        let step3ID = UUID(uuidString: "55555555-5555-5555-5555-555555555555") ?? UUID()
        let stored1ID = UUID(uuidString: "66666666-6666-6666-6666-666666666666") ?? UUID()
        let stored2ID = UUID(uuidString: "77777777-7777-7777-7777-777777777777") ?? UUID()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let runningTimer = previewScreen == "step"

        snapshot = WatchBenchSnapshot(
            instanceLabel: "Proteomics Lab",
            sessions: [
                WatchBenchSession(
                    sessionClientID: session1ID,
                    sessionServerID: 1,
                    name: "HEp-3 Dormancy Run 1",
                    activeStepIndex: 0,
                    isPinned: true,
                    metadataSummary: [
                        WatchBenchMetadataItem(label: "Organism", value: "Homo sapiens"),
                        WatchBenchMetadataItem(label: "Tissue", value: "Cell culture"),
                    ],
                    steps: [
                        WatchBenchStep(
                            stepClientID: step1ID,
                            stepServerID: 10,
                            sectionTitle: "Cell lysis in RIPA buffer",
                            stepNumber: 1,
                            plainInstructions: "Resuspend pellet in 500 uL ice-cold RIPA buffer and incubate on ice.",
                            presetDurationSeconds: 300,
                            timer: WatchBenchTimerState(
                                started: runningTimer,
                                startTimeEpochMs: runningTimer ? (nowMs - 5_000) : nil,
                                currentDurationSeconds: 300,
                                originalDurationSeconds: 300
                            ),
                            reagents: [
                                WatchBenchStepReagent(
                                    stepReagentServerID: 1,
                                    reagentName: "RIPA Lysis Buffer",
                                    requiredQuantity: 500,
                                    unit: "µL",
                                    linkedStoredReagentClientID: stored1ID,
                                    storedReagentCurrentQuantity: 45,
                                    storedReagentUnit: "mL",
                                    locationBreadcrumb: "Cold Room > Fridge 1"
                                ),
                                WatchBenchStepReagent(
                                    stepReagentServerID: 2,
                                    reagentName: "Trypsin (MS Grade)",
                                    requiredQuantity: 20,
                                    unit: "µg",
                                    linkedStoredReagentClientID: stored2ID,
                                    storedReagentCurrentQuantity: 80,
                                    storedReagentUnit: "µg",
                                    locationBreadcrumb: "Freezer A > Shelf 2"
                                ),
                            ],
                            recentNotes: [
                                WatchBenchNote(text: "Pellets lysed cleanly on ice", createdAtEpochMs: nowMs),
                            ]
                        ),
                        WatchBenchStep(
                            stepClientID: step2ID,
                            stepServerID: 11,
                            sectionTitle: "Clarification",
                            stepNumber: 2,
                            plainInstructions: "Centrifuge lysate at 14,000 x g for 15 minutes at 4 C and transfer supernatant.",
                            presetDurationSeconds: 900
                        ),
                    ]
                ),
                WatchBenchSession(
                    sessionClientID: session2ID,
                    sessionServerID: 2,
                    name: "Protein Digestion Assay",
                    activeStepIndex: 0,
                    isPinned: false,
                    metadataSummary: [],
                    steps: [
                        WatchBenchStep(
                            stepClientID: step3ID,
                            stepServerID: 20,
                            sectionTitle: "Reduction",
                            stepNumber: 1,
                            plainInstructions: "Add 10 mM DTT and incubate at 56 C for 30 minutes.",
                            presetDurationSeconds: 1800
                        ),
                    ]
                ),
            ]
        )
        if previewScreen == "sessions" {
            pendingActions = [
                WatchBenchAction(
                    sessionClientID: session1ID,
                    stepClientID: step1ID,
                    occurredAtEpochMs: nowMs,
                    kind: .addNote(text: "Incubation started on ice")
                ),
            ]
        }
        lastSyncedAt = Date()
    }

    private func storageDirectory() -> URL {
        let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: WatchBenchWireKeys.appGroupIdentifier
        ) ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("CupcakeWatch", isDirectory: true)
    }

    private func loadFromDisk() {
        let dir = storageDirectory()
        let snapURL = dir.appendingPathComponent("snapshot.json")
        if let data = try? Data(contentsOf: snapURL),
           let loaded = try? WatchBenchCodec.decodeSnapshot(from: data) {
            snapshot = loaded
            lastSyncedAt = Date(timeIntervalSince1970: Double(loaded.generatedAtEpochMs) / 1000.0)
        }
        let queueURL = dir.appendingPathComponent("pending_actions.json")
        if let data = try? Data(contentsOf: queueURL),
           let loaded = try? JSONDecoder().decode([WatchBenchAction].self, from: data) {
            pendingActions = loaded
        }
    }

    private func saveToDisk() {
        let dir = storageDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let snapshot, let data = try? WatchBenchCodec.encodeSnapshot(snapshot) {
            try? data.write(to: dir.appendingPathComponent("snapshot.json"), options: .atomic)
        }
        if let data = try? JSONEncoder().encode(pendingActions) {
            try? data.write(to: dir.appendingPathComponent("pending_actions.json"), options: .atomic)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WatchBenchWireKeys.widgetKind)
    }

    private final class SessionDelegateProxy: NSObject, WCSessionDelegate, @unchecked Sendable {
        weak var owner: WatchBenchStore?

        init(owner: WatchBenchStore) {
            self.owner = owner
        }

        func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
            let receivedContext = session.receivedApplicationContext
            let reachable = session.isReachable
            Task { @MainActor [weak self] in
                guard let owner = self?.owner else { return }
                owner.isPhoneReachable = reachable
                if let error {
                    owner.lastError = error.localizedDescription
                }
                owner.applyReceivedContextIfPresent(receivedContext)
                owner.flushPendingActions()
            }
        }

        func sessionReachabilityDidChange(_ session: WCSession) {
            let reachable = session.isReachable
            Task { @MainActor [weak self] in
                guard let owner = self?.owner else { return }
                owner.isPhoneReachable = reachable
                if reachable {
                    owner.flushPendingActions()
                }
            }
        }

        func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
            let copied = applicationContext
            Task { @MainActor [weak self] in
                self?.owner?.applyReceivedContextIfPresent(copied)
            }
        }
    }
}
