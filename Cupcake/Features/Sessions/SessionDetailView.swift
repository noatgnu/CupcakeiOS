import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import CupcakeTranscription
import PhotosUI
import SwiftData
import SwiftUI
#if os(iOS)
import UIKit
#endif

private struct PulsingTimerIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        Circle()
            .fill(Color.red)
            .frame(width: 8, height: 8)
            .scaleEffect(!reduceMotion && isPulsing ? 1.4 : 1.0)
            .opacity(!reduceMotion && isPulsing ? 0.4 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: isPulsing)
            .onAppear {
                if !reduceMotion {
                    isPulsing = true
                }
            }
            .onChange(of: reduceMotion) { _, reduced in
                isPulsing = !reduced
            }
            .accessibilityLabel("Timer running")
            .accessibilityIdentifier("pulsingTimerIndicator")
    }
}

struct PhotoAnnotationButton: View {
    let label: String
    let onPick: (Data) -> Void

    @State private var pickerItem: PhotosPickerItem?

    private static var uiTestSamplePhotoData: Data? {
        guard let encoded = ProcessInfo.processInfo.environment["CUPCAKE_UI_TEST_SAMPLE_PHOTO_B64"],
              !encoded.isEmpty else {
            return nil
        }
        return Data(base64Encoded: encoded)
    }

    var body: some View {
        if let testData = Self.uiTestSamplePhotoData {
            Button {
                onPick(testData)
            } label: {
                Label(label, systemImage: "photo")
            }
        } else {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(label, systemImage: "photo")
            }
            .onChange(of: pickerItem) { _, newValue in
                guard let newValue else { return }
                Task {
                    if let data = try? await newValue.loadTransferable(type: Data.self) {
                        onPick(data)
                    }
                    pickerItem = nil
                }
            }
        }
    }
}

struct VideoAnnotationButton: View {
    let label: String
    let onPick: (Data, String) -> Void

    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $pickerItem, matching: .videos) {
            Label(label, systemImage: "video")
        }
        .onChange(of: pickerItem) { _, newValue in
            guard let newValue else { return }
            Task {
                if let data = try? await newValue.loadTransferable(type: Data.self) {
                    let fileExtension = newValue.supportedContentTypes.first?.preferredFilenameExtension ?? "mov"
                    onPick(data, fileExtension)
                }
                pickerItem = nil
            }
        }
    }
}

struct SessionDetailWindowID: Codable, Hashable {
    let namespaceID: UUID
    let sessionClientID: UUID
}

struct SessionDetailWindowContent: View {
    let windowID: SessionDetailWindowID?

    @Query private var sessions: [CachedSession]
    @Query private var protocols: [CachedProtocol]

    private var session: CachedSession? {
        guard let windowID else { return nil }
        return sessions.first { $0.clientID == windowID.sessionClientID }
    }

    private var attachedProtocols: [CachedProtocol] {
        guard let session else { return [] }
        return session.protocolClientIDs.compactMap { clientID in
            protocols.first { $0.clientID == clientID }
        }
    }

    var body: some View {
        if let windowID {
            NavigationStack {
                SessionDetailView(sessionClientID: windowID.sessionClientID, protocols: attachedProtocols)
            }
        } else {
            ContentUnavailableView("Session Not Found", systemImage: "questionmark.square.dashed")
        }
    }
}

struct StepSessionWindowID: Codable, Hashable {
    let namespaceID: UUID
    let sessionClientID: UUID
    let stepClientID: UUID
}

struct StepSessionWindowContent: View {
    let windowID: StepSessionWindowID?

    @Query private var sessions: [CachedSession]
    @Query private var protocols: [CachedProtocol]

    private var session: CachedSession? {
        guard let windowID else { return nil }
        return sessions.first { $0.clientID == windowID.sessionClientID }
    }

    private var attachedProtocols: [CachedProtocol] {
        guard let session else { return [] }
        return session.protocolClientIDs.compactMap { clientID in
            protocols.first { $0.clientID == clientID }
        }
    }

    var body: some View {
        if let windowID {
            NavigationStack {
                SessionDetailView(
                    sessionClientID: windowID.sessionClientID,
                    protocols: attachedProtocols,
                    focusedStepClientID: windowID.stepClientID
                )
            }
        } else {
            ContentUnavailableView("Step Not Found", systemImage: "questionmark.square.dashed")
        }
    }
}

struct SessionDetailView: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.openWindow) private var openWindow
    @Environment(\.namespaceID) private var namespaceID
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @AppStorage("keepScreenOnDuringSession") private var keepScreenOnDuringSession = false
    @AppStorage("prefersSessionNotebook") private var prefersSessionNotebook = false
    @AppStorage(BenchInputKeys.configData) private var benchInputConfigData = Data()
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false
    let sessionClientID: UUID
    let protocols: [CachedProtocol]
    var highlightAnnotationServerID: Int64? = nil

    @State private var highlightedAnnotationServerID: Int64?
    @State private var isProtocolMode: Bool
    @State private var selectedProtocolIndex = 0
    @State private var expandedNotebookTimers: Set<UUID> = []

    @Query private var allStepAnnotations: [CachedStepAnnotation]
    @Query private var allSessionAnnotations: [CachedSessionAnnotation]
    @Query private var sessions: [CachedSession]
    @Query private var instrumentUsages: [CachedInstrumentUsage]
    @Query private var allStepReagents: [CachedStepReagent]
    @Query private var allReagents: [CachedReagent]
    @Query private var allStepVariations: [CachedStepVariation]
    @Query private var allTimeKeepers: [CachedTimeKeeper]
    @Query private var allSteps: [CachedProtocolStep]
    @Query private var allProtocols: [CachedProtocol]
    @Query private var allInstruments: [CachedInstrument]

    @State private var annotationTargetStep: CachedProtocolStep?
    @State private var isShowingSessionAnnotationSheet = false
    @State private var variationTargetStep: CachedProtocolStep?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var hideScratched = false
    @State private var isShowingEditSheet = false
    @State private var isDeleting = false
    @State private var isRefreshing = false
    @State private var isShowingAccessSheet = false
    @State private var isShowingProtocolsIOExportSheet = false
    @State private var isShowingBenchMode = false
    @State private var isShowingViewOptions = false
    @State private var checklistStore = BenchChecklistStore.shared
    @State private var annotationPendingDelete: PendingDeleteAnnotation?
    @State private var stepTimerPendingReset: (timeKeeper: CachedTimeKeeper, step: CachedProtocolStep)?
    @State private var gameControllerTrigger = BenchGameControllerTrigger()

    private var checklistContextKey: String {
        appSession.activeAttachmentContextKey
    }

    private var benchInputConfig: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: benchInputConfigData)
    }

    private var hasPendingConfirmation: Bool {
        annotationPendingDelete != nil || stepTimerPendingReset != nil
    }

    private var confirmationButtonMinHeight: CGFloat {
        AccessibleTapTargetMetrics.minimumDimension(largerTargets: largerTapTargets)
    }

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private enum PendingDeleteAnnotation {
        case step(CachedStepAnnotation)
        case session(CachedSessionAnnotation)
    }

    var focusedStepClientID: UUID? = nil

    init(sessionClientID: UUID, protocols: [CachedProtocol], highlightAnnotationServerID: Int64? = nil, focusedStepClientID: UUID? = nil) {
        self.sessionClientID = sessionClientID
        self.protocols = protocols
        self.highlightAnnotationServerID = highlightAnnotationServerID
        self.focusedStepClientID = focusedStepClientID
        self._isProtocolMode = State(initialValue: focusedStepClientID != nil || !protocols.isEmpty)
    }

    private var currentSession: CachedSession? {
        sessions.first { $0.clientID == sessionClientID }
    }

    private var currentProtocol: CachedProtocol? {
        guard protocols.indices.contains(selectedProtocolIndex) else { return protocols.first }
        return protocols[selectedProtocolIndex]
    }

    private var sessionAnnotations: [CachedSessionAnnotation] {
        allSessionAnnotations
            .filter { $0.sessionClientID == sessionClientID }
            .filter { !hideScratched || !$0.scratched }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var flaggedSessionProtocols: [CachedProtocol] {
        guard let currentSession else { return [] }
        let clientIDs = Set(currentSession.protocolClientIDs)
        let serverIDs = Set(currentSession.protocolServerIDs)
        return allProtocols.filter { cachedProtocol in
            cachedProtocol.isMissing
                && (clientIDs.contains(cachedProtocol.clientID) || cachedProtocol.serverID.map(serverIDs.contains) == true)
        }
    }

    private var missingProtocolServerIDs: [Int64] {
        guard let currentSession else { return [] }
        let knownServerIDs = Set(allProtocols.compactMap(\.serverID))
        let uncached = currentSession.protocolServerIDs.filter { !knownServerIDs.contains($0) }
        return uncached + flaggedSessionProtocols.compactMap(\.serverID)
    }

    private var missingProtocolCount: Int {
        guard let currentSession else { return 0 }
        let knownClientIDs = Set(allProtocols.map(\.clientID))
        let knownServerIDs = Set(allProtocols.compactMap(\.serverID))
        let missingByClientID = currentSession.protocolClientIDs.filter { !knownClientIDs.contains($0) }.count
        let missingByServerID = currentSession.protocolServerIDs.filter { !knownServerIDs.contains($0) }.count
        return max(missingByClientID, missingByServerID) + flaggedSessionProtocols.count
    }

    private var missingProtocolBadgeName: String {
        if missingProtocolCount == 1, let flagged = flaggedSessionProtocols.first {
            return flagged.protocolTitle
        }
        return missingProtocolCount == 1 ? "1 protocol" : "\(missingProtocolCount) protocols"
    }

    private var sessionServerID: Int64? {
        sessions.first(where: { $0.clientID == sessionClientID })?.serverID
    }

    private var isOwner: Bool {
        guard let currentSession, currentSession.serverID != nil, let ownerServerID = currentSession.ownerServerID else { return false }
        return ownerServerID == appSession.currentUserID
    }

    private func rowHighlightColor(for annotationServerID: Int64?) -> Color? {
        guard let highlightedAnnotationServerID, annotationServerID == highlightedAnnotationServerID else { return nil }
        return Color.accentColor.opacity(0.25)
    }

    private func scratchActionTitle(scratched: Bool) -> String { scratched ? "Unscratch" : "Scratch" }
    private func scratchActionIcon(scratched: Bool) -> String { scratched ? "arrow.uturn.backward" : "eraser" }

    private func deepLinkURL(annotationServerID: Int64?) -> URL? {
        guard let sessionServerID, let annotationServerID else { return nil }
        var components = URLComponents()
        components.scheme = "cupcake"
        components.host = "annotation"
        components.queryItems = [
            URLQueryItem(name: "session", value: String(sessionServerID)),
            URLQueryItem(name: "id", value: String(annotationServerID)),
        ]
        return components.url
    }

    private var steps: [CachedProtocolStep] {
        if let focusedStepClientID {
            return allSteps.filter { $0.clientID == focusedStepClientID }
        }
        guard let currentProtocol else { return [] }
        return currentProtocol.sections
            .sorted { $0.order < $1.order }
            .flatMap { $0.steps.sorted { $0.order < $1.order } }
    }

    private func hasRunningTimer(for step: CachedProtocolStep) -> Bool {
        allTimeKeepers.contains { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID && $0.started }
    }

    private func markStepViewed(_ step: CachedProtocolStep) {
        guard let currentSession, currentSession.lastViewedStepClientID != step.clientID else { return }
        currentSession.lastViewedStepClientID = step.clientID
        try? modelContext.save()
    }

    private func stepVariations(for step: CachedProtocolStep) -> [CachedStepVariation] {
        guard let stepServerID = step.serverID, let sessionServerID else { return [] }
        return allStepVariations.filter { $0.stepServerID == stepServerID && $0.sessionServerID == sessionServerID }
    }

    private func annotations(for step: CachedProtocolStep) -> [CachedStepAnnotation] {
        allStepAnnotations
            .filter { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID }
            .filter { !hideScratched || !$0.scratched }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func instrumentUsage(for annotation: CachedStepAnnotation) -> CachedInstrumentUsage? {
        guard let usageServerID = annotation.instrumentUsageServerID else { return nil }
        return instrumentUsages.first(where: { $0.serverID == usageServerID })
    }

    private func transcriptionVocabulary(for step: CachedProtocolStep?) -> [String] {
        let currentStepText = step.map {
            StepTemplateRenderer.renderPlainText(stepDescription: $0.stepDescription, reagents: stepReagents(for: $0))
        }
        let automatic = ProtocolTranscriptionContext.vocabulary(
            protocols: protocols,
            stepReagents: allStepReagents,
            reagents: allReagents,
            currentStep: step,
            currentStepText: currentStepText
        )
        return DictationTerms.vocabulary(in: modelContext, protocols: protocols, session: currentSession, automatic: automatic)
    }

    private func stepReagents(for step: CachedProtocolStep) -> [(stepReagent: CachedStepReagent, reagent: CachedReagent)] {
        allStepReagents
            .filter { $0.stepClientID == step.clientID }
            .compactMap { stepReagent in
                guard let reagent = allReagents.first(where: { $0.clientID == stepReagent.reagentClientID }), !reagent.isMissing else { return nil }
                return (stepReagent, reagent)
            }
    }

    @ViewBuilder
    private func bookingAnnotationRow(_ annotation: CachedStepAnnotation) -> some View {
        if let usage = instrumentUsage(for: annotation) {
            VStack(alignment: .leading, spacing: 2) {
                if allInstruments.first(where: { $0.serverID == usage.instrumentServerID })?.isMissing == true {
                    MissingResourceBadge(
                        kind: "Instrument",
                        name: usage.instrumentName,
                        lookups: [(type: "instrument", id: usage.instrumentServerID)]
                    )
                } else {
                    Label(usage.instrumentName, systemImage: "wrench.and.screwdriver")
                }
                Text(HumanReadableTime.formatAbsolute(usage.timeStarted) ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            Label(annotation.annotationText, systemImage: "wrench.and.screwdriver")
        }
    }

    private var showsNotebook: Bool {
        prefersSessionNotebook && focusedStepClientID == nil
    }

    private var sessionNotes: some View {
        Section("Session Notes") {
            ForEach(sessionAnnotations) { annotation in
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        if showsNotebook, annotation.annotationType == "text" {
                            HTMLText(html: annotation.annotationText)
                        } else if annotation.annotationType == "image" {
                            PhotoAnnotationPreview(annotationClientID: annotation.clientID.uuidString, loadData: { try await sessionAnnotationFile(clientID: annotation.clientID) })
                        } else if annotation.annotationType == "video" {
                            VideoAnnotationPreview(
                                annotationClientID: annotation.clientID.uuidString,
                                annotationServerID: annotation.serverID,
                                transcription: annotation.transcription,
                                translation: annotation.translation,
                                language: annotation.language,
                                refreshTranscription: annotation.serverID.map { id in { await refreshSessionTranscription(serverID: id) } },
                                resolveEventAnnotationID: annotation.serverID.map { id in { await sessionEventAnnotationID(serverID: id) } },
                                onUpdateTranscription: annotation.serverID.map { id in
                                    { transcription, language, translation in
                                        try await appSession.makeSyncServices().sessionAnnotationSync.updateTranscription(serverID: id, transcription: transcription, language: language, translation: translation)
                                    }
                                },
                                contextualVocabulary: transcriptionVocabulary(for: nil),
                                loadData: { try await sessionAnnotationFile(clientID: annotation.clientID) }
                            )
                        } else if annotation.annotationType == "sketch" {
                            SketchAnnotationPreview(annotationClientID: annotation.clientID.uuidString, loadData: { try await sessionAnnotationFile(clientID: annotation.clientID) })
                        } else {
                            AudioAnnotationPreview(
                                annotationClientID: annotation.clientID.uuidString,
                                annotationServerID: annotation.serverID,
                                transcription: annotation.transcription,
                                translation: annotation.translation,
                                language: annotation.language,
                                refreshTranscription: annotation.serverID.map { id in { await refreshSessionTranscription(serverID: id) } },
                                resolveEventAnnotationID: annotation.serverID.map { id in { await sessionEventAnnotationID(serverID: id) } },
                                onUpdateTranscription: annotation.serverID.map { id in
                                    { transcription, language, translation in
                                        try await appSession.makeSyncServices().sessionAnnotationSync.updateTranscription(serverID: id, transcription: transcription, language: language, translation: translation)
                                    }
                                },
                                contextualVocabulary: transcriptionVocabulary(for: nil),
                                loadData: { try await sessionAnnotationFile(clientID: annotation.clientID) }
                            )
                        }
                    }
                    RecordAuthorLine(kind: .sessionAnnotation, serverID: annotation.serverID)
                }
                .opacity(annotation.scratched ? 0.5 : 1)
                .listRowBackground(rowHighlightColor(for: annotation.serverID))
                .id(annotation.serverID.map(AnyHashable.init) ?? AnyHashable(annotation.clientID))
                .swipeActions(edge: .leading) {
                    if let shareURL = deepLinkURL(annotationServerID: annotation.serverID) {
                        ShareLink(item: shareURL) {
                            Label("Share Link", systemImage: "link")
                        }
                        .tint(.blue)
                        .accessibilityIdentifier("shareSessionAnnotationLinkButton")
                    }
                }
                .swipeActions(edge: .trailing) {
                    if appSession.isEditableInContext(serverID: annotation.serverID) {
                        Button(role: .destructive) {
                            annotationPendingDelete = .session(annotation)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .accessibilityIdentifier("deleteSessionAnnotationButton")
                        Button {
                            Task { await toggleSessionAnnotationScratched(annotation) }
                        } label: {
                            Label(scratchActionTitle(scratched: annotation.scratched), systemImage: scratchActionIcon(scratched: annotation.scratched))
                        }
                        .tint(.orange)
                        .accessibilityIdentifier("scratchSessionAnnotationButton")
                    }
                }
                .contextMenu {
                    if let shareURL = deepLinkURL(annotationServerID: annotation.serverID) {
                        ShareLink(item: shareURL) {
                            Label("Share Link", systemImage: "link")
                        }
                    }
                    if appSession.isEditableInContext(serverID: annotation.serverID) {
                        Button {
                            Task { await toggleSessionAnnotationScratched(annotation) }
                        } label: {
                            Label(scratchActionTitle(scratched: annotation.scratched), systemImage: scratchActionIcon(scratched: annotation.scratched))
                        }
                        .accessibilityIdentifier("scratchSessionAnnotationMenuButton")
                        Button(role: .destructive) {
                            annotationPendingDelete = .session(annotation)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .accessibilityIdentifier("deleteSessionAnnotationMenuButton")
                    }
                }
                .accessibilityActions {
                    if appSession.isEditableInContext(serverID: annotation.serverID) {
                        Button(scratchActionTitle(scratched: annotation.scratched)) {
                            Task { await toggleSessionAnnotationScratched(annotation) }
                        }
                        Button("Delete", role: .destructive) {
                            annotationPendingDelete = .session(annotation)
                        }
                    }
                }
            }
            Button("Add Annotation…") {
                isShowingSessionAnnotationSheet = true
            }
            .accessibilityIdentifier("addSessionAnnotationButton")
            if let sessionServerID {
                NavigationLink {
                    SessionAnnotationFoldersView(sessionServerID: sessionServerID)
                } label: {
                    Label("Browse Folders", systemImage: "folder")
                }
                .accessibilityIdentifier("browseSessionAnnotationFoldersLink")
            }
        }
    }

    private var sessionPage: some View {
        List {
            if focusedStepClientID == nil, currentSession?.serverID != nil, appSession.locksServerRecords {
                RestoredReadOnlyNotice(kind: "session")
            }
            if focusedStepClientID == nil, missingProtocolCount > 0 {
                MissingResourceBadge(
                    kind: "Protocol",
                    name: missingProtocolBadgeName,
                    detail: "This session used \(missingProtocolCount == 1 ? "a protocol that is" : "protocols that are") no longer available to you. They may have been deleted, or you may no longer have access to them. Notes already in this session are kept.",
                    lookups: missingProtocolServerIDs.map { (type: "protocol", id: $0) }
                )
                .accessibilityIdentifier("sessionMissingProtocols")
            }
            if !showsNotebook, !isProtocolMode, focusedStepClientID == nil {
                sessionNotes
            }
            if showsNotebook || isProtocolMode {
            let visibleSteps = steps
            ForEach(Array(visibleSteps.enumerated()), id: \.element.clientID) { index, step in
                let stepAnnotations = annotations(for: step)
                let variations = stepVariations(for: step)
                Section {
                    if showsNotebook, index == 0 || visibleSteps[index - 1].section?.clientID != step.section?.clientID {
                        Text(step.section?.sectionDescription ?? "Untitled Section")
                            .font(.title2.weight(.semibold))
                            .padding(.top, 12)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("notebookSectionHeading")
                            .listRowSeparator(.hidden)
                    }
                    let stepIsDone = checklistStore.isStepCompleted(sessionClientID: sessionClientID, stepClientID: step.clientID, contextKey: checklistContextKey)
                    let resolvedReagents = stepReagents(for: step)
                    VStack(alignment: .leading, spacing: showsNotebook ? 10 : 4) {
                        if showsNotebook {
                            Text("Step \(index + 1)")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("notebookStepHeading")
                        }
                        HStack(alignment: .top, spacing: 8) {
                            Button {
                                checklistStore.toggleStep(sessionClientID: sessionClientID, stepClientID: step.clientID, contextKey: checklistContextKey)
                            } label: {
                                Image(systemName: stepIsDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(stepIsDone ? Color.accentColor : Color.secondary)
                                    .accessibleTapTarget()
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Step \(index + 1) checklist")
                            .accessibilityValue(stepIsDone ? "Done" : "Not done")
                            .accessibilityIdentifier("sessionStepCheck_\(step.clientID.uuidString.lowercased())")
                            VStack(alignment: .leading, spacing: 2) {
                                HTMLText(html: StepTemplateRenderer.render(stepDescription: step.stepDescription, reagents: resolvedReagents))
                                    .opacity(stepIsDone ? 0.65 : 1)
                                if stepIsDone {
                                    Text("Done")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if hasRunningTimer(for: step) {
                                PulsingTimerIndicator()
                            }
                            if !showsNotebook, focusedStepClientID == nil, PlatformWindowPreference.prefersSeparateWindow {
                                Spacer()
                                Button {
                                    openWindow(id: "step-session-window", value: StepSessionWindowID(namespaceID: namespaceID, sessionClientID: sessionClientID, stepClientID: step.clientID))
                                } label: {
                                    Image(systemName: "macwindow.badge.plus")
                                        .accessibleTapTarget()
                                }
                                .buttonStyle(.borderless)
                                .labelStyle(.iconOnly)
                                .accessibilityLabel("Open Step in New Window")
                                .accessibilityIdentifier("openStepSessionInWindowButton_\(step.clientID)")
                                .help("Open Step in New Window")
                            }
                        }
                        if !resolvedReagents.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(resolvedReagents, id: \.stepReagent.clientID) { item in
                                    let reagentDone = checklistStore.isReagentCompleted(
                                        sessionClientID: sessionClientID,
                                        stepReagentClientID: item.stepReagent.clientID,
                                        contextKey: checklistContextKey
                                    )
                                    let qtyText = "\(StepTemplateRenderer.formatQuantity(item.stepReagent.quantity)) \(item.reagent.unit)"
                                    Button {
                                        checklistStore.toggleReagent(
                                            sessionClientID: sessionClientID,
                                            stepReagentClientID: item.stepReagent.clientID,
                                            contextKey: checklistContextKey
                                        )
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: reagentDone ? "checkmark.square.fill" : "square")
                                                .foregroundStyle(reagentDone ? Color.accentColor : Color.secondary)
                                                .accessibilityHidden(true)
                                            Text("\(item.reagent.name) (\(qtyText))")
                                                .font(.callout)
                                                .strikethrough(reagentDone)
                                                .foregroundStyle(reagentDone ? .secondary : .primary)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 4)
                                            if reagentDone {
                                                Text("Done")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("\(item.reagent.name), \(qtyText)")
                                    .accessibilityValue(reagentDone ? "Done" : "Not done")
                                    .accessibilityIdentifier("sessionReagentCheck_\(item.stepReagent.clientID.uuidString.lowercased())")
                                    .accessibilityActions {
                                        Button(reagentDone ? "Mark not done" : "Mark done") {
                                            checklistStore.setReagentCompleted(
                                                !reagentDone,
                                                sessionClientID: sessionClientID,
                                                stepReagentClientID: item.stepReagent.clientID,
                                                contextKey: checklistContextKey
                                            )
                                        }
                                    }
                                }
                            }
                            .padding(.leading, 8)
                        }
                        if showsNotebook, step.stepDuration != nil {
                            DisclosureGroup("Timer", isExpanded: Binding(
                                get: { expandedNotebookTimers.contains(step.clientID) || hasRunningTimer(for: step) },
                                set: { expanded in
                                    if expanded {
                                        expandedNotebookTimers.insert(step.clientID)
                                    } else {
                                        expandedNotebookTimers.remove(step.clientID)
                                    }
                                }
                            )) {
                                stepTimer(for: step)
                            }
                        } else {
                            stepTimer(for: step)
                        }
                        if showsNotebook {
                            Button {
                                annotationTargetStep = step
                            } label: {
                                Label("Add to Step…", systemImage: "plus")
                                    .accessibleTapTarget()
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("addStepAnnotationButton")
                            .tutorialAnchor(index == 0 ? "session.addTextNote" : "", setAccessibilityIdentifier: false)
                            .tutorialAnchor(index == 0 ? "session.attachPhoto" : "", setAccessibilityIdentifier: false)
                        }
                    }
                    .accessibilityActions {
                        stepRowAccessibilityActions(for: step)
                    }
                    .padding(showsNotebook ? 14 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        if showsNotebook {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.accentColor.opacity(0.08))
                        }
                    }
                    .listRowSeparator(showsNotebook ? .hidden : .automatic)

                    if showsNotebook, !stepAnnotations.isEmpty {
                        notebookEntryHeading("Annotations", identifier: "notebookAnnotationsHeading")
                    }
                    ForEach(stepAnnotations) { annotation in
                        VStack(alignment: .leading, spacing: 4) {
                            Group {
                                if annotation.annotationType == "audio" {
                                    AudioAnnotationPreview(
                                        annotationClientID: annotation.clientID.uuidString,
                                        annotationServerID: annotation.serverID,
                                        transcription: annotation.transcription,
                                        translation: annotation.translation,
                                        language: annotation.language,
                                        refreshTranscription: annotation.serverID.map { id in { await refreshStepTranscription(serverID: id) } },
                                        resolveEventAnnotationID: annotation.serverID.map { id in { await stepEventAnnotationID(serverID: id) } },
                                        onUpdateTranscription: annotation.serverID.map { id in
                                            { transcription, language, translation in
                                                try await appSession.makeSyncServices().stepAnnotationSync.updateTranscription(serverID: id, transcription: transcription, language: language, translation: translation)
                                            }
                                        },
                                        contextualVocabulary: transcriptionVocabulary(for: step),
                                        loadData: { try await stepAnnotationFile(clientID: annotation.clientID) }
                                    )
                                } else if annotation.annotationType == "image" {
                                    PhotoAnnotationPreview(annotationClientID: annotation.clientID.uuidString, loadData: { try await stepAnnotationFile(clientID: annotation.clientID) })
                                } else if annotation.annotationType == "video" {
                                    VideoAnnotationPreview(
                                        annotationClientID: annotation.clientID.uuidString,
                                        annotationServerID: annotation.serverID,
                                        transcription: annotation.transcription,
                                        translation: annotation.translation,
                                        language: annotation.language,
                                        refreshTranscription: annotation.serverID.map { id in { await refreshStepTranscription(serverID: id) } },
                                        resolveEventAnnotationID: annotation.serverID.map { id in { await stepEventAnnotationID(serverID: id) } },
                                        onUpdateTranscription: annotation.serverID.map { id in
                                            { transcription, language, translation in
                                                try await appSession.makeSyncServices().stepAnnotationSync.updateTranscription(serverID: id, transcription: transcription, language: language, translation: translation)
                                            }
                                        },
                                        contextualVocabulary: transcriptionVocabulary(for: step),
                                        loadData: { try await stepAnnotationFile(clientID: annotation.clientID) }
                                    )
                                } else if annotation.annotationType == "sketch" {
                                    SketchAnnotationPreview(annotationClientID: annotation.clientID.uuidString, loadData: { try await stepAnnotationFile(clientID: annotation.clientID) })
                                } else if annotation.annotationType == "calculator" {
                                    CalculatorAnnotationPreview(annotationText: annotation.annotationText)
                                } else if annotation.annotationType == "mcalculator" {
                                    MolarityCalculatorAnnotationPreview(annotationText: annotation.annotationText)
                                } else if annotation.annotationType == "booking" {
                                    bookingAnnotationRow(annotation)
                                } else {
                                    HTMLText(html: annotation.annotationText)
                                }
                            }
                            RecordAuthorLine(kind: .stepAnnotation, serverID: annotation.serverID)
                        }
                        .opacity(annotation.scratched ? 0.5 : 1)
                        .padding(.leading, showsNotebook ? 14 : 0)
                        .listRowSeparator(showsNotebook ? .hidden : .automatic)
                        .listRowBackground(rowHighlightColor(for: annotation.serverID))
                        .id(annotation.serverID.map(AnyHashable.init) ?? AnyHashable(annotation.clientID))
                        .swipeActions(edge: .leading) {
                            if let shareURL = deepLinkURL(annotationServerID: annotation.serverID) {
                                ShareLink(item: shareURL) {
                                    Label("Share Link", systemImage: "link")
                                }
                                .tint(.blue)
                                .accessibilityIdentifier("shareStepAnnotationLinkButton")
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if appSession.isEditableInContext(serverID: annotation.serverID) {
                                Button(role: .destructive) {
                                    annotationPendingDelete = .step(annotation)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .accessibilityIdentifier("deleteStepAnnotationButton")
                                Button {
                                    Task { await toggleStepAnnotationScratched(annotation) }
                                } label: {
                                    Label(scratchActionTitle(scratched: annotation.scratched), systemImage: scratchActionIcon(scratched: annotation.scratched))
                                }
                                .tint(.orange)
                                .accessibilityIdentifier("scratchStepAnnotationButton")
                            }
                        }
                        .contextMenu {
                            if let shareURL = deepLinkURL(annotationServerID: annotation.serverID) {
                                ShareLink(item: shareURL) {
                                    Label("Share Link", systemImage: "link")
                                }
                            }
                            if appSession.isEditableInContext(serverID: annotation.serverID) {
                                Button {
                                    Task { await toggleStepAnnotationScratched(annotation) }
                                } label: {
                                    Label(scratchActionTitle(scratched: annotation.scratched), systemImage: scratchActionIcon(scratched: annotation.scratched))
                                }
                                .accessibilityIdentifier("scratchStepAnnotationMenuButton")
                                Button(role: .destructive) {
                                    annotationPendingDelete = .step(annotation)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .accessibilityIdentifier("deleteStepAnnotationMenuButton")
                            }
                        }
                        .accessibilityActions {
                            if appSession.isEditableInContext(serverID: annotation.serverID) {
                                Button(scratchActionTitle(scratched: annotation.scratched)) {
                                    Task { await toggleStepAnnotationScratched(annotation) }
                                }
                                Button("Delete", role: .destructive) {
                                    annotationPendingDelete = .step(annotation)
                                }
                            }
                        }
                    }
                    if showsNotebook, !variations.isEmpty {
                        notebookEntryHeading("Variations", identifier: "notebookVariationsHeading")
                    }
                    ForEach(variations) { variation in
                        let value = "\(variation.variationDescription) (\(HumanReadableDuration.format(seconds: variation.variationDuration)))"
                        Text(showsNotebook ? value : "Variation: \(value)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, showsNotebook ? 14 : 0)
                            .listRowSeparator(showsNotebook ? .hidden : .automatic)
                    }
                    if !showsNotebook {
                        Button("Add Annotation…") {
                            annotationTargetStep = step
                        }
                        .accessibilityIdentifier("addStepAnnotationButton")
                        .tutorialAnchor(index == 0 ? "session.addTextNote" : "", setAccessibilityIdentifier: false)
                        .tutorialAnchor(index == 0 ? "session.attachPhoto" : "", setAccessibilityIdentifier: false)
                    }
                    if !showsNotebook, sessionServerID != nil, step.serverID != nil {
                        Button {
                            variationTargetStep = step
                        } label: {
                            Label("Add Variation", systemImage: "arrow.triangle.branch")
                        }
                        .accessibilityIdentifier("addVariationButton")
                    }
                } header: {
                    if !showsNotebook {
                        HStack(spacing: 6) {
                            Text(step.section?.sectionDescription ?? "Untitled Section")
                                #if os(iOS)
                                .foregroundStyle(Color(uiColor: .label))
                                #endif
                            if hasRunningTimer(for: step) {
                                PulsingTimerIndicator()
                            }
                            if currentSession?.lastViewedStepClientID == step.clientID {
                                Image(systemName: "bookmark.fill")
                                    .font(.caption)
                                    #if os(iOS)
                                    .foregroundStyle(Color(uiColor: .label))
                                    #else
                                    .foregroundStyle(Color.accentColor)
                                    #endif
                                    .accessibilityLabel("Last viewed step")
                                    .accessibilityIdentifier("lastViewedStepBookmark")
                            }
                        }
                    }
                }
                .id(step.clientID)
                .onAppear { markStepViewed(step) }
            }
            }
            if showsNotebook {
                sessionNotes
            }
        }
        .modifier(ListContainerAccessibilityLabel(label: showsNotebook ? "Session notebook" : "Session steps"))
    }

    private func notebookEntryHeading(_ title: String, identifier: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 14)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(identifier)
            .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func stepRowAccessibilityActions(for step: CachedProtocolStep) -> some View {
        let stepIsDone = checklistStore.isStepCompleted(sessionClientID: sessionClientID, stepClientID: step.clientID, contextKey: checklistContextKey)
        Button(stepIsDone ? "Mark Step Not Done" : "Mark Step Done") {
            checklistStore.setStepCompleted(!stepIsDone, sessionClientID: sessionClientID, stepClientID: step.clientID, contextKey: checklistContextKey)
        }
        Button("Add Annotation") {
            annotationTargetStep = step
        }
        if let stepDuration = step.stepDuration {
            let existingTimer = allTimeKeepers.first(where: { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID })
            if appSession.isEditableInContext(serverID: existingTimer?.serverID) {
                if let existingTimer, existingTimer.started {
                    Button("Stop Timer") {
                        Task {
                            await StepTimerActions.stop(
                                timeKeeper: existingTimer,
                                step: step,
                                sessionServerID: sessionServerID,
                                modelContext: modelContext,
                                appSession: appSession
                            )
                            if let sessionServerID {
                                await refreshTimeKeepers(sessionServerID: sessionServerID)
                            }
                        }
                    }
                } else {
                    Button("Start Timer") {
                        Task {
                            await StepTimerActions.start(
                                existing: existingTimer,
                                step: step,
                                stepDuration: stepDuration,
                                sessionClientID: sessionClientID,
                                sessionServerID: sessionServerID,
                                modelContext: modelContext,
                                appSession: appSession
                            )
                            if let sessionServerID {
                                await refreshTimeKeepers(sessionServerID: sessionServerID)
                            }
                        }
                    }
                }
                if let existingTimer {
                    Button("Reset Timer") {
                        stepTimerPendingReset = (existingTimer, step)
                    }
                }
            }
        }
        if !showsNotebook, focusedStepClientID == nil, PlatformWindowPreference.prefersSeparateWindow {
            Button("Open Step in New Window") {
                openWindow(id: "step-session-window", value: StepSessionWindowID(namespaceID: namespaceID, sessionClientID: sessionClientID, stepClientID: step.clientID))
            }
        }
    }

    private func stepTimer(for step: CachedProtocolStep) -> some View {
        StepTimerView(
            sessionServerID: sessionServerID,
            sessionClientID: sessionClientID,
            step: step,
            onTimeKeeperChanged: {
                if let sessionServerID {
                    await refreshTimeKeepers(sessionServerID: sessionServerID)
                }
            },
            onRequestReset: {
                if let tk = allTimeKeepers.first(where: { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID }) {
                    stepTimerPendingReset = (tk, step)
                }
            }
        )
    }

    private func timerIdentifierSuffix(for step: CachedProtocolStep) -> String {
        if let serverID = step.serverID { return "\(serverID)" }
        return step.clientID.uuidString
    }

    @ViewBuilder
    private var pendingConfirmationBanner: some View {
        if let target = annotationPendingDelete {
            VStack(alignment: .leading, spacing: 8) {
                Text("Delete Note? This can't be undone.")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                HStack(spacing: 12) {
                    Button(role: .destructive) {
                        commitPendingConfirmation()
                    } label: {
                        Text("Delete")
                            .frame(maxWidth: .infinity, minHeight: confirmationButtonMinHeight)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: true))
                    .accessibilityIdentifier("confirmDeleteNoteButton")

                    Button("Cancel", role: .cancel) {
                        cancelPendingConfirmation()
                    }
                    .frame(maxWidth: .infinity, minHeight: confirmationButtonMinHeight)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("cancelDeleteNoteButton")
                }
            }
            .padding(12)
            .background(
                ReadingComfortColors.cardSurface(for: colorScheme, increasedContrast: isHighContrast),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(ReadingComfortColors.cardBorder(for: colorScheme, increasedContrast: true), lineWidth: 1.5)
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("deleteNoteConfirmationBanner")
            .onAppear {
                _ = target
                AccessibilityNotification.Announcement("Delete Note? This can't be undone.").post()
            }
        } else if let target = stepTimerPendingReset {
            let suffix = timerIdentifierSuffix(for: target.step)
            VStack(alignment: .leading, spacing: 8) {
                Text("Reset Timer? This resets the step timer back to its original duration.")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                HStack(spacing: 12) {
                    Button(role: .destructive) {
                        commitPendingConfirmation()
                    } label: {
                        Text("Reset")
                            .frame(maxWidth: .infinity, minHeight: confirmationButtonMinHeight)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: true))
                    .accessibilityIdentifier("confirmResetTimerButton_\(suffix)")

                    Button("Cancel", role: .cancel) {
                        cancelPendingConfirmation()
                    }
                    .frame(maxWidth: .infinity, minHeight: confirmationButtonMinHeight)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("cancelResetTimerButton_\(suffix)")
                }
            }
            .padding(12)
            .background(
                ReadingComfortColors.cardSurface(for: colorScheme, increasedContrast: isHighContrast),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(ReadingComfortColors.cardBorder(for: colorScheme, increasedContrast: true), lineWidth: 1.5)
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("resetTimerConfirmationBanner_\(suffix)")
            .onAppear {
                AccessibilityNotification.Announcement("Reset Timer?").post()
            }
        }
    }

    private func commitPendingConfirmation() {
        if let target = annotationPendingDelete {
            annotationPendingDelete = nil
            Task {
                switch target {
                case .step(let annotation):
                    await deleteStepAnnotation(annotation)
                case .session(let annotation):
                    await deleteSessionAnnotation(annotation)
                }
            }
            return
        }
        if let target = stepTimerPendingReset {
            stepTimerPendingReset = nil
            Task {
                await StepTimerActions.reset(
                    timeKeeper: target.timeKeeper,
                    step: target.step,
                    sessionServerID: sessionServerID,
                    modelContext: modelContext,
                    appSession: appSession
                )
                if let sessionServerID {
                    await refreshTimeKeepers(sessionServerID: sessionServerID)
                }
            }
        }
    }

    private func cancelPendingConfirmation() {
        annotationPendingDelete = nil
        stepTimerPendingReset = nil
    }

    private func handleConfirmationTrigger(_ trigger: BenchCommandTrigger) -> Bool {
        guard hasPendingConfirmation else { return false }
        switch trigger {
        case .confirm:
            commitPendingConfirmation()
            return true
        case .cancel:
            cancelPendingConfirmation()
            return true
        default:
            return false
        }
    }

    private var benchModeButton: some View {
        Button {
            openBenchMode()
        } label: {
            Label("Bench Mode", systemImage: "mic.badge.plus")
        }
        .tutorialAnchor("session.openBenchMode", setAccessibilityIdentifier: false)
        .accessibilityIdentifier("openBenchModeButton")
    }

    private func openBenchMode() {
        #if os(macOS)
        openWindow(id: "bench-mode-window", value: BenchModeWindowID(namespaceID: namespaceID, sessionClientID: sessionClientID))
        #else
        isShowingBenchMode = true
        #endif
    }

    private var showsModePicker: Bool {
        !showsNotebook && focusedStepClientID == nil && !protocols.isEmpty
    }

    private var showsProtocolPicker: Bool {
        focusedStepClientID == nil && (showsNotebook || isProtocolMode) && protocols.count > 1
    }

    private var hasServerSessionActions: Bool {
        currentSession?.serverID != nil && !appSession.locksServerRecords
    }

    private var canOpenSessionInWindow: Bool {
        focusedStepClientID == nil && PlatformWindowPreference.prefersSeparateWindow
    }

    private var canOpenBenchMode: Bool {
        focusedStepClientID == nil && !steps.isEmpty
    }

    private var sessionCommandActions: SessionCommandActions {
        var actions = SessionCommandActions(
            toggleHideScratched: { hideScratched.toggle() }
        )
        if showsModePicker {
            actions.showProtocol = { isProtocolMode = true }
            actions.showNotes = { isProtocolMode = false }
        }
        if focusedStepClientID == nil {
            actions.toggleNotebook = { prefersSessionNotebook.toggle() }
        }
        if canOpenBenchMode {
            actions.openBenchMode = { openBenchMode() }
        }
        #if os(iOS)
        actions.openViewOptions = { isShowingViewOptions = true }
        #endif
        return actions
    }

    @ToolbarContentBuilder
    private var sessionToolbar: some ToolbarContent {
        #if os(macOS)
        if focusedStepClientID == nil {
            ToolbarItem {
                Button {
                    prefersSessionNotebook.toggle()
                } label: {
                    Label(showsNotebook ? "Standard View" : "Notebook View", systemImage: showsNotebook ? "list.bullet" : "book")
                }
                .accessibilityIdentifier("toggleSessionNotebookButton")
            }
        }
        if showsNotebook {
            ToolbarItem {
                Menu {
                    if currentSession?.serverID != nil, !appSession.locksServerRecords {
                        Button("Edit Session", systemImage: "pencil") {
                            isShowingEditSheet = true
                        }
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task { await refreshFromServer() }
                        }
                        .disabled(isRefreshing)
                    }
                    Toggle("Hide Scratched", isOn: $hideScratched)
                } label: {
                    Label("Session Details", systemImage: "ellipsis.circle")
                }
            }
        }
        if !showsNotebook, focusedStepClientID == nil, !protocols.isEmpty {
            ToolbarItem {
                Picker("Mode", selection: $isProtocolMode) {
                    Text("Protocol").tag(true)
                    Text("Notes").tag(false)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("sessionModePicker")
            }
        }
        if focusedStepClientID == nil, (showsNotebook || isProtocolMode), protocols.count > 1 {
            ToolbarItem {
                Picker("Protocol", selection: $selectedProtocolIndex) {
                    ForEach(protocols.indices, id: \.self) { index in
                        Text(protocols[index].protocolTitle).tag(index)
                    }
                }
                .accessibilityIdentifier("sessionProtocolPicker")
            }
        }
        if focusedStepClientID == nil, !steps.isEmpty {
            ToolbarItem {
                benchModeButton
            }
        }
        if !showsNotebook {
            ToolbarItem {
                Toggle(isOn: $hideScratched) {
                    Label("Hide Scratched", systemImage: hideScratched ? "eye.slash.fill" : "eye.slash")
                }
                .toggleStyle(.button)
                .accessibilityIdentifier("hideScratchedToggle")
            }
            if focusedStepClientID == nil, PlatformWindowPreference.prefersSeparateWindow {
                ToolbarItem {
                    Button {
                        openWindow(id: "session-detail-window", value: SessionDetailWindowID(namespaceID: namespaceID, sessionClientID: sessionClientID))
                    } label: {
                        Label("Open in New Window", systemImage: "macwindow.badge.plus")
                    }
                    .accessibilityIdentifier("openSessionInWindowButton")
                }
            }
            if currentSession?.serverID != nil, !appSession.locksServerRecords {
                ToolbarItem {
                    Button {
                        Task { await refreshFromServer() }
                    } label: {
                        if isRefreshing {
                            ProgressView()
                        } else {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(isRefreshing)
                    .accessibilityIdentifier("refreshSessionButton")
                }
                ToolbarItem {
                    Button {
                        isShowingEditSheet = true
                    } label: {
                        Label("Edit Session", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("editSessionButton")
                }
                ToolbarItem {
                    Button {
                        isShowingProtocolsIOExportSheet = true
                    } label: {
                        Label("Export to protocols.io…", systemImage: "link")
                    }
                    .accessibilityIdentifier("exportSessionToProtocolsIOButton")
                }
                if isOwner {
                    ToolbarItem {
                        Button {
                            isShowingAccessSheet = true
                        } label: {
                            Label("Manage Access", systemImage: "person.2.badge.gearshape")
                        }
                        .accessibilityIdentifier("manageSessionAccessButton")
                    }
                }
                ToolbarItem {
                    Button(role: .destructive) {
                        Task { await deleteSession() }
                    } label: {
                        if isDeleting {
                            ProgressView()
                        } else {
                            Label("Delete Session", systemImage: "trash")
                        }
                    }
                    .disabled(isDeleting)
                    .accessibilityIdentifier("deleteSessionButton")
                }
            }
        }
            #else
        if canOpenBenchMode {
            ToolbarItem {
                benchModeButton
            }
        }
        ToolbarItem {
            Button {
                isShowingViewOptions = true
            } label: {
                Label("View Options", systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier("sessionViewOptionsButton")
            .popover(isPresented: $isShowingViewOptions) {
                viewOptionsPanel
                    .frame(minWidth: 340, idealWidth: 380, minHeight: 360, idealHeight: 440)
                    .presentationCompactAdaptation(.sheet)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Color(uiColor: .systemGroupedBackground))
            }
        }
        if hasServerSessionActions || canOpenSessionInWindow {
            ToolbarItem {
                Menu {
                    if canOpenSessionInWindow {
                        Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                            openWindow(id: "session-detail-window", value: SessionDetailWindowID(namespaceID: namespaceID, sessionClientID: sessionClientID))
                        }
                        .accessibilityIdentifier("openSessionInWindowButton")
                    }
                    if hasServerSessionActions {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task { await refreshFromServer() }
                        }
                        .disabled(isRefreshing)
                        .accessibilityIdentifier("refreshSessionButton")
                        Button("Edit Session", systemImage: "pencil") {
                            isShowingEditSheet = true
                        }
                        .accessibilityIdentifier("editSessionButton")
                        Button("Export to protocols.io…", systemImage: "link") {
                            isShowingProtocolsIOExportSheet = true
                        }
                        .accessibilityIdentifier("exportSessionToProtocolsIOButton")
                        if isOwner {
                            Button("Manage Access", systemImage: "person.2.badge.gearshape") {
                                isShowingAccessSheet = true
                            }
                            .accessibilityIdentifier("manageSessionAccessButton")
                        }
                        Divider()
                        Button("Delete Session", systemImage: "trash", role: .destructive) {
                            Task { await deleteSession() }
                        }
                        .disabled(isDeleting)
                        .accessibilityIdentifier("deleteSessionButton")
                    }
                } label: {
                    Label("Session Actions", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("sessionActionsMenu")
            }
        }
        #endif
    }

    #if os(iOS)
    private var viewOptionsPanel: some View {
        NavigationStack {
            Form {
                if showsModePicker {
                    Section {
                        Picker("Show", selection: $isProtocolMode) {
                            Text("Protocol").tag(true)
                            Text("Notes").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityIdentifier("sessionModePicker")
                    }
                }
                if showsProtocolPicker {
                    Section {
                        Picker("Protocol", selection: $selectedProtocolIndex) {
                            ForEach(protocols.indices, id: \.self) { index in
                                Text(protocols[index].protocolTitle).tag(index)
                            }
                        }
                        .accessibilityIdentifier("sessionProtocolPicker")
                    }
                }
                Section {
                    if focusedStepClientID == nil {
                        Toggle("Notebook View", isOn: $prefersSessionNotebook)
                            .accessibilityIdentifier("sessionNotebookToggle")
                    }
                    Toggle("Hide Scratched", isOn: $hideScratched)
                        .accessibilityIdentifier("hideScratchedToggle")
                    if currentSession != nil {
                        Toggle(
                            "Pin to Apple Watch",
                            isOn: Binding(
                                get: { appSession.watchBenchSync.isPinned(sessionClientID) },
                                set: { _ in _ = appSession.watchBenchSync.togglePinned(sessionClientID, appSession: appSession) }
                            )
                        )
                        .accessibilityIdentifier("pinSessionToWatchToggle")
                    }
                }
            }
            .navigationTitle("View Options")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
    #endif

    var body: some View {
        ScrollViewReader { scrollProxy in
        Group {
            if showsNotebook {
                sessionPage.listStyle(.plain)
            } else {
                sessionPage
            }
        }
        .navigationTitle(showsNotebook ? (currentSession?.name ?? "Session") : (focusedStepClientID == nil ? "Session" : "Step"))
        .tutorialScreen("sessionDetail:\(sessionClientID.uuidString.lowercased())")
        .toolbar { sessionToolbar }
        .focusedSceneValue(\.sessionCommandActions, sessionCommandActions)
        .sheet(isPresented: $isShowingEditSheet) {
            if let currentSession {
                EditSessionSheet(session: currentSession)
            }
        }
        .sheet(isPresented: $isShowingAccessSheet) {
            if let sessionServerID {
                AccessManagementView(target: .session(serverID: sessionServerID))
            }
        }
        .sheet(isPresented: $isShowingProtocolsIOExportSheet) {
            if let sessionServerID {
                ExportSessionToProtocolsIOSheet(sessionServerID: sessionServerID)
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $isShowingBenchMode) {
            BenchModeView(
                sessionClientID: sessionClientID,
                sessionServerID: sessionServerID,
                sessionName: currentSession?.name ?? "Session",
                protocols: protocols,
                onTakePhoto: { step, data in Task { await handleStepPhoto(step: step, data: data) } },
                onSaveAudio: { step, fileURL, transcription, language, translation in
                    let services = appSession.makeSyncServices()
                    let clientID = try await services.stepAnnotationSync.createAudioAnnotation(
                        sessionClientID: sessionClientID,
                        stepClientID: step.clientID,
                        recordedFileURL: fileURL,
                        transcription: transcription,
                        language: language,
                        translation: translation
                    )
                    Task { await syncStepAudioAnnotation(clientID: clientID) }
                    return clientID
                },
                onRefreshTimeKeepers: {
                    if let sessionServerID {
                        await refreshTimeKeepers(sessionServerID: sessionServerID)
                    }
                }
            )
        }
        #endif
        .sheet(item: $annotationTargetStep) { step in
            let onSaveStepAudio: (URL, String?, String?, String?) async throws -> Void = { fileURL, transcription, language, translation in
                let services = appSession.makeSyncServices()
                let clientID = try await services.stepAnnotationSync.createAudioAnnotation(
                    sessionClientID: sessionClientID,
                    stepClientID: step.clientID,
                    recordedFileURL: fileURL,
                    transcription: transcription,
                    language: language,
                    translation: translation
                )
                Task { await syncStepAudioAnnotation(clientID: clientID) }
            }
            let onQueueStepMedia: (RecordingMode, URL, TranscriptionSnapshot, Bool, Double) async throws -> Void = { mode, fileURL, snapshot, translate, duration in
                try await queueStepMedia(step: step, mode: mode, fileURL: fileURL, snapshot: snapshot, translate: translate, duration: duration)
            }
            let onSaveStepVideo: (URL, String?, String?, String?) async throws -> Void = { fileURL, transcription, language, translation in
                let services = appSession.makeSyncServices()
                let clientID = try await services.stepAnnotationSync.createFileAnnotation(
                    sessionClientID: sessionClientID,
                    stepClientID: step.clientID,
                    fileURL: fileURL,
                    fileExtension: "mov",
                    annotationType: "video",
                    transcription: transcription,
                    language: language,
                    translation: translation
                )
                Task { await syncStepVideoAnnotation(clientID: clientID) }
            }
            AddAnnotationSheet(
                scope: .step(step),
                sessionName: currentSession?.name ?? "Session",
                stepInstruction: StepTemplateRenderer.renderPlainText(
                    stepDescription: step.stepDescription, reagents: stepReagents(for: step)
                ),
                sessionServerID: sessionServerID,
                sessionClientID: sessionClientID,
                onSaveText: { text in Task { await saveAnnotation(step: step, text: text) } },
                onPickPhoto: { data in Task { await handleStepPhoto(step: step, data: data) } },
                onPickVideo: { data, fileExtension in Task { await handleStepVideo(step: step, data: data, fileExtension: fileExtension) } },
                onSaveSketch: { data in Task { await handleStepSketch(step: step, data: data) } },
                onSaveAudio: onSaveStepAudio,
                onSaveVideo: onSaveStepVideo,
                onSaveCalculator: { data in Task { await handleStepCalculator(step: step, data: data) } },
                onSaveMolarityCalculator: { data in Task { await handleStepMolarityCalculator(step: step, data: data) } },
                contextualVocabulary: transcriptionVocabulary(for: step),
                onSaveMediaToQueue: onQueueStepMedia
            )
        }
        .sheet(isPresented: $isShowingSessionAnnotationSheet) {
            let onSaveSessionAudio: (URL, String?, String?, String?) async throws -> Void = { fileURL, transcription, language, translation in
                let services = appSession.makeSyncServices()
                let clientID = try await services.sessionAnnotationSync.createAudioAnnotation(
                    sessionClientID: sessionClientID,
                    recordedFileURL: fileURL,
                    transcription: transcription,
                    language: language,
                    translation: translation
                )
                Task { await syncSessionAudioAnnotation(clientID: clientID) }
            }
            let onSaveSessionVideo: (URL, String?, String?, String?) async throws -> Void = { fileURL, transcription, language, translation in
                let services = appSession.makeSyncServices()
                let clientID = try await services.sessionAnnotationSync.createFileAnnotation(
                    sessionClientID: sessionClientID,
                    fileURL: fileURL,
                    fileExtension: "mov",
                    annotationType: "video",
                    transcription: transcription,
                    language: language,
                    translation: translation
                )
                Task { await syncSessionVideoAnnotation(clientID: clientID) }
            }
            AddAnnotationSheet(
                scope: .session,
                sessionName: currentSession?.name ?? "Session",
                sessionServerID: sessionServerID,
                sessionClientID: sessionClientID,
                onSaveText: { _ in },
                onPickPhoto: { data in Task { await handleSessionPhoto(data: data) } },
                onPickVideo: { data, fileExtension in Task { await handleSessionVideo(data: data, fileExtension: fileExtension) } },
                onSaveSketch: { data in Task { await handleSessionSketch(data: data) } },
                onSaveAudio: onSaveSessionAudio,
                onSaveVideo: onSaveSessionVideo,
                onSaveCalculator: { _ in },
                onSaveMolarityCalculator: { _ in },
                contextualVocabulary: transcriptionVocabulary(for: nil),
                onSaveMediaToQueue: { mode, fileURL, snapshot, translate, duration in
                    try await queueSessionMedia(mode: mode, fileURL: fileURL, snapshot: snapshot, translate: translate, duration: duration)
                }
            )
        }
        .sheet(item: $variationTargetStep, onDismiss: {
            Task { await refetchStepVariations() }
        }) { step in
            if let stepServerID = step.serverID, let sessionServerID {
                AddStepVariationSheet(stepServerID: stepServerID, sessionServerID: sessionServerID)
            }
        }
        .alert("Couldn't save annotation", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .safeAreaInset(edge: .top) {
            pendingConfirmationBanner
        }
        .onKeyPress(keys: [.escape], phases: .down) { press in
            guard hasPendingConfirmation, press.modifiers.isEmpty else { return .ignored }
            cancelPendingConfirmation()
            return .handled
        }
        .onKeyPress(phases: .down) { press in
            guard hasPendingConfirmation,
                  let trigger = benchInputConfig.resolveKeyPress(
                      keyEquivalent: press.key,
                      characters: press.characters,
                      modifiers: press.modifiers,
                      isTextFieldFocused: false
                  ) else {
                return .ignored
            }
            return handleConfirmationTrigger(trigger) ? .handled : .ignored
        }
        #if os(iOS)
        .background(
            BenchHardwareKeyInterceptor(
                shouldHoldFirstResponder: hasPendingConfirmation && !isShowingBenchMode,
                priorityNavigationKeys: [],
                onRemappableKey: { key, modifiers in
                    guard hasPendingConfirmation,
                          let trigger = benchInputConfig.resolveRemappableKey(
                              key,
                              modifiers: modifiers,
                              isTextFieldFocused: false
                          ) else {
                        return false
                    }
                    return handleConfirmationTrigger(trigger)
                },
                onCharacterKey: { character, characters, modifiers in
                    guard hasPendingConfirmation,
                          let trigger = benchInputConfig.resolveKeyPress(
                              keyCharacter: character,
                              characters: characters,
                              modifiers: modifiers,
                              isTextFieldFocused: false
                          ) else {
                        return false
                    }
                    return handleConfirmationTrigger(trigger)
                },
                onDirectTrigger: { trigger in
                    handleConfirmationTrigger(trigger)
                },
                onEscape: {
                    guard hasPendingConfirmation else { return false }
                    cancelPendingConfirmation()
                    return true
                }
            )
            .frame(width: 1, height: 1)
        )
        #elseif os(macOS)
        .background(
            BenchHardwareKeyInterceptor(
                onRemappableKey: { key, modifiers, _ in
                    guard hasPendingConfirmation,
                          let trigger = benchInputConfig.resolveRemappableKey(
                              key,
                              modifiers: modifiers,
                              isTextFieldFocused: false
                          ) else {
                        return false
                    }
                    return handleConfirmationTrigger(trigger)
                },
                onEscape: { _ in
                    guard hasPendingConfirmation else { return false }
                    cancelPendingConfirmation()
                    return true
                }
            )
            .frame(width: 0, height: 0)
        )
        #endif
        .onChange(of: hasPendingConfirmation) { _, active in
            if active {
                gameControllerTrigger.activate { trigger in
                    _ = handleConfirmationTrigger(trigger)
                }
            } else {
                gameControllerTrigger.deactivate()
            }
        }
        .onDisappear {
            gameControllerTrigger.deactivate()
        }
        .task(id: highlightAnnotationServerID) {
            guard let highlightAnnotationServerID else { return }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation {
                scrollProxy.scrollTo(AnyHashable(highlightAnnotationServerID), anchor: .center)
            }
            highlightedAnnotationServerID = highlightAnnotationServerID
            try? await Task.sleep(for: .seconds(2))
            withAnimation {
                highlightedAnnotationServerID = nil
            }
        }
        .task {
            guard !Task.isCancelled, appSession.isAuthenticated, !appSession.isTutorialNotebook else { return }
            await linkBookingAnnotations()
            let context = ModelContext(appSession.modelContainer)
            let descriptor = FetchDescriptor<CachedStepAnnotation>(
                predicate: #Predicate { $0.annotationType == "booking" && $0.instrumentUsageServerID != nil }
            )
            guard ((try? context.fetchCount(descriptor)) ?? 0) > 0 else { return }
            try? await appSession.makeSyncServices().instrumentSync.refetchInstrumentUsage()
        }
        .task {
            guard !Task.isCancelled, modelContext.container === appSession.modelContainer else { return }
            guard highlightAnnotationServerID == nil, focusedStepClientID == nil, (showsNotebook || isProtocolMode),
                  let lastViewedStepClientID = currentSession?.lastViewedStepClientID,
                  steps.contains(where: { $0.clientID == lastViewedStepClientID }) else { return }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation {
                scrollProxy.scrollTo(lastViewedStepClientID, anchor: .top)
            }
        }
        .task(id: sessionServerID) {
            guard let sessionServerID else { return }
            await refreshTimeKeepers(sessionServerID: sessionServerID)
            for await event in await appSession.timeKeeperEvents() {
                guard event.sessionServerID == sessionServerID else { continue }
                await refreshTimeKeepers(sessionServerID: sessionServerID)
            }
        }
        .task(id: "\(sessionServerID ?? -1)_\(selectedProtocolIndex)") {
            await refetchStepVariations()
        }
        #if os(iOS)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = keepScreenOnDuringSession
        }
        .onChange(of: keepScreenOnDuringSession) { _, enabled in
            UIApplication.shared.isIdleTimerDisabled = enabled
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        #endif
        }
    }

    private func refetchStepVariations() async {
        guard let sessionServerID else { return }
        for step in steps {
            guard let stepServerID = step.serverID else { continue }
            try? await appSession.makeSyncServices().stepVariationSync.refetch(stepServerID: stepServerID, sessionServerID: sessionServerID)
        }
    }

    private func linkBookingAnnotations() async {
        let services = appSession.makeSyncServices()
        guard let usages = try? await services.stepAnnotationSync.linkBookingAnnotations(sessionClientID: sessionClientID) else { return }
        try? await services.instrumentSync.cacheInstrumentUsage(usages)
    }

    private func refreshFromServer() async {
        guard let sessionServerID else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let services = appSession.makeSyncServices()
        try? await services.sessionSync.refetchAll()
        try? await services.sessionAnnotationSync.refetchAll()
        try? await services.stepAnnotationSync.refetchAll()
        await linkBookingAnnotations()
        await refreshTimeKeepers(sessionServerID: sessionServerID)
        await refetchStepVariations()
    }

    private func refreshTimeKeepers(sessionServerID: Int64) async {
        guard let dtos = try? await appSession.makeSyncServices().timeKeeperSync.fetchTimeKeepers(sessionServerID: sessionServerID) else { return }
        for dto in dtos {
            let stepClientID = dto.step.flatMap { stepServerID in allSteps.first(where: { $0.serverID == stepServerID })?.clientID }
            if let existing = allTimeKeepers.first(where: { $0.serverID == dto.id })
                ?? allTimeKeepers.first(where: { $0.serverID == nil && $0.sessionClientID == sessionClientID && $0.stepClientID == stepClientID }) {
                existing.serverID = dto.id
                existing.started = dto.started
                existing.startTime = dto.startTime
                existing.currentDuration = dto.currentDuration
                existing.originalDuration = dto.originalDuration
            } else {
                modelContext.insert(CachedTimeKeeper(
                    serverID: dto.id,
                    sessionClientID: sessionClientID,
                    stepClientID: stepClientID,
                    started: dto.started,
                    startTime: dto.startTime,
                    currentDuration: dto.currentDuration,
                    originalDuration: dto.originalDuration
                ))
            }
        }
        try? modelContext.save()
    }

    private func stepAnnotationFile(clientID: UUID) async throws -> (data: Data, suggestedFilename: String?) {
        try await appSession.makeSyncServices().stepAnnotationSync.downloadFile(clientID: clientID)
    }

    private func sessionAnnotationFile(clientID: UUID) async throws -> (data: Data, suggestedFilename: String?) {
        try await appSession.makeSyncServices().sessionAnnotationSync.downloadFile(clientID: clientID)
    }

    private func refreshStepTranscription(serverID: Int64) async {
        _ = try? await appSession.makeSyncServices().stepAnnotationSync.refreshTranscription(serverID: serverID)
    }

    private func stepEventAnnotationID(serverID: Int64) async -> Int64? {
        try? await appSession.makeSyncServices().stepAnnotationSync.annotationID(serverID: serverID)
    }

    private func sessionEventAnnotationID(serverID: Int64) async -> Int64? {
        try? await appSession.makeSyncServices().sessionAnnotationSync.annotationID(serverID: serverID)
    }

    private func refreshSessionTranscription(serverID: Int64) async {
        _ = try? await appSession.makeSyncServices().sessionAnnotationSync.refreshTranscription(serverID: serverID)
    }

    private func deleteSession() async {
        guard let serverID = currentSession?.serverID else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await appSession.makeSyncServices().sessionSync.delete(serverID: serverID)
            checklistStore.clearSession(sessionClientID: sessionClientID, contextKey: checklistContextKey)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func handleStepPhoto(step: CachedProtocolStep, data: Data) async {
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.stepAnnotationSync.createImageAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            imageData: data
        ) else { return }
        await syncStepImageAnnotation(clientID: clientID)
    }

    private func handleSessionPhoto(data: Data) async {
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.sessionAnnotationSync.createImageAnnotation(
            sessionClientID: sessionClientID,
            imageData: data
        ) else { return }
        await syncSessionImageAnnotation(clientID: clientID)
    }

    private func syncStepImageAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedImageAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateStepImageAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateStepImageAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func syncSessionImageAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.sessionAnnotationSync.syncLocallyCreatedImageAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateSessionImageAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateSessionImageAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func handleStepVideo(step: CachedProtocolStep, data: Data, fileExtension: String) async {
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.stepAnnotationSync.createVideoAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            videoData: data,
            fileExtension: fileExtension
        ) else { return }
        await syncStepVideoAnnotation(clientID: clientID)
    }

    private func handleSessionVideo(data: Data, fileExtension: String) async {
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.sessionAnnotationSync.createVideoAnnotation(
            sessionClientID: sessionClientID,
            videoData: data,
            fileExtension: fileExtension
        ) else { return }
        await syncSessionVideoAnnotation(clientID: clientID)
    }

    private func queueStepMedia(
        step: CachedProtocolStep,
        mode: RecordingMode,
        fileURL: URL,
        snapshot: TranscriptionSnapshot,
        translate: Bool,
        duration: Double
    ) async throws {
        let services = appSession.makeSyncServices()
        let clientID: UUID
        switch mode {
        case .audio:
            clientID = try await services.stepAnnotationSync.createAudioAnnotation(
                sessionClientID: sessionClientID,
                stepClientID: step.clientID,
                recordedFileURL: fileURL,
                transcription: nil,
                language: nil,
                translation: nil
            )
        case .video:
            clientID = try await services.stepAnnotationSync.createFileAnnotation(
                sessionClientID: sessionClientID,
                stepClientID: step.clientID,
                fileURL: fileURL,
                fileExtension: fileURL.pathExtension.isEmpty ? "mov" : fileURL.pathExtension,
                annotationType: "video",
                transcription: nil,
                language: nil,
                translation: nil
            )
        }
        try await OnDeviceTranscriptionQueue.shared.enqueue(
            annotationClientID: clientID,
            audioURL: fileURL,
            snapshot: snapshot,
            translateToEnglish: translate,
            clipDurationSeconds: duration,
            session: appSession
        )
        switch mode {
        case .audio:
            Task { await syncStepAudioAnnotation(clientID: clientID) }
        case .video:
            Task { await syncStepVideoAnnotation(clientID: clientID) }
        }
    }

    private func queueSessionMedia(
        mode: RecordingMode,
        fileURL: URL,
        snapshot: TranscriptionSnapshot,
        translate: Bool,
        duration: Double
    ) async throws {
        let services = appSession.makeSyncServices()
        let clientID: UUID
        switch mode {
        case .audio:
            clientID = try await services.sessionAnnotationSync.createAudioAnnotation(
                sessionClientID: sessionClientID,
                recordedFileURL: fileURL,
                transcription: nil,
                language: nil,
                translation: nil
            )
        case .video:
            clientID = try await services.sessionAnnotationSync.createFileAnnotation(
                sessionClientID: sessionClientID,
                fileURL: fileURL,
                fileExtension: fileURL.pathExtension.isEmpty ? "mov" : fileURL.pathExtension,
                annotationType: "video",
                transcription: nil,
                language: nil,
                translation: nil
            )
        }
        try await OnDeviceTranscriptionQueue.shared.enqueue(
            annotationClientID: clientID,
            audioURL: fileURL,
            snapshot: snapshot,
            translateToEnglish: translate,
            clipDurationSeconds: duration,
            session: appSession
        )
        switch mode {
        case .audio:
            Task { await syncSessionAudioAnnotation(clientID: clientID) }
        case .video:
            Task { await syncSessionVideoAnnotation(clientID: clientID) }
        }
    }

    private func syncStepVideoAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedVideoAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateStepVideoAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateStepVideoAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func syncSessionVideoAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.sessionAnnotationSync.syncLocallyCreatedVideoAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateSessionVideoAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateSessionVideoAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func handleStepSketch(step: CachedProtocolStep, data: Data) async {
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.stepAnnotationSync.createSketchAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            sketchData: data
        ) else { return }
        await syncStepSketchAnnotation(clientID: clientID)
    }

    private func handleSessionSketch(data: Data) async {
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.sessionAnnotationSync.createSketchAnnotation(
            sessionClientID: sessionClientID,
            sketchData: data
        ) else { return }
        await syncSessionSketchAnnotation(clientID: clientID)
    }

    private func syncStepSketchAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedSketchAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateStepSketchAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateStepSketchAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func syncSessionSketchAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.sessionAnnotationSync.syncLocallyCreatedSketchAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateSessionSketchAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateSessionSketchAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func handleStepCalculator(step: CachedProtocolStep, data: Data) async {
        guard let historyJSON = String(data: data, encoding: .utf8) else { return }
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.stepAnnotationSync.createCalculatorAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            historyJSON: historyJSON
        ) else { return }
        await syncStepCalculatorAnnotation(clientID: clientID)
    }

    private func syncStepCalculatorAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedCalculatorAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func handleStepMolarityCalculator(step: CachedProtocolStep, data: Data) async {
        guard let historyJSON = String(data: data, encoding: .utf8) else { return }
        let services = appSession.makeSyncServices()
        guard let clientID = try? await services.stepAnnotationSync.createMolarityCalculatorAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            historyJSON: historyJSON
        ) else { return }
        await syncStepMolarityCalculatorAnnotation(clientID: clientID)
    }

    private func syncStepMolarityCalculatorAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedMolarityCalculatorAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func toggleSessionAnnotationScratched(_ annotation: CachedSessionAnnotation) async {
        if !appSession.isAuthenticated {
            annotation.scratched.toggle()
            try? modelContext.save()
            return
        }
        do {
            try await appSession.makeSyncServices().sessionAnnotationSync.setScratched(clientID: annotation.clientID, scratched: !annotation.scratched)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func deleteSessionAnnotation(_ annotation: CachedSessionAnnotation) async {
        do {
            try await appSession.makeSyncServices().sessionAnnotationSync.deleteAnnotation(clientID: annotation.clientID)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func toggleStepAnnotationScratched(_ annotation: CachedStepAnnotation) async {
        if !appSession.isAuthenticated {
            annotation.scratched.toggle()
            try? modelContext.save()
            return
        }
        do {
            try await appSession.makeSyncServices().stepAnnotationSync.setScratched(clientID: annotation.clientID, scratched: !annotation.scratched)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func deleteStepAnnotation(_ annotation: CachedStepAnnotation) async {
        do {
            try await appSession.makeSyncServices().stepAnnotationSync.deleteAnnotation(clientID: annotation.clientID)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func saveAnnotation(step: CachedProtocolStep, text: String) async {
        isSaving = true
        defer { isSaving = false }

        let services = appSession.makeSyncServices()
        let clientID = try? await services.stepAnnotationSync.createTextAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            text: text
        )

        guard appSession.isAuthenticated, let clientID else { return }
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func syncStepAudioAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.stepAnnotationSync.syncLocallyCreatedAudioAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateStepAudioAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateStepAudioAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func syncSessionAudioAnnotation(clientID: UUID) async {
        guard appSession.isAuthenticated else { return }
        let services = appSession.makeSyncServices()
        do {
            try await services.sessionAnnotationSync.syncLocallyCreatedAudioAnnotation(clientID: clientID)
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueCreateSessionAudioAnnotation(clientID: clientID)
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch SyncDependencyError.parentNotSynced {
            try? await services.outboxSync.enqueueCreateSessionAudioAnnotation(clientID: clientID)
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }
}
