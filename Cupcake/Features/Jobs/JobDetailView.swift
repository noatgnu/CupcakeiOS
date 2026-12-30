import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct JobDetailWindowID: Codable, Hashable {
    let namespaceID: UUID
    let jobClientID: UUID
}

struct JobDetailWindowContent: View {
    let windowID: JobDetailWindowID?
    let ontologyStore: ModelContainer

    var body: some View {
        if let windowID {
            NavigationStack {
                JobDetailView(jobClientID: windowID.jobClientID, ontologyStore: ontologyStore)
            }
        } else {
            ContentUnavailableView("Job Not Found", systemImage: "questionmark.square.dashed")
        }
    }
}

struct JobDetailView: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.openWindow) private var openWindow
    @Environment(\.modelContext) private var modelContext
    @Environment(\.namespaceID) private var namespaceID
    let jobClientID: UUID
    let ontologyStore: ModelContainer

    @Query private var jobs: [CachedInstrumentJob]
    @Query private var projects: [CachedProject]
    @Query private var labGroups: [CachedLabGroup]
    @Query private var metadataTables: [CachedMetadataTable]
    @Query private var metadataColumns: [CachedMetadataColumn]
    @Query private var jobAnnotations: [CachedInstrumentJobAnnotation]
    @Query private var instrumentUsages: [CachedInstrumentUsage]
    @Query private var instruments: [CachedInstrument]

    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var isShowingCreateMetadataSheet = false
    @State private var isShowingBookInstrumentSheet = false
    @State private var isShowingStaffAssignmentSheet = false
    @State private var isLoadingBookings = false
    @State private var isShowingFullScreenMetadataEditor = false
    @State private var isShowingPushedMetadataEditor = false
    @State private var isShowingPendingLocalSDRFEditor = false
    @State private var isShowingJobDetailsSheet = false
    @State private var funderText = ""
    @State private var labGroupSearchText = ""
    @State private var isChangingLabGroup = false
    @State private var costCenterText = ""
    @State private var isSavingJobDetails = false
    @State private var isSavingProject = false

    private var job: CachedInstrumentJob? {
        jobs.first(where: { $0.clientID == jobClientID })
    }

    private var jobAssignableLabGroups: [CachedLabGroup] {
        labGroups.filter(\.allowProcessJobs)
    }

    private var filteredAssignableLabGroups: [CachedLabGroup] {
        guard !labGroupSearchText.isEmpty else { return jobAssignableLabGroups }
        return jobAssignableLabGroups.filter { $0.name.localizedCaseInsensitiveContains(labGroupSearchText) }
    }

    private var isProjectMissing: Bool {
        guard let projectClientID = job?.projectClientID else { return false }
        guard let project = projects.first(where: { $0.clientID == projectClientID }) else { return true }
        return project.isMissing
    }

    @ViewBuilder
    private var projectRow: some View {
        if isProjectMissing {
            LabeledContent("Project") {
                MissingResourceBadge(
                    kind: "Project",
                    name: jobProject?.projectName,
                    lookups: jobProject?.serverID.map { [(type: "project", id: $0)] } ?? []
                )
            }
        } else {
            LabeledContent("Project", value: projectName ?? "No Project")
        }
    }

    private var projectName: String? {
        guard let projectClientID = job?.projectClientID else { return nil }
        return projects.first(where: { $0.clientID == projectClientID })?.projectName
    }

    private var jobProject: CachedProject? {
        guard let projectClientID = job?.projectClientID else { return nil }
        return projects.first(where: { $0.clientID == projectClientID })
    }


    private var metadataTable: CachedMetadataTable? {
        guard let metadataTableServerID = job?.metadataTableServerID else { return nil }
        return metadataTables.first(where: { $0.serverID == metadataTableServerID })
    }

    private var pendingLocalSDRFDocument: LocalSDRFDocument? {
        LocalSDRFDocumentStore.shared.pendingDocument(forJobClientID: jobClientID)
    }

    private var sortedColumns: [CachedMetadataColumn] {
        guard let tableServerID = metadataTable?.serverID else { return [] }
        return metadataColumns
            .filter { $0.metadataTableServerID == tableServerID }
            .sorted { $0.columnPosition < $1.columnPosition }
    }

    private var canEditStaffOnlyColumns: Bool {
        job?.canEditStaffOnlyColumns ?? false
    }

    private var isLocked: Bool {
        !appSession.isEditableInContext(serverID: job?.serverID)
    }

    private var canSubmit: Bool {
        job?.status == "draft" && job?.serverID != nil
    }

    private var canCancel: Bool {
        guard let status = job?.status, job?.serverID != nil else { return false }
        return status != "completed" && status != "cancelled"
    }

    private var canCreateMetadataTable: Bool {
        job?.serverID != nil && job?.metadataTableServerID == nil && job?.labGroupServerID != nil
    }

    private var canBookInstrument: Bool {
        guard job?.serverID != nil, job?.metadataTableServerID != nil, let labGroupServerID = job?.labGroupServerID else {
            return false
        }
        return labGroups.contains(where: { $0.serverID == labGroupServerID })
    }

    private var bookingAnnotations: [CachedInstrumentJobAnnotation] {
        jobAnnotations
            .filter { $0.instrumentJobClientID == jobClientID && $0.annotationType == "booking" }
            .sorted { $0.order < $1.order }
    }

    private var jobInstrument: CachedInstrument? {
        guard let instrumentServerID = job?.instrumentServerID else { return nil }
        return instruments.first(where: { $0.serverID == instrumentServerID })
    }

    private func isInstrumentMissing(serverID: Int64) -> Bool {
        instruments.first(where: { $0.serverID == serverID })?.isMissing == true
    }

    private func instrumentUsage(for annotation: CachedInstrumentJobAnnotation) -> CachedInstrumentUsage? {
        guard let usageServerID = annotation.instrumentUsageServerID else { return nil }
        return instrumentUsages.first(where: { $0.serverID == usageServerID })
    }

    var body: some View {
        List {
            if let job {
                if isLocked {
                    RestoredReadOnlyNotice(kind: "job")
                }
                Section("Info") {
                    LabeledContent("Type", value: job.jobType.capitalized)
                    LabeledContent("Status", value: job.status.capitalized)
                    if job.serverID == nil || appSession.isAuthenticated {
                        if isProjectMissing {
                            projectRow
                        }
                        Menu {
                            Button("No Project") {
                                Task { await assignProject(nil, to: job) }
                            }
                            ForEach(projects.filter { !$0.isMissing && (job.serverID == nil || $0.serverID != nil) }) { project in
                                Button(project.projectName) {
                                    Task { await assignProject(project, to: job) }
                                }
                            }
                        } label: {
                            if isProjectMissing {
                                LabeledContent("Relink Project", value: "Choose")
                            } else {
                                projectRow
                            }
                        }
                        .disabled(isSavingProject)
                        .accessibilityIdentifier("jobProjectPicker")
                    } else {
                        projectRow
                    }
                    if let instrument = jobInstrument {
                        if instrument.isMissing {
                            LabeledContent("Instrument") {
                                MissingResourceBadge(
                                    kind: "Instrument",
                                    name: instrument.instrumentName,
                                    lookups: [(type: "instrument", id: instrument.serverID)]
                                )
                            }
                            .accessibilityIdentifier("jobInstrumentMissing")
                        } else {
                            LabeledContent("Instrument", value: instrument.instrumentName)
                                .accessibilityIdentifier("jobInstrumentRow")
                        }
                    }
                    if job.serverID != nil {
                        Button("Edit Job Details…") { isShowingJobDetailsSheet = true }
                            .accessibilityIdentifier("editJobDetailsButton")
                    }
                    if job.serverID == nil {
                        Text("Pending sync")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let serverID = job.serverID {
                    Section("Funding") {
                        TextField("Funder", text: $funderText)
                            .accessibilityIdentifier("jobFunderField")
                        TextField("Cost Center", text: $costCenterText)
                            .accessibilityIdentifier("jobCostCenterField")
                        Button("Save Details") {
                            Task { await saveJobDetails(job: job, jobServerID: serverID) }
                        }
                        .disabled(isSavingJobDetails || (funderText == (job.funder ?? "") && costCenterText == (job.costCenter ?? "")))
                        .accessibilityIdentifier("saveJobDetailsButton")
                    }
                    Section("Lab Group") {
                        if let currentName = jobAssignableLabGroups.first(where: { $0.serverID == job.labGroupServerID })?.name, !isChangingLabGroup {
                            HStack {
                                Text(currentName)
                                Spacer()
                                Button("Change") { isChangingLabGroup = true }
                                    .accessibilityIdentifier("changeLabGroupButton")
                            }
                        } else {
                            TextField("Search lab groups", text: $labGroupSearchText)
                                .accessibilityIdentifier("jobLabGroupSearchField")
                            ForEach(filteredAssignableLabGroups) { group in
                                Button {
                                    Task { await assignLabGroup(jobServerID: serverID, labGroupServerID: group.serverID) }
                                    isChangingLabGroup = false
                                } label: {
                                    HStack {
                                        Text(group.name)
                                        Spacer()
                                        if job.labGroupServerID == group.serverID {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                .accessibilityIdentifier("jobLabGroupRow_\(group.name)")
                            }
                        }
                    }
                    if job.labGroupServerID != nil {
                        Section("Staff") {
                            if job.staffUsernames.isEmpty {
                                Text("No staff assigned")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(job.staffUsernames, id: \.self) { username in
                                    Text(username)
                                }
                            }
                            if !isLocked {
                                Button("Assign Staff") {
                                    isShowingStaffAssignmentSheet = true
                                }
                                .accessibilityIdentifier("assignStaffButton")
                            }
                        }
                    }
                }
                Section {
                    Button("Submit") {
                        Task { await performAction(.submit) }
                    }
                    .disabled(!canSubmit || isSubmitting || isLocked)
                    .accessibilityIdentifier("submitJobButton")

                    Button("Cancel Job", role: .destructive) {
                        Task { await performAction(.cancel) }
                    }
                    .disabled(!canCancel || isSubmitting || isLocked)
                    .accessibilityIdentifier("cancelJobButton")
                }
                Section("Metadata Table") {
                    if let pendingDoc = pendingLocalSDRFDocument {
                        let viewColumns = pendingDoc.columns
                            .sorted { $0.columnPosition < $1.columnPosition }
                            .enumerated()
                            .map { idx, col in col.asViewColumn(syntheticID: Int64(idx + 1)) }
                        let summary = MetadataTableSummary.compute(
                            tableName: pendingDoc.name,
                            sampleCount: pendingDoc.sampleCount,
                            columns: viewColumns
                        )
                        LabeledContent("Name", value: summary.tableName)
                            .accessibilityIdentifier("metadataSummaryTableName")
                        LabeledContent("Status") {
                            Text("Waiting to attach")
                                .foregroundStyle(.orange)
                        }
                        .accessibilityIdentifier("pendingLocalSdrfStatusLabel")
                        LabeledContent("Samples", value: "\(summary.sampleCount)")
                            .accessibilityIdentifier("metadataSummarySamples")
                        LabeledContent("Columns", value: "\(summary.columnCount)")
                            .accessibilityIdentifier("metadataSummaryColumns")
                        LabeledContent("Required Empty Cells") {
                            Text("\(summary.emptyRequiredCells)")
                                .foregroundStyle(summary.emptyRequiredCells > 0 ? .orange : .secondary)
                        }
                        .accessibilityIdentifier("metadataSummaryRequiredEmpty")
                        Button {
                            #if os(macOS)
                            openWindow(id: "local-sdrf-editor", value: pendingDoc.id)
                            #else
                            isShowingPendingLocalSDRFEditor = true
                            #endif
                        } label: {
                            Label("Open Pending SDRF Editor", systemImage: "tablecells")
                        }
                        .accessibilityIdentifier("openPendingLocalSdrfEditorButton")
                    } else if let metadataTable {
                        let summary = MetadataTableSummary.compute(
                            tableName: metadataTable.name,
                            sampleCount: metadataTable.sampleCount,
                            columns: sortedColumns
                        )
                        LabeledContent("Name", value: summary.tableName)
                            .accessibilityIdentifier("metadataSummaryTableName")
                        LabeledContent("Samples", value: "\(summary.sampleCount)")
                            .accessibilityIdentifier("metadataSummarySamples")
                        LabeledContent("Columns", value: "\(summary.columnCount)")
                            .accessibilityIdentifier("metadataSummaryColumns")
                        LabeledContent("Required Empty Cells") {
                            Text("\(summary.emptyRequiredCells)")
                                .foregroundStyle(summary.emptyRequiredCells > 0 ? .orange : .secondary)
                        }
                        .accessibilityIdentifier("metadataSummaryRequiredEmpty")
                        LabeledContent("Staff-Only Columns", value: "\(summary.staffOnlyCount)")
                            .accessibilityIdentifier("metadataSummaryStaffOnly")
                        Button {
                            openMetadataEditor(metadataTable: metadataTable)
                        } label: {
                            Label("Open Editor", systemImage: "tablecells")
                        }
                        .accessibilityIdentifier("openMetadataEditorButton")
                    } else {
                        Button("Create from Template") {
                            isShowingCreateMetadataSheet = true
                        }
                        .disabled(!canCreateMetadataTable)
                        .accessibilityIdentifier("createMetadataFromTemplateButton")
                    }
                }
                Section("Bookings") {
                    ForEach(bookingAnnotations) { annotation in
                        VStack(alignment: .leading, spacing: 2) {
                            if let usage = instrumentUsage(for: annotation) {
                                if isInstrumentMissing(serverID: usage.instrumentServerID) {
                                    MissingResourceBadge(
                                        kind: "Instrument",
                                        name: usage.instrumentName,
                                        lookups: [(type: "instrument", id: usage.instrumentServerID)]
                                    )
                                } else {
                                    Text(usage.instrumentName)
                                }
                                Text(HumanReadableTime.format(usage.timeStarted) ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(annotation.annotationText ?? "Booking")
                            }
                        }
                    }
                    if isLoadingBookings {
                        ProgressView()
                    }
                    Button("Book Instrument") {
                        isShowingBookInstrumentSheet = true
                    }
                    .disabled(!canBookInstrument)
                    .accessibilityIdentifier("bookInstrumentForJobButton")
                }
                JobNotesSection(job: job, project: jobProject, isLocked: isLocked)
            }
        }
        .tutorialScreen("jobDetail:\(jobClientID.uuidString.lowercased())")
        .navigationTitle(job?.jobName ?? "Job")
        .toolbar {
            if PlatformWindowPreference.prefersSeparateWindow {
                ToolbarItem {
                    Button {
                        openWindow(id: "job-detail-window", value: JobDetailWindowID(namespaceID: namespaceID, jobClientID: jobClientID))
                    } label: {
                        Label("Open in New Window", systemImage: "macwindow.badge.plus")
                    }
                    .accessibilityIdentifier("openJobInWindowButton")
                }
            }
        }
        .alert("Couldn't update job", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sheet(isPresented: $isShowingJobDetailsSheet) {
            if let serverID = job?.serverID {
                JobDetailsEditSheet(jobServerID: serverID)
            }
        }
        .sheet(isPresented: $isShowingCreateMetadataSheet) {
            if let job, let serverID = job.serverID {
                CreateMetadataFromTemplateSheet(
                    jobClientID: job.clientID,
                    jobServerID: serverID,
                    jobLabGroupServerID: job.labGroupServerID,
                    defaultSampleCount: nil
                ) { tableServerID in
                    job.metadataTableServerID = tableServerID
                    try? modelContext.save()
                }
            }
        }
        .sheet(isPresented: $isShowingBookInstrumentSheet) {
            if let job, let serverID = job.serverID {
                BookInstrumentForJobSheet(jobClientID: job.clientID, jobServerID: serverID)
            }
        }
        .sheet(isPresented: $isShowingStaffAssignmentSheet) {
            if let job, let serverID = job.serverID, let labGroupServerID = job.labGroupServerID {
                StaffAssignmentSheet(
                    jobClientID: job.clientID,
                    jobServerID: serverID,
                    labGroupServerID: labGroupServerID,
                    initiallySelectedStaffIDs: Set(job.staffServerIDs)
                )
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $isShowingPendingLocalSDRFEditor) {
            if let pendingDoc = pendingLocalSDRFDocument {
                NavigationStack {
                    LocalSDRFEditorView(
                        documentID: pendingDoc.id,
                        ontologyStore: ontologyStore,
                        isPendingJobTable: true,
                        onClose: { isShowingPendingLocalSDRFEditor = false }
                    )
                }
            }
        }
        .fullScreenCover(isPresented: $isShowingFullScreenMetadataEditor) {
            if let metadataTable {
                NavigationStack {
                    MetadataTableDetailView(
                        metadataTableServerID: metadataTable.serverID,
                        sampleCount: metadataTable.sampleCount,
                        canEdit: metadataTable.canEdit,
                        isTableLocked: metadataTable.isLocked,
                        jobServerID: job?.serverID,
                        canEditStaffOnlyColumns: canEditStaffOnlyColumns,
                        ontologyStore: ontologyStore,
                        onOpenInNewWindow: UIDevice.current.userInterfaceIdiom == .pad && UIApplication.shared.supportsMultipleScenes ? {
                            isShowingFullScreenMetadataEditor = false
                            openWindow(
                                id: "metadata-table-detail",
                                value: MetadataTableDetailWindowID(
                                    namespaceID: namespaceID,
                                    metadataTableServerID: metadataTable.serverID,
                                    jobClientID: jobClientID,
                                    jobServerID: job?.serverID
                                )
                            )
                        } : nil
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isShowingFullScreenMetadataEditor = false }
                                .accessibilityIdentifier("doneButton_metadata-table-detail")
                        }
                    }
                }
                .tutorialOverlayHost(showsCompletionDialog: false)
            }
        }
        .navigationDestination(isPresented: $isShowingPushedMetadataEditor) {
            if let metadataTable {
                MetadataTableDetailView(
                    metadataTableServerID: metadataTable.serverID,
                    sampleCount: metadataTable.sampleCount,
                    canEdit: metadataTable.canEdit,
                    isTableLocked: metadataTable.isLocked,
                    jobServerID: job?.serverID,
                    canEditStaffOnlyColumns: canEditStaffOnlyColumns,
                    ontologyStore: ontologyStore
                )
            }
        }
        #endif
        .task(id: job?.serverID) {
            await loadBookings()
            if job?.serverID != nil, metadataTable == nil {
                await refreshMetadataTable()
            }
        }
        .task(id: job?.clientID) {
            funderText = job?.funder ?? ""
            costCenterText = job?.costCenter ?? ""
        }
    }

    private func loadBookings() async {
        guard let serverID = job?.serverID else { return }
        isLoadingBookings = true
        defer { isLoadingBookings = false }
        do {
            let services = appSession.makeSyncServices()
            try await services.instrumentJobAnnotationSync.refetchAnnotations(jobServerID: serverID, jobClientID: jobClientID)
        } catch {
        }
    }

    private func refreshMetadataTable() async {
        guard let serverID = job?.serverID else { return }
        _ = try? await appSession.makeSyncServices().instrumentJobSync.refreshMetadataTable(jobServerID: serverID, jobClientID: jobClientID)
    }

    private func openMetadataEditor(metadataTable: CachedMetadataTable) {
        #if os(macOS)
        openWindow(
            id: "metadata-table-detail",
            value: MetadataTableDetailWindowID(
                namespaceID: namespaceID,
                metadataTableServerID: metadataTable.serverID,
                jobClientID: jobClientID,
                jobServerID: job?.serverID
            )
        )
        #elseif os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            isShowingFullScreenMetadataEditor = true
        } else {
            isShowingPushedMetadataEditor = true
        }
        #endif
    }

    private enum Action {
        case submit
        case cancel
    }

    private func performAction(_ action: Action) async {
        guard let serverID = job?.serverID else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let services = appSession.makeSyncServices()
            switch action {
            case .submit:
                try await services.instrumentJobSync.submit(jobServerID: serverID)
            case .cancel:
                try await services.instrumentJobSync.cancel(jobServerID: serverID)
            }
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func assignProject(_ project: CachedProject?, to job: CachedInstrumentJob) async {
        guard !isSavingProject else { return }
        isSavingProject = true
        defer { isSavingProject = false }
        do {
            if let jobServerID = job.serverID {
                try await appSession.makeSyncServices().instrumentJobSync.updateProject(
                    jobServerID: jobServerID,
                    projectServerID: project?.serverID
                )
                job.projectClientID = project?.clientID
            } else {
                let previousProjectID = job.projectClientID
                job.projectClientID = project?.clientID
                do {
                    try modelContext.save()
                } catch {
                    job.projectClientID = previousProjectID
                    throw error
                }
            }
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func assignLabGroup(jobServerID: Int64, labGroupServerID: Int64) async {
        do {
            let services = appSession.makeSyncServices()
            _ = try await services.instrumentJobSync.updateLabGroup(jobServerID: jobServerID, labGroupServerID: labGroupServerID)
            job?.labGroupServerID = labGroupServerID
            try? modelContext.save()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func saveJobDetails(job: CachedInstrumentJob, jobServerID: Int64) async {
        isSavingJobDetails = true
        defer { isSavingJobDetails = false }
        let funder = funderText.isEmpty ? nil : funderText
        let costCenter = costCenterText.isEmpty ? nil : costCenterText
        do {
            let services = appSession.makeSyncServices()
            try await services.instrumentJobSync.updateFunderCostCenter(jobServerID: jobServerID, funder: funder, costCenter: costCenter)
            job.funder = funder
            job.costCenter = costCenter
            try? modelContext.save()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}

extension CachedMetadataColumn {
    var asDTO: MetadataColumnDTO {
        MetadataColumnDTO(
            id: serverID,
            name: name,
            displayName: displayName,
            type: type,
            columnPosition: columnPosition,
            value: value,
            notApplicable: notApplicable,
            notAvailable: notAvailable,
            mandatory: mandatory,
            hidden: hidden,
            readonly: readonly,
            ontologyType: ontologyType,
            staffOnly: staffOnly,
            modifiers: modifiers.map { MetadataColumnModifierDTO(samples: $0.samples, value: $0.value) },
            updatedAt: updatedAt,
            ontologyOptions: ontologyOptions,
            possibleDefaultValues: possibleDefaultValues,
            validatorsJSON: validatorsJSON,
            inputType: inputType,
            units: units,
            customValidationRulesJSON: customValidationRulesJSON
        )
    }
}
