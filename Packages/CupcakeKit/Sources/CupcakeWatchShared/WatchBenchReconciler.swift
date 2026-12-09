import Foundation

public enum WatchBenchReconciler {
    public static func reconcileTimer(
        current: WatchBenchTimerState?,
        presetDurationSeconds: Int?,
        operation: WatchBenchTimerOperation,
        occurredAtEpochMs: Int64
    ) -> WatchBenchTimerState? {
        guard let preset = presetDurationSeconds, preset > 0 else {
            return nil
        }
        var state = current ?? WatchBenchTimerState(
            timeKeeperClientID: nil,
            started: false,
            startTimeEpochMs: nil,
            currentDurationSeconds: preset,
            originalDurationSeconds: preset
        )
        switch operation {
        case .start:
            if state.started {
                return state
            }
            if state.currentDurationSeconds <= 0 {
                state.currentDurationSeconds = preset
            }
            state.started = true
            state.startTimeEpochMs = occurredAtEpochMs
            if state.originalDurationSeconds <= 0 {
                state.originalDurationSeconds = preset
            }
            return state
        case .pause:
            if state.started {
                state.currentDurationSeconds = state.remainingSeconds(at: occurredAtEpochMs)
            }
            state.started = false
            state.startTimeEpochMs = nil
            return state
        case .reset:
            state.started = false
            state.startTimeEpochMs = nil
            state.currentDurationSeconds = preset
            state.originalDurationSeconds = preset
            return state
        }
    }

    public static func apply(action: WatchBenchAction, to snapshot: WatchBenchSnapshot) -> WatchBenchSnapshot {
        var updated = snapshot
        guard let sessionIdx = updated.sessions.firstIndex(where: { $0.sessionClientID == action.sessionClientID }) else {
            return updated
        }
        var session = updated.sessions[sessionIdx]
        if case .stepProgress(let activeStepIndex) = action.kind {
            if !session.steps.isEmpty {
                session.activeStepIndex = min(max(0, activeStepIndex), session.steps.count - 1)
            }
            updated.sessions[sessionIdx] = session
            return updated
        }
        guard let stepIdx = session.steps.firstIndex(where: { $0.stepClientID == action.stepClientID }) else {
            return updated
        }
        var step = session.steps[stepIdx]
        switch action.kind {
        case .timer(let operation):
            step.timer = reconcileTimer(
                current: step.timer,
                presetDurationSeconds: step.presetDurationSeconds,
                operation: operation,
                occurredAtEpochMs: action.occurredAtEpochMs
            )
        case .addNote(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let note = WatchBenchNote(id: action.actionID, text: "[Watch] \(trimmed)", createdAtEpochMs: action.occurredAtEpochMs)
                step.recentNotes.insert(note, at: 0)
                if step.recentNotes.count > WatchBenchWireKeys.maxRecentNotesPerStep {
                    step.recentNotes = Array(step.recentNotes.prefix(WatchBenchWireKeys.maxRecentNotesPerStep))
                }
            }
        case .addVariation(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let note = WatchBenchNote(id: action.actionID, text: "[Variation] [Watch] \(trimmed)", createdAtEpochMs: action.occurredAtEpochMs)
                step.recentNotes.insert(note, at: 0)
                if step.recentNotes.count > WatchBenchWireKeys.maxRecentNotesPerStep {
                    step.recentNotes = Array(step.recentNotes.prefix(WatchBenchWireKeys.maxRecentNotesPerStep))
                }
            }
        case .audioNote(_, let durationSeconds):
            let secs = max(1, Int(durationSeconds.rounded()))
            let note = WatchBenchNote(id: action.actionID, text: "[Watch Audio · \(secs)s · pending transcription]", createdAtEpochMs: action.occurredAtEpochMs)
            step.recentNotes.insert(note, at: 0)
            if step.recentNotes.count > WatchBenchWireKeys.maxRecentNotesPerStep {
                step.recentNotes = Array(step.recentNotes.prefix(WatchBenchWireKeys.maxRecentNotesPerStep))
            }
        case .deductReagent(_, let storedReagentClientID, _, let quantity, _):
            for idx in step.reagents.indices {
                if step.reagents[idx].linkedStoredReagentClientID == storedReagentClientID,
                   let current = step.reagents[idx].storedReagentCurrentQuantity {
                    step.reagents[idx].storedReagentCurrentQuantity = max(0, current - quantity)
                }
            }
        case .stepProgress:
            break
        }
        session.steps[stepIdx] = step
        updated.sessions[sessionIdx] = session
        return updated
    }

    public static func selectCachedSessions(
        pinnedIDs: [UUID],
        recentActiveID: UUID?,
        allAvailable: [WatchBenchSession]
    ) -> [WatchBenchSession] {
        let byID = Dictionary(uniqueKeysWithValues: allAvailable.map { ($0.sessionClientID, $0) })
        var ordered: [WatchBenchSession] = []
        var seen: Set<UUID> = []

        if let recentActiveID, let active = byID[recentActiveID] {
            ordered.append(active)
            seen.insert(recentActiveID)
        }
        var pinnedCount = 0
        for id in pinnedIDs where pinnedCount < WatchBenchWireKeys.maxPinnedSessions {
            if seen.contains(id) {
                pinnedCount += 1
                continue
            }
            if let session = byID[id] {
                ordered.append(session)
                seen.insert(id)
                pinnedCount += 1
            }
            if ordered.count >= WatchBenchWireKeys.maxTotalSessions {
                break
            }
        }
        return Array(ordered.prefix(WatchBenchWireKeys.maxTotalSessions))
    }

    public static func widgetSummary(
        from snapshot: WatchBenchSnapshot?,
        at nowEpochMs: Int64,
        pendingActionCount: Int = 0
    ) -> WatchBenchWidgetSummary? {
        guard let snapshot, !snapshot.sessions.isEmpty else { return nil }

        let prioritizedSession: WatchBenchSession = snapshot.sessions.first { session in
            guard !session.steps.isEmpty else { return false }
            let idx = min(max(0, session.activeStepIndex), session.steps.count - 1)
            let step = session.steps[idx]
            return step.hasPresetTimer && step.timer?.started == true
        } ?? snapshot.sessions[0]

        guard !prioritizedSession.steps.isEmpty else {
            return WatchBenchWidgetSummary(
                sessionClientID: prioritizedSession.sessionClientID,
                sessionName: prioritizedSession.name,
                stepNumber: 1,
                totalSteps: 1,
                sectionTitle: snapshot.instanceLabel,
                timerRunning: false,
                timerEndEpochMs: nil,
                timerRemainingSeconds: nil,
                timerPresetSeconds: nil,
                pendingActionCount: pendingActionCount
            )
        }

        let idx = min(max(0, prioritizedSession.activeStepIndex), prioritizedSession.steps.count - 1)
        let step = prioritizedSession.steps[idx]
        let preset = (step.presetDurationSeconds ?? 0) > 0 ? step.presetDurationSeconds : nil

        let remaining: Int?
        let endEpochMs: Int64?
        let running: Bool
        if let preset {
            if let timer = step.timer {
                let rem = timer.remainingSeconds(at: nowEpochMs)
                remaining = rem
                running = timer.started && rem > 0
                endEpochMs = running ? (nowEpochMs + Int64(rem) * 1000) : nil
            } else {
                remaining = preset
                running = false
                endEpochMs = nil
            }
        } else {
            remaining = nil
            running = false
            endEpochMs = nil
        }

        return WatchBenchWidgetSummary(
            sessionClientID: prioritizedSession.sessionClientID,
            sessionName: prioritizedSession.name,
            stepNumber: step.stepNumber,
            totalSteps: prioritizedSession.steps.count,
            sectionTitle: step.sectionTitle,
            timerRunning: running,
            timerEndEpochMs: endEpochMs,
            timerRemainingSeconds: remaining,
            timerPresetSeconds: preset,
            pendingActionCount: pendingActionCount
        )
    }
}

public struct WatchBenchActionDeduplicator: Codable, Equatable, Sendable {
    public private(set) var processedOrder: [UUID]
    public let maxCount: Int

    public init(processedOrder: [UUID] = [], maxCount: Int = 500) {
        self.processedOrder = processedOrder
        self.maxCount = max(1, maxCount)
    }

    public func hasProcessed(_ id: UUID) -> Bool {
        processedOrder.contains(id)
    }

    @discardableResult
    public mutating func markIfNew(_ id: UUID) -> Bool {
        guard !processedOrder.contains(id) else { return false }
        processedOrder.append(id)
        if processedOrder.count > maxCount {
            processedOrder.removeFirst(processedOrder.count - maxCount)
        }
        return true
    }
}

public enum WatchBenchCodec {
    private static let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return enc
    }()

    private static let decoder = JSONDecoder()

    public static func encodeSnapshot(_ snapshot: WatchBenchSnapshot) throws -> Data {
        try encoder.encode(snapshot)
    }

    public static func decodeSnapshot(from data: Data) throws -> WatchBenchSnapshot {
        try decoder.decode(WatchBenchSnapshot.self, from: data)
    }

    public static func encodeSnapshotToContext(_ snapshot: WatchBenchSnapshot) throws -> [String: Any] {
        let data = try encodeSnapshot(snapshot)
        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw CocoaError(.coderInvalidValue)
        }
        return [WatchBenchWireKeys.snapshotContextKey: jsonString]
    }

    public static func decodeSnapshot(fromContext context: [String: Any]) throws -> WatchBenchSnapshot? {
        guard let jsonString = context[WatchBenchWireKeys.snapshotContextKey] as? String,
              let data = jsonString.data(using: .utf8) else {
            return nil
        }
        return try decodeSnapshot(from: data)
    }

    public static func encodeActionsToUserInfo(_ actions: [WatchBenchAction]) throws -> [String: Any] {
        let data = try encoder.encode(actions)
        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw CocoaError(.coderInvalidValue)
        }
        return [WatchBenchWireKeys.actionBatchUserInfoKey: jsonString]
    }

    public static func decodeActions(fromUserInfo userInfo: [String: Any]) throws -> [WatchBenchAction]? {
        guard let jsonString = userInfo[WatchBenchWireKeys.actionBatchUserInfoKey] as? String,
              let data = jsonString.data(using: .utf8) else {
            return nil
        }
        return try decoder.decode([WatchBenchAction].self, from: data)
    }

    public static func encodeAudioActionMetadata(_ action: WatchBenchAction) throws -> [String: Any] {
        let data = try encoder.encode(action)
        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw CocoaError(.coderInvalidValue)
        }
        return [WatchBenchWireKeys.audioActionMetadataKey: jsonString]
    }

    public static func decodeAudioActionMetadata(from metadata: [String: Any]?) throws -> WatchBenchAction? {
        guard let jsonString = metadata?[WatchBenchWireKeys.audioActionMetadataKey] as? String,
              let data = jsonString.data(using: .utf8) else {
            return nil
        }
        return try decoder.decode(WatchBenchAction.self, from: data)
    }
}
