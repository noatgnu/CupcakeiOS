import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import Foundation
import SwiftUI

struct ReconcileRestoredNotebookSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    let metadata: RestoredNotebookMetadata
    let restoredStoreURL: URL

    @State private var selectedInstanceID: UUID?
    @State private var plan: NotebookReconciliation.Plan?
    @State private var approvedIDs: Set<String> = []
    @State private var discardedIDs: Set<String> = []
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var result: NotebookReconciliation.ApplyResult?
    @State private var approval: AccountApprovalState = .idle
    @State private var approvalReason = ""
    @State private var parentBlocks: [String: NotebookReconciliation.ParentBlock] = [:]
    @State private var relinkOptions: [String: [NotebookReconciliation.RelinkOption]] = [:]
    @State private var relinks: [String: NotebookReconciliation.Relink] = [:]
    @State private var appliedOperations: [String: PortablePendingOperationV1] = [:]
    @State private var appliedRelinkIDs: Set<String> = []
    @State private var sendState: SendState = .idle
    @State private var sendRows: [SendRow] = []
    @State private var targetServices: SyncServices?
    @State private var movedBackCount = 0

    enum SendState: Equatable {
        case idle
        case sending
        case done
        case failed(String)
    }

    struct SendRow: Identifiable, Equatable {
        let id: String
        let entryID: UUID
        let label: String
        var outcome: OutboxOutcome
        var detail: String?
    }

    private var parentBlockReasons: [String: String] {
        parentBlocks.filter { relinks[$0.key] == nil }.mapValues(\.reason)
    }
    @State private var parentCheck: ParentCheckState = .idle

    enum ParentCheckState: Equatable {
        case idle
        case checking
        case done
        case failed(String)
    }

    enum AccountApprovalState: Equatable {
        case idle
        case checking
        case blockedByServer
        case notRequested
        case request(BackupReplayRequestDTO)
        case unavailable(String)
    }

    private var approvedRequest: BackupReplayRequestDTO? {
        if case .request(let dto) = approval, dto.replayStatus == .approved { return dto }
        return nil
    }

    private var accountApprovedOperationIDs: Set<String> {
        Set(approvedRequest?.operationIds ?? [])
    }

    private var isDifferentAccount: Bool {
        if case .sameServerDifferentAccount = plan?.serverMatch { return true }
        return false
    }

    private var selectedInstance: KnownInstance? {
        appSession.knownInstances.first { $0.id == selectedInstanceID }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let result, let target = selectedInstance {
                    completedSection(result: result, target: target)
                } else {
                    targetServerSection
                    if let plan {
                        serverMatchSection(plan.serverMatch)
                        if isDifferentAccount {
                            accountApprovalSection(plan)
                        }
                        summarySection(plan)
                        operationsSection(plan)
                    }
                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .foregroundStyle(.red)
                        }
                    }
                    if let plan, selectedInstance != nil {
                        Section {
                            Button {
                                applyReconciliation()
                            } label: {
                                if isWorking {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text("Reconciling…")
                                    }
                                } else {
                                    Text("Apply Selected Reconciliation (\(approvedIDs.count) to queue, \(discardedIDs.count) to discard)")
                                }
                            }
                            .disabled(isWorking || (approvedIDs.isEmpty && discardedIDs.isEmpty && plan.newLocalRecordCount == 0))
                            .accessibilityIdentifier("applyReconciliationButton")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Reconnect & Reconcile")
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 480)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(result == nil ? "Cancel" : "Done") {
                        dismiss()
                    }
                    .disabled(isWorking)
                }
            }
            .onAppear {
                if selectedInstanceID == nil {
                    selectedInstanceID = matchingDefaultInstance()?.id ?? appSession.knownInstances.first?.id
                }
                refreshPlan()
            }
            .onChange(of: selectedInstanceID) { _, _ in
                approval = .idle
                refreshPlan()
            }
            .task(id: selectedInstanceID) {
                await checkParents()
                await loadApprovalState()
            }
        }
    }

    @ViewBuilder
    private var targetServerSection: some View {
        Section("Target Server Instance") {
            if appSession.knownInstances.isEmpty {
                Text("Sign in to a server instance first before reconciling this restored notebook.")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Target Server", selection: $selectedInstanceID) {
                    ForEach(appSession.knownInstances) { instance in
                        Text("\(instance.label) (\(instance.baseURLString))")
                            .tag(Optional(instance.id))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func serverMatchSection(_ match: NotebookReconciliation.ServerIdentityMatch) -> some View {
        Section("Server Identity Check") {
            switch match {
            case .exactMatch:
                Label("Matches source server and account.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            case .sameServerDifferentAccount(let src, let tgt):
                Label(
                    "Same server, different account (\(src.isEmpty ? "unknown account" : src) vs \(tgt.isEmpty ? "unknown account" : tgt)). Changes from this backup need a staff member's approval before they can be sent.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
            case .standaloneSource:
                Label("Backup came from an offline standalone notebook. Local records can be imported into this server.", systemImage: "info.circle.fill")
                    .foregroundStyle(.blue)
            case .differentServer(let src, let tgt):
                Label("Different server (\(src) vs \(tgt)). Server-bound updates and deletes are blocked.", systemImage: "exclamationmark.octagon.fill")
                    .foregroundStyle(.red)
            }
            if match.sharesServer {
                parentCheckRow
            }
        }
    }

    @ViewBuilder
    private var parentCheckRow: some View {
        switch parentCheck {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 8) {
                ProgressView()
                Text("Checking that the records these changes belong to still exist…")
            }
        case .done:
            if parentBlockReasons.isEmpty {
                Label("Every record these changes belong to is still available.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                Label(
                    "\(parentBlockReasons.count) change\(parentBlockReasons.count == 1 ? " belongs" : "s belong") to records that were deleted or are no longer available to you. They are blocked below.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.orange)
                .accessibilityIdentifier("reconcileParentsBlocked")
            }
        case .failed(let message):
            Text(message)
                .foregroundStyle(.secondary)
            Button("Check Again") { Task { await checkParents() } }
        }
    }

    @ViewBuilder
    private func accountApprovalSection(_ plan: NotebookReconciliation.Plan) -> some View {
        let needing = NotebookReconciliation.operationsNeedingAccountApproval(in: plan)
        Section {
            switch approval {
            case .idle, .checking:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Checking this server's backup policy…")
                }
            case .blockedByServer:
                Text("This server does not allow changes from another account's backup. You can still view and export the restored copy.")
                    .foregroundStyle(.secondary)
            case .unavailable(let message):
                Text(message)
                    .foregroundStyle(.secondary)
                Button("Check Again") { Task { await loadApprovalState() } }
            case .notRequested:
                if needing.isEmpty {
                    Text("No changes in this backup can be sent, so there is nothing to approve.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("A staff member must approve sending \(needing.count) change\(needing.count == 1 ? "" : "s") from this backup.")
                    TextField("Reason (optional)", text: $approvalReason, axis: .vertical)
                        .accessibilityIdentifier("replayApprovalReasonField")
                    Button("Request Approval") { Task { await requestApproval(for: needing) } }
                        .disabled(isWorking)
                        .accessibilityIdentifier("requestReplayApprovalButton")
                }
            case .request(let dto):
                approvalStatusRows(dto)
                let coverage = NotebookReconciliation.approvalCoverage(in: plan, requestedOperationIDs: dto.operationIds)
                let uncovered = coverage.uncovered
                if dto.replayStatus == .pending || dto.replayStatus == .approved, !uncovered.isEmpty {
                    Text("\(uncovered.count) more change\(uncovered.count == 1 ? " needs" : "s need") approval that this request does not cover, such as a session chosen for recreation after it was sent.")
                        .font(.caption)
                    Button("Request Approval for All Changes") {
                        Task { await requestApproval(for: coverage.replacement, replacing: dto) }
                    }
                    .disabled(isWorking)
                    .accessibilityIdentifier("requestReplayApprovalForAllButton")
                }
            }
        } header: {
            Text("Staff Approval")
        }
    }

    @ViewBuilder
    private func approvalStatusRows(_ dto: BackupReplayRequestDTO) -> some View {
        switch dto.replayStatus {
        case .pending:
            Label("Waiting for a staff member to approve request #\(dto.id).", systemImage: "hourglass")
            Button("Check Again") { Task { await loadApprovalState() } }
                .accessibilityIdentifier("checkReplayApprovalButton")
        case .approved:
            Label(
                "Approved\(dto.decidedByUsername.map { " by \($0)" } ?? ""). \(dto.operationIds.count) change\(dto.operationIds.count == 1 ? "" : "s") can be sent once.",
                systemImage: "checkmark.seal.fill"
            )
            .foregroundStyle(.green)
            if !dto.decisionNote.isEmpty {
                Text(dto.decisionNote).font(.caption).foregroundStyle(.secondary)
            }
        case .denied, .expired, .used:
            Label(
                dto.replayStatus == .denied ? "Request #\(dto.id) was denied." : dto.replayStatus == .expired ? "The approval for request #\(dto.id) expired." : "The approval for request #\(dto.id) was already used.",
                systemImage: "xmark.seal"
            )
            .foregroundStyle(.secondary)
            if !dto.decisionNote.isEmpty {
                Text(dto.decisionNote).font(.caption).foregroundStyle(.secondary)
            }
            Button("Request Again") {
                BackupReplayApprovalStore.clear(restoredID: metadata.id, instanceID: selectedInstanceID)
                approval = .notRequested
            }
        }
    }

    @ViewBuilder
    private func summarySection(_ plan: NotebookReconciliation.Plan) -> some View {
        Section("Local Records") {
            LabeledContent("Records to copy into target cache", value: "\(plan.newLocalRecordCount)")
            LabeledContent("Paused operations in backup", value: "\(plan.candidates.count)")
        }
    }

    @ViewBuilder
    private func operationsSection(_ plan: NotebookReconciliation.Plan) -> some View {
        if !plan.candidates.isEmpty {
            Section {
                ForEach(plan.candidates) { candidate in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            if candidate.isEligibleForReplay {
                                Toggle(isOn: Binding(
                                    get: { approvedIDs.contains(candidate.id) },
                                    set: { checked in
                                        if checked {
                                            approvedIDs.insert(candidate.id)
                                            discardedIDs.remove(candidate.id)
                                        } else {
                                            approvedIDs.remove(candidate.id)
                                        }
                                    }
                                )) {
                                    Text(candidate.operation.operation)
                                        .font(.subheadline.bold())
                                }
                            } else {
                                Text(candidate.operation.operation)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                        }
                        Text("Target: \(candidate.operation.targetKind.rawValue) (\(candidate.operation.relatedId)) | Previous state: \(candidate.operation.sourceState.rawValue)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(candidate.reason)
                            .font(.caption)
                            .foregroundStyle(candidate.isEligibleForReplay ? Color.secondary : Color.orange)
                        relinkControl(for: candidate)
                        if candidate.recreation == nil {
                            HStack {
                                Button(discardedIDs.contains(candidate.id) ? "Marked for Discard" : "Discard Paused Change") {
                                    if discardedIDs.contains(candidate.id) {
                                        discardedIDs.remove(candidate.id)
                                    } else {
                                        discardedIDs.insert(candidate.id)
                                        approvedIDs.remove(candidate.id)
                                    }
                                }
                                .font(.caption)
                                .buttonStyle(.borderless)
                                .foregroundStyle(discardedIDs.contains(candidate.id) ? .red : .secondary)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Paused Pending Operations Review")
            } footer: {
                Text("Only checked eligible operations will be queued into the target server's outbox. Unchecked operations remain paused in this restored copy. Each change is sent with its original request ID, so an up-to-date server ignores one that already arrived from the original device. Older servers cannot tell, so on those only queue changes you know were never synced, or they will be created twice.")
            }
        }
    }

    @ViewBuilder
    private func relinkControl(for candidate: NotebookReconciliation.Candidate) -> some View {
        if let relink = relinks[candidate.id] {
            HStack {
                Label("Was: \(parentKindName(relink.replacedParent.type)) \(relink.replacedParent.id). Now: \(relink.label).", systemImage: "arrow.triangle.branch")
                    .font(.caption)
                Spacer()
                Button("Keep Original") {
                    relinks[candidate.id] = nil
                    refreshPlan()
                }
                .font(.caption)
                .buttonStyle(.borderless)
                .disabled(isWorking)
            }
        } else if let block = parentBlocks[candidate.id], let options = relinkOptions[candidate.id] {
            if options.isEmpty {
                Text("No other \(parentKindName(block.parent.type)) you can add to is in this notebook. Discard this change, or open the target server once to download more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Menu("Choose Another \(parentKindName(block.parent.type).capitalized)…") {
                    ForEach(options) { option in
                        Button(option.label) {
                            relinks[candidate.id] = NotebookReconciliation.Relink(
                                parentClientID: option.parentClientID,
                                parent: option.parent,
                                label: option.label,
                                replacedParent: block.parent,
                                recreation: option.recreation
                            )
                            discardedIDs.remove(candidate.id)
                            refreshPlan()
                        }
                    }
                }
                .font(.caption)
                .disabled(isWorking)
                .accessibilityIdentifier("relinkMenu")
            }
        }
    }

    private func parentKindName(_ type: String) -> String {
        switch type {
        case "stored_reagent": return "stored reagent"
        case "time_keeper": return "timer"
        case "step_reagent": return "step reagent"
        default: return type
        }
    }

    @ViewBuilder
    private func sendSection(result: NotebookReconciliation.ApplyResult, target: KnownInstance) -> some View {
        Section {
            switch sendState {
            case .idle:
                Button("Send Now") {
                    Task { await sendNow(result: result, target: target) }
                }
                .accessibilityIdentifier("sendReplayedChangesButton")
            case .sending:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Sending…")
                }
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.secondary)
                Button("Try Again") {
                    Task { await sendNow(result: result, target: target) }
                }
                .accessibilityIdentifier("sendReplayedChangesButton")
            case .done:
                LabeledContent("Sent", value: "\(sendRows.filter { $0.outcome == .sent }.count)")
                    .accessibilityIdentifier("replayedSentCount")
                ForEach(sendRows.filter { $0.outcome != .sent }) { row in
                    sendRowView(row, result: result, target: target)
                }
                if movedBackCount > 0 {
                    Text("\(movedBackCount == 1 ? "1 change was" : "\(movedBackCount) changes were") moved back to \(metadata.label). Open Review again from \(metadata.label) to relink it to another record or discard it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("movedBackReplayedChanges")
                }
                if sendRows.contains(where: { if case .waiting = $0.outcome { return true } else { return false } }) {
                    Button("Send Again") {
                        Task { await sendNow(result: result, target: target) }
                    }
                    .accessibilityIdentifier("sendReplayedChangesButton")
                }
            }
        } header: {
            Text("Send to \(target.label)")
        } footer: {
            Text("Sends the queued changes now and shows what the server accepted. Anything not sent stays queued in \(target.label) and is listed under Changes the Server Rejected if the server refuses it.")
        }
    }

    @ViewBuilder
    private func sendRowView(_ row: SendRow, result: NotebookReconciliation.ApplyResult, target: KnownInstance) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch row.outcome {
            case .rejected(let reason):
                Text("Refused: \(row.label)")
                    .font(.subheadline.bold())
                Text(row.detail ?? reason)
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack {
                    Button("Retry") {
                        Task { await retry(row, result: result, target: target) }
                    }
                    .accessibilityIdentifier("retryReplayedChange_\(row.id)")
                    if canMoveBack(row) {
                        Button("Move Back") {
                            Task { await moveBack(row) }
                        }
                        .accessibilityIdentifier("moveBackReplayedChange_\(row.id)")
                    }
                    Button("Discard", role: .destructive) {
                        Task { await discard(row) }
                    }
                    .accessibilityIdentifier("discardReplayedChange_\(row.id)")
                }
                .buttonStyle(.borderless)
            case .waiting(let reason):
                Text("Not sent yet: \(row.label)")
                    .font(.subheadline.bold())
                Text(reason ?? "It stays queued and is sent the next time \(target.label) syncs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .sent:
                EmptyView()
            }
        }
        .accessibilityIdentifier("replayedChangeRow_\(row.id)")
    }

    private func sendNow(result: NotebookReconciliation.ApplyResult, target: KnownInstance) async {
        guard let services = targetServices ?? appSession.makeSyncServices(for: target) else {
            sendState = .failed("Sign in to \(target.label) to send these changes now. They stay queued and are sent the next time \(target.label) syncs.")
            return
        }
        targetServices = services
        sendState = .sending
        await services.outboxSync.replayPending()
        await refreshSendRows(result: result, target: target, services: services)
    }

    private func refreshSendRows(result: NotebookReconciliation.ApplyResult, target: KnownInstance, services: SyncServices) async {
        let pairs = result.enqueuedOperationIDs.compactMap { id in UUID(uuidString: id).map { (id, $0) } }
        let outcomes: [UUID: OutboxOutcome]
        do {
            outcomes = try await services.outboxSync.outcomes(for: pairs.map(\.1))
        } catch {
            sendState = .failed("Could not read what was sent. The changes stay queued in \(target.label).")
            return
        }
        var rows = pairs.map { id, entryID in
            SendRow(
                id: id,
                entryID: entryID,
                label: sendLabel(for: id),
                outcome: outcomes[entryID] ?? .sent,
                detail: nil
            )
        }
        let unavailable = rows.filter { $0.outcome == .rejected(OutboxService.unavailableReason) && !appliedRelinkIDs.contains($0.id) }
        let operations = unavailable.compactMap { appliedOperations[$0.id] }
        if !operations.isEmpty, let service = appSession.backupReplayService(for: target),
           let parents = try? NotebookReconciliation.serverParents(of: operations, restoredStoreURL: restoredStoreURL) {
            let items = parents.values.flatMap { $0 }.map { (type: $0.type, id: $0.id) }
            if let availability = try? await service.checkAvailability(items) {
                let blocks = NotebookReconciliation.parentBlocks(parents: parents, availability: availability)
                for index in rows.indices {
                    rows[index].detail = blocks[rows[index].id]?.reason
                }
            }
        }
        sendRows = rows
        sendState = .done
    }

    private func sendLabel(for id: String) -> String {
        guard let operation = appliedOperations[id] else { return "change" }
        guard let type = OutboxOperationType(rawValue: operation.operation) else { return operation.operation }
        let label = type.pushDisplayLabel
        return label.prefix(1).uppercased() + label.dropFirst()
    }

    private func retry(_ row: SendRow, result: NotebookReconciliation.ApplyResult, target: KnownInstance) async {
        guard let services = targetServices else { return }
        try? await services.outboxSync.retry(entryID: row.entryID)
        await sendNow(result: result, target: target)
    }

    private func canMoveBack(_ row: SendRow) -> Bool {
        metadata.pausedPendingOperations.contains { $0.id == row.id }
    }

    private func moveBack(_ row: SendRow) async {
        guard let services = targetServices,
              let operation = metadata.pausedPendingOperations.first(where: { $0.id == row.id }) else { return }
        do {
            let updated = try NotebookReconciliation.moveBack([operation], restoredMetadata: metadata, restoredStoreURL: restoredStoreURL)
            appSession.refreshRestoredNotebookMetadata(updated)
            try await services.outboxSync.discard(entryID: row.entryID)
            sendRows.removeAll { $0.id == row.id }
            movedBackCount += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func discard(_ row: SendRow) async {
        guard let services = targetServices else { return }
        try? await services.outboxSync.discard(entryID: row.entryID)
        sendRows.removeAll { $0.id == row.id }
    }

    @ViewBuilder
    private func completedSection(result: NotebookReconciliation.ApplyResult, target: KnownInstance) -> some View {
        Section("Reconciliation Applied") {
            LabeledContent("Target Server", value: target.label)
            LabeledContent("Records Copied", value: "\(result.copiedRecordCount)")
            if result.skippedRecordCount > 0 {
                LabeledContent("Records Left in Restored Copy", value: "\(result.skippedRecordCount)")
            }
            LabeledContent("Attachments Copied", value: "\(result.copiedAttachmentCount)")
            LabeledContent("Operations Queued for Sync", value: "\(result.enqueuedOperationCount)")
            if result.discardedOperationCount > 0 {
                LabeledContent("Operations Discarded", value: "\(result.discardedOperationCount)")
            }
            if result.recreatedSessionCount > 0 {
                LabeledContent("Sessions Recreated from Backup", value: "\(result.recreatedSessionCount)")
            }
            if result.relinkedOperationCount > 0 {
                LabeledContent("Moved to Another Record", value: "\(result.relinkedOperationCount)")
            }
            LabeledContent("Remaining Paused in Restored Copy", value: "\(result.updatedMetadata.pausedPendingOperations.count)")
        }
        if !result.enqueuedOperationIDs.isEmpty {
            sendSection(result: result, target: target)
        }
        Section {
            Button("Switch to \(target.label) & Sync") {
                appSession.switchToInstance(target)
                Task { try? await appSession.syncAll() }
                dismiss()
            }
            .accessibilityIdentifier("switchToReconciledTargetButton")
        }
    }

    private func matchingDefaultInstance() -> KnownInstance? {
        guard let src = metadata.sourceBaseURL else { return nil }
        return appSession.knownInstances.first { instance in
            NotebookReconciliation.classifyServerMatch(
                sourceBaseURL: src,
                sourceUsername: metadata.sourceUsername,
                targetBaseURL: instance.baseURLString,
                targetUsername: instance.lastUsername
            ) == .exactMatch
        }
    }

    private func refreshPlan() {
        errorMessage = nil
        guard let target = selectedInstance else {
            plan = nil
            approvedIDs = []
            discardedIDs = []
            return
        }
        let targetStoreURL = CupcakeApp.applicationSupportDirectory.appendingPathComponent(target.storeFileName)
        do {
            let evaluated = try NotebookReconciliation.evaluate(
                restoredMetadata: metadata,
                restoredStoreURL: restoredStoreURL,
                targetInstance: target,
                targetStoreURL: targetStoreURL,
                accountApprovedOperationIDs: accountApprovedOperationIDs,
                parentBlockReasons: parentBlockReasons,
                relinks: relinks
            )
            plan = evaluated
            discardedIDs = []
            switch evaluated.serverMatch {
            case .exactMatch, .standaloneSource, .sameServerDifferentAccount:
                approvedIDs = Set(evaluated.candidates.filter(\.isEligibleForReplay).map(\.id))
            case .differentServer:
                approvedIDs = []
            }
        } catch {
            errorMessage = error.localizedDescription
            plan = nil
        }
    }

    private func checkParents() async {
        parentBlocks = [:]
        relinkOptions = [:]
        relinks = [:]
        guard let plan, plan.serverMatch.sharesServer, let target = selectedInstance else {
            parentCheck = .idle
            return
        }
        guard let service = appSession.backupReplayService(for: target) else {
            parentCheck = .failed("This server's address is not valid.")
            return
        }
        parentCheck = .checking
        do {
            let parents = try NotebookReconciliation.serverParents(
                of: plan.candidates.map(\.operation),
                restoredStoreURL: restoredStoreURL
            )
            let items = parents.values.flatMap { $0 }.map { (type: $0.type, id: $0.id) }
            let availability = try await service.checkAvailability(items)
            let blocks = NotebookReconciliation.parentBlocks(parents: parents, availability: availability)
            parentBlocks = blocks
            parentCheck = .done
            await loadRelinkOptions(blocks: blocks, plan: plan, target: target, service: service)
        } catch BackupReplayServiceError.noDeviceToken {
            parentCheck = .failed("Sign in to \(target.label) to check that the records these changes belong to still exist. Changes the server refuses will be listed under Changes the Server Rejected.")
        } catch {
            parentCheck = .failed("Could not check that the records these changes belong to still exist. Changes the server refuses will be listed under Changes the Server Rejected.")
        }
        refreshPlan()
    }

    private func loadRelinkOptions(
        blocks: [String: NotebookReconciliation.ParentBlock],
        plan: NotebookReconciliation.Plan,
        target: KnownInstance,
        service: BackupReplayService
    ) async {
        let targetStoreURL = CupcakeApp.applicationSupportDirectory.appendingPathComponent(target.storeFileName)
        var unconfirmed: [String: [NotebookReconciliation.RelinkOption]] = [:]
        for candidate in plan.candidates {
            guard let block = blocks[candidate.id],
                  NotebookReconciliation.relinkableParentType(for: candidate.operation, blockedBy: block.parent) != nil else { continue }
            unconfirmed[candidate.id] = (try? NotebookReconciliation.relinkOptions(
                for: candidate.operation,
                blockedBy: block.parent,
                restoredStoreURL: restoredStoreURL,
                targetStoreURL: targetStoreURL,
                restoredID: metadata.id
            )) ?? []
        }
        let items = unconfirmed.values.flatMap { $0 }.flatMap(\.availabilityItems).map { (type: $0.type, id: $0.id) }
        let availability = (try? await service.checkAvailability(items)) ?? []
        let sameAccount = plan.serverMatch == .exactMatch
        relinkOptions = unconfirmed.mapValues {
            NotebookReconciliation.confirmedRelinkOptions($0, availability: availability, ownerMustBeConfirmed: sameAccount)
        }
    }

    private func loadApprovalState() async {
        guard isDifferentAccount, let target = selectedInstance else { return }
        guard let service = appSession.backupReplayService(for: target) else {
            approval = .unavailable("This server's address is not valid.")
            return
        }
        approval = .checking
        do {
            if let requestID = BackupReplayApprovalStore.requestID(restoredID: metadata.id, instanceID: target.id) {
                approval = .request(try await service.request(id: requestID))
            } else {
                approval = try await service.policy() == .adminApproval ? .notRequested : .blockedByServer
            }
        } catch BackupReplayServiceError.noDeviceToken {
            approval = .unavailable("Sign in to \(target.label) first, then check again.")
        } catch {
            approval = .unavailable("Could not reach \(target.label) to check approval. Try again when you are online.")
        }
        refreshPlan()
    }

    private func requestApproval(for operations: [PortablePendingOperationV1], replacing previous: BackupReplayRequestDTO? = nil) async {
        guard let target = selectedInstance, let service = appSession.backupReplayService(for: target) else { return }
        isWorking = true
        defer { isWorking = false }
        let summary = Dictionary(operations.map { ($0.operation, 1) }, uniquingKeysWith: +)
        do {
            let created = try await service.createRequest(
                sourceUsername: metadata.sourceUsername ?? "",
                backupCreatedAt: nil,
                operationIDs: operations.map(\.id),
                operationSummary: summary,
                reason: [
                    previous.map { "Replaces request #\($0.id), adding changes chosen after it was sent." },
                    approvalReason.trimmingCharacters(in: .whitespacesAndNewlines),
                ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            )
            BackupReplayApprovalStore.save(requestID: created.id, restoredID: metadata.id, instanceID: target.id)
            approval = .request(created)
        } catch APIError.http(let status, _) where status == 403 {
            approval = .blockedByServer
        } catch {
            errorMessage = "Could not send the approval request: \(error.localizedDescription)"
        }
    }

    private func applyReconciliation() {
        guard let target = selectedInstance else { return }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            var accountApproved: Set<String> = []
            if isDifferentAccount, let approved = approvedRequest, !approvedIDs.isDisjoint(with: approved.operationIds) {
                do {
                    guard let service = appSession.backupReplayService(for: target) else { return }
                    _ = try await service.markUsed(id: approved.id)
                    accountApproved = Set(approved.operationIds)
                } catch {
                    errorMessage = error.localizedDescription
                    await loadApprovalState()
                    return
                }
            }
            let targetStoreURL = CupcakeApp.applicationSupportDirectory.appendingPathComponent(target.storeFileName)
            appliedOperations = Dictionary((plan?.candidates ?? []).map { ($0.id, $0.operation) }, uniquingKeysWith: { first, _ in first })
            appliedRelinkIDs = Set(relinks.keys)
            do {
                let applied = try NotebookReconciliation.apply(
                    restoredMetadata: metadata,
                    restoredStoreURL: restoredStoreURL,
                    targetInstance: target,
                    targetStoreURL: targetStoreURL,
                    approvedOperationIDs: approvedIDs,
                    discardedOperationIDs: discardedIDs,
                    accountApprovedOperationIDs: accountApproved,
                    parentBlockReasons: parentBlockReasons,
                    relinks: relinks
                )
                appSession.refreshRestoredNotebookMetadata(applied.updatedMetadata)
                result = applied
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
