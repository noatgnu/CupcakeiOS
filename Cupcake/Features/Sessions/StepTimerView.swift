import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI

struct StepTimerView: View {
    let sessionServerID: Int64?
    let sessionClientID: UUID
    let step: CachedProtocolStep
    let onTimeKeeperChanged: () async -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Query private var timeKeepers: [CachedTimeKeeper]
    @State private var isBusy = false

    private var timeKeeper: CachedTimeKeeper? {
        timeKeepers.first(where: { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID })
    }

    private var timerIdentifierSuffix: String {
        if let serverID = step.serverID { return "\(serverID)" }
        return step.clientID.uuidString
    }

    var body: some View {
        if let stepDuration = step.stepDuration {
            HStack {
                Image(systemName: "timer")
                if let timeKeeper, timeKeeper.started {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Self.format(Self.remainingSeconds(for: timeKeeper)))
                            .font(.body.monospacedDigit())
                    }
                    .accessibilityIdentifier("stepTimerRemaining_\(timerIdentifierSuffix)")
                } else {
                    Text(Self.format(timeKeeper?.currentDuration ?? stepDuration))
                        .font(.body.monospacedDigit())
                        .accessibilityIdentifier("stepTimerRemaining_\(timerIdentifierSuffix)")
                }
                Spacer()
                if !appSession.isEditableInContext(serverID: timeKeeper?.serverID) {
                    Image(systemName: "lock")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("From backup, read-only")
                        .accessibilityIdentifier("stepTimerLocked_\(timerIdentifierSuffix)")
                } else {
                    if timeKeeper?.started == true {
                        Button {
                            Task { await stop() }
                        } label: {
                            Text("Stop")
                                #if os(iOS)
                                .frame(minWidth: 44, minHeight: 44)
                                #endif
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("stopStepTimerButton_\(timerIdentifierSuffix)")
                    } else {
                        Button {
                            Task { await start(stepDuration: stepDuration) }
                        } label: {
                            Text("Start")
                                #if os(iOS)
                                .frame(minWidth: 44, minHeight: 44)
                                #endif
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("startStepTimerButton_\(timerIdentifierSuffix)")
                    }
                    if timeKeeper != nil {
                        Button {
                            Task { await reset() }
                        } label: {
                            Text("Reset")
                                #if os(iOS)
                                .frame(minWidth: 44, minHeight: 44)
                                #endif
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("resetStepTimerButton_\(timerIdentifierSuffix)")
                    }
                }
            }
            .buttonStyle(.borderless)
            .disabled(isBusy)
            .tutorialAnchor("session.stepTimer.\(step.clientID.uuidString.lowercased())", setAccessibilityIdentifier: false)
        }
    }

    private static func remainingSeconds(for timeKeeper: CachedTimeKeeper) -> Int {
        guard timeKeeper.started, let startTimeString = timeKeeper.startTime else {
            return timeKeeper.currentDuration
        }
        let startDate = Date.parsedISO8601(startTimeString)
        let elapsed = Int(Date().timeIntervalSince(startDate))
        return max(0, timeKeeper.currentDuration - elapsed)
    }

    private static func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func start(stepDuration: Int) async {
        isBusy = true
        defer { isBusy = false }

        let nowISO = ISO8601DateFormatter().string(from: Date())
        let target: CachedTimeKeeper
        if let existing = timeKeeper {
            existing.started = true
            existing.startTime = nowISO
            target = existing
        } else {
            let created = CachedTimeKeeper(
                sessionClientID: sessionClientID,
                stepClientID: step.clientID,
                started: true,
                startTime: nowISO,
                currentDuration: stepDuration,
                originalDuration: stepDuration
            )
            modelContext.insert(created)
            target = created
        }
        try? modelContext.save()
        let remaining = Self.remainingSeconds(for: target)
        if appSession.isTutorialNotebook {
            appSession.reportSimulatedTutorialAction("timer notification")
        } else {
            LocalTimerAlertScheduler.schedule(
                timerClientID: target.clientID,
                stepDescription: step.stepDescription,
                remainingSeconds: remaining
            )
        }
        await syncOrEnqueue(clientID: target.clientID, action: .start)
    }

    private func stop() async {
        guard let timeKeeper else { return }
        isBusy = true
        defer { isBusy = false }

        let remaining = Self.remainingSeconds(for: timeKeeper)
        timeKeeper.started = false
        timeKeeper.startTime = nil
        timeKeeper.currentDuration = remaining
        try? modelContext.save()
        if !appSession.isTutorialNotebook {
            LocalTimerAlertScheduler.cancel(timerClientID: timeKeeper.clientID)
        }
        await syncOrEnqueue(clientID: timeKeeper.clientID, action: .stop)
    }

    private func reset() async {
        guard let timeKeeper else { return }
        isBusy = true
        defer { isBusy = false }

        timeKeeper.started = false
        timeKeeper.startTime = nil
        timeKeeper.currentDuration = timeKeeper.originalDuration
        try? modelContext.save()
        if !appSession.isTutorialNotebook {
            LocalTimerAlertScheduler.cancel(timerClientID: timeKeeper.clientID)
        }
        await syncOrEnqueue(clientID: timeKeeper.clientID, action: .reset)
    }

    private func syncOrEnqueue(clientID: UUID, action: TimeKeeperActionKind) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline || sessionServerID == nil || step.serverID == nil {
            try? await services.outboxSync.enqueueTimeKeeperAction(clientID: clientID, action: action)
            return
        }
        do {
            try await services.timeKeeperSync.syncLocalAction(clientID: clientID, action: action)
            await onTimeKeeperChanged()
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueTimeKeeperAction(clientID: clientID, action: action)
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueTimeKeeperAction(clientID: clientID, action: action)
        } catch {}
    }
}
