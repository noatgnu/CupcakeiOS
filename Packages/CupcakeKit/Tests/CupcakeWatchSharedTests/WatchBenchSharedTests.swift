import Foundation
import Testing
@testable import CupcakeWatchShared

@Suite("CupcakeWatchShared")
struct WatchBenchSharedTests {
    @Test("Round-trips WatchBenchSnapshot and WatchBenchAction payloads through WCSession dictionaries")
    func roundTripsWirePayloads() throws {
        let sessionID = UUID()
        let stepID = UUID()
        let reagentID = UUID()
        let snapshot = WatchBenchSnapshot(
            generatedAtEpochMs: 1_733_678_400_000,
            instanceLabel: "Proteomics Lab",
            sessions: [
                WatchBenchSession(
                    sessionClientID: sessionID,
                    sessionServerID: 42,
                    name: "HEp-3 Dormancy Run 1",
                    activeStepIndex: 0,
                    isPinned: true,
                    metadataSummary: [WatchBenchMetadataItem(label: "Organism", value: "Homo sapiens")],
                    steps: [
                        WatchBenchStep(
                            stepClientID: stepID,
                            stepServerID: 108,
                            sectionTitle: "Cell Lysis",
                            stepNumber: 1,
                            plainInstructions: "Resuspend pellet in ice-cold buffer.",
                            presetDurationSeconds: 300,
                            timer: WatchBenchTimerState(
                                started: false,
                                currentDurationSeconds: 300,
                                originalDurationSeconds: 300
                            ),
                            reagents: [
                                WatchBenchStepReagent(
                                    stepReagentServerID: 21,
                                    reagentName: "Trypsin Gold",
                                    requiredQuantity: 20,
                                    unit: "µg",
                                    linkedStoredReagentClientID: reagentID,
                                    storedReagentCurrentQuantity: 80,
                                    storedReagentUnit: "µg",
                                    locationBreadcrumb: "Freezer A > Shelf 2"
                                ),
                            ]
                        ),
                    ]
                ),
            ]
        )

        let context = try WatchBenchCodec.encodeSnapshotToContext(snapshot)
        let decoded = try #require(try WatchBenchCodec.decodeSnapshot(fromContext: context))
        #expect(decoded == snapshot)

        let action = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: stepID,
            occurredAtEpochMs: 1_733_678_410_000,
            kind: .deductReagent(
                stepReagentServerID: 21,
                storedReagentClientID: reagentID,
                reagentName: "Trypsin Gold",
                quantity: 20,
                unit: "µg"
            )
        )
        let userInfo = try WatchBenchCodec.encodeActionsToUserInfo([action])
        let decodedActions = try #require(try WatchBenchCodec.decodeActions(fromUserInfo: userInfo))
        #expect(decodedActions == [action])

        let audioAction = WatchBenchAction(
            sessionClientID: sessionID,
            stepClientID: stepID,
            occurredAtEpochMs: 1_733_678_420_000,
            kind: .audioNote(audioFileName: "memo_1.m4a", durationSeconds: 12.5)
        )
        let meta = try WatchBenchCodec.encodeAudioActionMetadata(audioAction)
        let decodedAudio = try #require(try WatchBenchCodec.decodeAudioActionMetadata(from: meta))
        #expect(decodedAudio == audioAction)
    }

    @Test("Reconciles preset step timers accurately across offline start, pause, and reset, and ignores untimed steps")
    func reconcilesTimersAndEnforcesPresetRule() throws {
        let untimed = WatchBenchReconciler.reconcileTimer(
            current: nil,
            presetDurationSeconds: nil,
            operation: .start,
            occurredAtEpochMs: 1_000_000
        )
        #expect(untimed == nil)

        let started = try #require(
            WatchBenchReconciler.reconcileTimer(
                current: nil,
                presetDurationSeconds: 300,
                operation: .start,
                occurredAtEpochMs: 1_000_000
            )
        )
        #expect(started.started == true)
        #expect(started.remainingSeconds(at: 1_045_000) == 255)

        let paused = try #require(
            WatchBenchReconciler.reconcileTimer(
                current: started,
                presetDurationSeconds: 300,
                operation: .pause,
                occurredAtEpochMs: 1_045_000
            )
        )
        #expect(paused.started == false)
        #expect(paused.currentDurationSeconds == 255)
        #expect(paused.remainingSeconds(at: 1_200_000) == 255)

        let reset = try #require(
            WatchBenchReconciler.reconcileTimer(
                current: paused,
                presetDurationSeconds: 300,
                operation: .reset,
                occurredAtEpochMs: 1_200_000
            )
        )
        #expect(reset.started == false)
        #expect(reset.currentDurationSeconds == 300)
        #expect(reset.originalDurationSeconds == 300)
    }

    @Test("Optimistically applies notes, variations, reagent deductions, and step progress to cached snapshot")
    func appliesOptimisticActions() {
        let sessionID = UUID()
        let step1ID = UUID()
        let step2ID = UUID()
        let storedID = UUID()
        var snapshot = WatchBenchSnapshot(
            instanceLabel: "Lab",
            sessions: [
                WatchBenchSession(
                    sessionClientID: sessionID,
                    name: "Run 1",
                    activeStepIndex: 0,
                    steps: [
                        WatchBenchStep(
                            stepClientID: step1ID,
                            sectionTitle: "Prep",
                            stepNumber: 1,
                            plainInstructions: "Weigh buffer",
                            presetDurationSeconds: 120,
                            reagents: [
                                WatchBenchStepReagent(
                                    stepReagentServerID: 1,
                                    reagentName: "DTT",
                                    requiredQuantity: 10,
                                    unit: "mg",
                                    linkedStoredReagentClientID: storedID,
                                    storedReagentCurrentQuantity: 50,
                                    storedReagentUnit: "mg"
                                ),
                            ]
                        ),
                        WatchBenchStep(
                            stepClientID: step2ID,
                            sectionTitle: "Digest",
                            stepNumber: 2,
                            plainInstructions: "Incubate"
                        ),
                    ]
                ),
            ]
        )

        snapshot = WatchBenchReconciler.apply(
            action: WatchBenchAction(sessionClientID: sessionID, stepClientID: step1ID, occurredAtEpochMs: 1000, kind: .addNote(text: "Clear solution")),
            to: snapshot
        )
        snapshot = WatchBenchReconciler.apply(
            action: WatchBenchAction(sessionClientID: sessionID, stepClientID: step1ID, occurredAtEpochMs: 2000, kind: .addVariation(text: "Incubated 25 min")),
            to: snapshot
        )
        snapshot = WatchBenchReconciler.apply(
            action: WatchBenchAction(
                sessionClientID: sessionID,
                stepClientID: step1ID,
                occurredAtEpochMs: 3000,
                kind: .deductReagent(stepReagentServerID: 1, storedReagentClientID: storedID, reagentName: "DTT", quantity: 10, unit: "mg")
            ),
            to: snapshot
        )
        snapshot = WatchBenchReconciler.apply(
            action: WatchBenchAction(sessionClientID: sessionID, stepClientID: step1ID, occurredAtEpochMs: 4000, kind: .stepProgress(activeStepIndex: 1)),
            to: snapshot
        )

        let session = snapshot.sessions[0]
        #expect(session.activeStepIndex == 1)
        #expect(session.steps[0].recentNotes.count == 2)
        #expect(session.steps[0].recentNotes[0].text == "[Variation] [Watch] Incubated 25 min")
        #expect(session.steps[0].recentNotes[1].text == "[Watch] Clear solution")
        #expect(session.steps[0].reagents[0].storedReagentCurrentQuantity == 40)
    }

    @Test("Enforces session cache limit (active session plus up to 3 pinned) and deduplicates actions")
    func enforcesSessionCacheLimitAndDeduplication() {
        let s1 = WatchBenchSession(sessionClientID: UUID(), name: "Active")
        let s2 = WatchBenchSession(sessionClientID: UUID(), name: "Pinned 1", isPinned: true)
        let s3 = WatchBenchSession(sessionClientID: UUID(), name: "Pinned 2", isPinned: true)
        let s4 = WatchBenchSession(sessionClientID: UUID(), name: "Pinned 3", isPinned: true)
        let s5 = WatchBenchSession(sessionClientID: UUID(), name: "Pinned 4 Overflow", isPinned: true)

        let selected = WatchBenchReconciler.selectCachedSessions(
            pinnedIDs: [s2.sessionClientID, s3.sessionClientID, s4.sessionClientID, s5.sessionClientID],
            recentActiveID: s1.sessionClientID,
            allAvailable: [s1, s2, s3, s4, s5]
        )
        #expect(selected.map(\.name) == ["Active", "Pinned 1", "Pinned 2", "Pinned 3"])

        var dedup = WatchBenchActionDeduplicator(maxCount: 2)
        let a1 = UUID()
        let a2 = UUID()
        let a3 = UUID()
        #expect(dedup.markIfNew(a1) == true)
        #expect(dedup.markIfNew(a1) == false)
        #expect(dedup.markIfNew(a2) == true)
        #expect(dedup.markIfNew(a3) == true)
        #expect(dedup.hasProcessed(a1) == false)
        #expect(dedup.hasProcessed(a2) == true)
        #expect(dedup.hasProcessed(a3) == true)
    }

    @Test("Prioritizes session with active running preset timer for complication summary")
    func buildsWidgetSummaryPrioritizingRunningTimer() throws {
        let idleID = UUID()
        let runningID = UUID()
        let nowMs: Int64 = 2_000_000
        let snapshot = WatchBenchSnapshot(
            instanceLabel: "Lab",
            sessions: [
                WatchBenchSession(
                    sessionClientID: idleID,
                    name: "Idle Session",
                    activeStepIndex: 0,
                    steps: [
                        WatchBenchStep(
                            stepClientID: UUID(),
                            sectionTitle: "Prep",
                            stepNumber: 1,
                            plainInstructions: "Prepare samples"
                        ),
                    ]
                ),
                WatchBenchSession(
                    sessionClientID: runningID,
                    name: "Active Digestion",
                    activeStepIndex: 0,
                    steps: [
                        WatchBenchStep(
                            stepClientID: UUID(),
                            sectionTitle: "Incubation",
                            stepNumber: 1,
                            plainInstructions: "Incubate 5 min",
                            presetDurationSeconds: 300,
                            timer: WatchBenchTimerState(
                                started: true,
                                startTimeEpochMs: nowMs - 60_000,
                                currentDurationSeconds: 300,
                                originalDurationSeconds: 300
                            )
                        ),
                    ]
                ),
            ]
        )

        let summary = try #require(
            WatchBenchReconciler.widgetSummary(from: snapshot, at: nowMs, pendingActionCount: 2)
        )
        #expect(summary.sessionClientID == runningID)
        #expect(summary.sessionName == "Active Digestion")
        #expect(summary.timerRunning == true)
        #expect(summary.timerRemainingSeconds == 240)
        #expect(summary.timerEndEpochMs == nowMs + 240_000)
        #expect(summary.pendingActionCount == 2)
        #expect(summary.deepLinkURL?.absoluteString == "cupcakewatch://session/\(runningID.uuidString)")
    }

    @Test func watchDirectBLEParserAndNoteFormattingWorkOffline() throws {
        let readings = BenchBLEGATTParser.parseSerialLine(
            "pH 7.42, 22.4 °C",
            deviceName: "BLE pH Meter"
        )
        #expect(readings.count == 2)
        let note = BenchBLESessionFormatter.formatSnapshotNote(readings: readings)
        #expect(note == "[BLE · BLE pH Meter] pH 7.42, 22.4 °C")

        let sessionID = UUID()
        let stepID = UUID()
        let snapshot = WatchBenchSnapshot(
            instanceLabel: "Proteomics Lab",
            sessions: [
                WatchBenchSession(
                    sessionClientID: sessionID,
                    name: "Buffer Prep",
                    activeStepIndex: 0,
                    steps: [
                        WatchBenchStep(
                            stepClientID: stepID,
                            sectionTitle: "Adjust pH",
                            stepNumber: 1,
                            plainInstructions: "Adjust buffer pH to 7.4"
                        ),
                    ]
                ),
            ]
        )
        let updated = WatchBenchReconciler.apply(
            action: WatchBenchAction(
                sessionClientID: sessionID,
                stepClientID: stepID,
                kind: .addNote(text: note)
            ),
            to: snapshot
        )
        #expect(updated.sessions[0].steps[0].recentNotes.first?.text == "[Watch] \(note)")
    }
}
