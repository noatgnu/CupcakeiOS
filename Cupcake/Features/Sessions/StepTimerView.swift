import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import CupcakeTranscription
import CupcakeWatchShared
import SwiftData
import SwiftUI

struct StepTimerView: View {
    let sessionServerID: Int64?
    let sessionClientID: UUID
    let step: CachedProtocolStep
    let onTimeKeeperChanged: () async -> Void
    var onRequestReset: (() -> Void)? = nil

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false
    @AppStorage(BenchInputKeys.configData) private var benchInputConfigData = Data()
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif
    @Query private var timeKeepers: [CachedTimeKeeper]
    @State private var isBusy = false
    @State private var isConfirmingReset = false
    @State private var gameControllerTrigger = BenchGameControllerTrigger()

    private var benchInputConfig: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: benchInputConfigData)
    }

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var timerButtonTargetSize: CGFloat {
        AccessibleTapTargetMetrics.minimumDimension(largerTargets: largerTapTargets)
    }

    private var timeKeeper: CachedTimeKeeper? {
        timeKeepers.first(where: { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID })
    }

    private var timerIdentifierSuffix: String {
        if let serverID = step.serverID { return "\(serverID)" }
        return step.clientID.uuidString
    }

    var body: some View {
        if let stepDuration = step.stepDuration {
            let readout = HStack(spacing: 6) {
                Image(systemName: timeKeeper?.started == true ? "timer.circle.fill" : "timer")
                    .accessibilityHidden(true)
                if let timeKeeper, timeKeeper.started {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Self.format(Self.remainingSeconds(for: timeKeeper)))
                            .font(isHighContrast ? .body.monospacedDigit().weight(.bold) : .body.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                    .accessibilityIdentifier("stepTimerRemaining_\(timerIdentifierSuffix)")
                    if differentiateWithoutColor {
                        Text("Running")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                } else {
                    Text(Self.format(timeKeeper?.currentDuration ?? stepDuration))
                        .font(isHighContrast ? .body.monospacedDigit().weight(.bold) : .body.monospacedDigit())
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("stepTimerRemaining_\(timerIdentifierSuffix)")
                }
            }
            let controls = HStack(spacing: 8) {
                if !appSession.isEditableInContext(serverID: timeKeeper?.serverID) {
                    Image(systemName: "lock")
                        .foregroundStyle(isHighContrast ? .primary : .secondary)
                        .accessibilityLabel("From backup, read-only")
                        .accessibilityIdentifier("stepTimerLocked_\(timerIdentifierSuffix)")
                } else {
                    if timeKeeper?.started == true {
                        Button {
                            Task { await stop() }
                        } label: {
                            Text("Stop")
                                .font(isHighContrast ? .body.weight(.semibold) : .body)
                                #if os(iOS)
                                .frame(minWidth: timerButtonTargetSize, minHeight: timerButtonTargetSize)
                                #else
                                .frame(minWidth: largerTapTargets ? timerButtonTargetSize : nil, minHeight: largerTapTargets ? timerButtonTargetSize : nil)
                                #endif
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("stopStepTimerButton_\(timerIdentifierSuffix)")
                    } else {
                        Button {
                            Task { await start(stepDuration: stepDuration) }
                        } label: {
                            Text("Start")
                                .font(isHighContrast ? .body.weight(.semibold) : .body)
                                #if os(iOS)
                                .frame(minWidth: timerButtonTargetSize, minHeight: timerButtonTargetSize)
                                #else
                                .frame(minWidth: largerTapTargets ? timerButtonTargetSize : nil, minHeight: largerTapTargets ? timerButtonTargetSize : nil)
                                #endif
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("startStepTimerButton_\(timerIdentifierSuffix)")
                    }
                    if timeKeeper != nil {
                        Button {
                            if let onRequestReset {
                                onRequestReset()
                            } else {
                                isConfirmingReset = true
                            }
                        } label: {
                            Text("Reset")
                                .font(isHighContrast ? .body.weight(.semibold) : .body)
                                #if os(iOS)
                                .frame(minWidth: timerButtonTargetSize, minHeight: timerButtonTargetSize)
                                #else
                                .frame(minWidth: largerTapTargets ? timerButtonTargetSize : nil, minHeight: largerTapTargets ? timerButtonTargetSize : nil)
                                #endif
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("resetStepTimerButton_\(timerIdentifierSuffix)")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    #if os(iOS)
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
                    layout {
                        readout
                        if !dynamicTypeSize.isAccessibilitySize {
                            Spacer()
                        }
                        controls
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    #else
                    HStack {
                        readout
                        Spacer()
                        controls
                    }
                    #endif
                }
                if isConfirmingReset {
                    HStack(spacing: 10) {
                        Text("Reset timer?")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button(role: .destructive) {
                            isConfirmingReset = false
                            Task { await reset() }
                        } label: {
                            Text("Reset")
                                .frame(minWidth: timerButtonTargetSize, minHeight: timerButtonTargetSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: true))
                        .accessibilityIdentifier("confirmResetTimerButton_\(timerIdentifierSuffix)")
                        Button("Cancel", role: .cancel) {
                            isConfirmingReset = false
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("cancelResetTimerButton_\(timerIdentifierSuffix)")
                    }
                    .padding(10)
                    .background(
                        ReadingComfortColors.cardSurface(for: colorScheme, increasedContrast: isHighContrast),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(ReadingComfortColors.cardBorder(for: colorScheme, increasedContrast: true), lineWidth: 1.5)
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("resetTimerConfirmationBanner_\(timerIdentifierSuffix)")
                    .onKeyPress(keys: [.escape], phases: .down) { press in
                        guard isConfirmingReset, press.modifiers.isEmpty else { return .ignored }
                        isConfirmingReset = false
                        return .handled
                    }
                    .onKeyPress(phases: .down) { press in
                        guard isConfirmingReset,
                              let trigger = benchInputConfig.resolveKeyPress(
                                  keyEquivalent: press.key,
                                  characters: press.characters,
                                  modifiers: press.modifiers,
                                  isTextFieldFocused: false
                              ) else {
                            return .ignored
                        }
                        if trigger == .confirm {
                            isConfirmingReset = false
                            Task { await reset() }
                            return .handled
                        }
                        if trigger == .cancel {
                            isConfirmingReset = false
                            return .handled
                        }
                        return .ignored
                    }
                    .onAppear {
                        gameControllerTrigger.activate { trigger in
                            guard isConfirmingReset else { return }
                            if trigger == .confirm {
                                isConfirmingReset = false
                                Task { await reset() }
                            } else if trigger == .cancel {
                                isConfirmingReset = false
                            }
                        }
                    }
                    .onDisappear {
                        gameControllerTrigger.deactivate()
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
        CupcakeDuration.clock(seconds)
    }

    private func start(stepDuration: Int) async {
        isBusy = true
        defer { isBusy = false }
        await StepTimerActions.start(
            existing: timeKeeper,
            step: step,
            stepDuration: stepDuration,
            sessionClientID: sessionClientID,
            sessionServerID: sessionServerID,
            modelContext: modelContext,
            appSession: appSession
        )
        await onTimeKeeperChanged()
    }

    private func stop() async {
        guard let timeKeeper else { return }
        isBusy = true
        defer { isBusy = false }
        await StepTimerActions.stop(
            timeKeeper: timeKeeper,
            step: step,
            sessionServerID: sessionServerID,
            modelContext: modelContext,
            appSession: appSession
        )
        await onTimeKeeperChanged()
    }

    private func reset() async {
        guard let timeKeeper else { return }
        isBusy = true
        defer { isBusy = false }
        await StepTimerActions.reset(
            timeKeeper: timeKeeper,
            step: step,
            sessionServerID: sessionServerID,
            modelContext: modelContext,
            appSession: appSession
        )
        await onTimeKeeperChanged()
    }

    private func syncOrEnqueue(clientID: UUID, action: TimeKeeperActionKind) async {
        await StepTimerActions.syncOrEnqueue(
            clientID: clientID,
            action: action,
            step: step,
            sessionServerID: sessionServerID,
            appSession: appSession
        )
        await onTimeKeeperChanged()
    }
}

@MainActor
enum StepTimerActions {
    static func remainingSeconds(for timeKeeper: CachedTimeKeeper) -> Int {
        guard timeKeeper.started, let startTimeString = timeKeeper.startTime else {
            return timeKeeper.currentDuration
        }
        let startDate = Date.parsedISO8601(startTimeString)
        let elapsed = Int(Date().timeIntervalSince(startDate))
        return max(0, timeKeeper.currentDuration - elapsed)
    }

    static func start(
        existing: CachedTimeKeeper?,
        step: CachedProtocolStep,
        stepDuration: Int,
        sessionClientID: UUID,
        sessionServerID: Int64?,
        modelContext: ModelContext,
        appSession: AppSession
    ) async {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        let target: CachedTimeKeeper
        if let existing {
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
        let remaining = remainingSeconds(for: target)
        if appSession.isTutorialNotebook {
            appSession.reportSimulatedTutorialAction("timer notification")
        } else {
            LocalTimerAlertScheduler.schedule(
                timerClientID: target.clientID,
                stepDescription: step.stepDescription,
                remainingSeconds: remaining
            )
        }
        await syncOrEnqueue(
            clientID: target.clientID,
            action: .start,
            step: step,
            sessionServerID: sessionServerID,
            appSession: appSession
        )
    }

    static func stop(
        timeKeeper: CachedTimeKeeper,
        step: CachedProtocolStep,
        sessionServerID: Int64?,
        modelContext: ModelContext,
        appSession: AppSession
    ) async {
        let remaining = remainingSeconds(for: timeKeeper)
        timeKeeper.started = false
        timeKeeper.startTime = nil
        timeKeeper.currentDuration = remaining
        try? modelContext.save()
        if !appSession.isTutorialNotebook {
            LocalTimerAlertScheduler.cancel(timerClientID: timeKeeper.clientID)
        }
        await syncOrEnqueue(
            clientID: timeKeeper.clientID,
            action: .stop,
            step: step,
            sessionServerID: sessionServerID,
            appSession: appSession
        )
    }

    static func reset(
        timeKeeper: CachedTimeKeeper,
        step: CachedProtocolStep,
        sessionServerID: Int64?,
        modelContext: ModelContext,
        appSession: AppSession
    ) async {
        timeKeeper.started = false
        timeKeeper.startTime = nil
        timeKeeper.currentDuration = timeKeeper.originalDuration
        try? modelContext.save()
        if !appSession.isTutorialNotebook {
            LocalTimerAlertScheduler.cancel(timerClientID: timeKeeper.clientID)
        }
        await syncOrEnqueue(
            clientID: timeKeeper.clientID,
            action: .reset,
            step: step,
            sessionServerID: sessionServerID,
            appSession: appSession
        )
    }

    static func syncOrEnqueue(
        clientID: UUID,
        action: TimeKeeperActionKind,
        step: CachedProtocolStep,
        sessionServerID: Int64?,
        appSession: AppSession
    ) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline || sessionServerID == nil || step.serverID == nil {
            try? await services.outboxSync.enqueueTimeKeeperAction(clientID: clientID, action: action)
            return
        }
        do {
            try await services.timeKeeperSync.syncLocalAction(clientID: clientID, action: action)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueTimeKeeperAction(clientID: clientID, action: action)
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueTimeKeeperAction(clientID: clientID, action: action)
        } catch {}
    }
}
