import CupcakeModels
import CupcakeNetworking
import CupcakeOntology
import CupcakeSync
import CupcakeTranscription
import CupcakeWatchShared
import SwiftData
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

#if os(macOS)
struct BenchModeWindowID: Codable, Hashable {
    let namespaceID: UUID
    let sessionClientID: UUID
}

struct BenchModeWindowContent: View {
    let windowID: BenchModeWindowID?

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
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
        Group {
            if let session {
                BenchModeView(
                    sessionClientID: session.clientID,
                    sessionServerID: session.serverID,
                    sessionName: session.name ?? "Session",
                    protocols: attachedProtocols,
                    onTakePhoto: { _, _ in },
                    onSaveAudio: { step, fileURL, transcription, language, translation in
                        let services = appSession.makeSyncServices()
                        let clientID = try await services.stepAnnotationSync.createAudioAnnotation(
                            sessionClientID: session.clientID,
                            stepClientID: step.clientID,
                            recordedFileURL: fileURL,
                            transcription: transcription,
                            language: language,
                            translation: translation
                        )
                        Task {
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
                        return clientID
                    },
                    onRefreshTimeKeepers: {
                        guard let serverID = session.serverID else { return }
                        let services = appSession.makeSyncServices()
                        _ = try? await services.timeKeeperSync.fetchTimeKeepers(sessionServerID: serverID)
                    }
                )
            } else {
                ContentUnavailableView("Session Not Found", systemImage: "questionmark.square.dashed")
            }
        }
        .onChange(of: appSession.isTutorialNotebook) { wasTutorial, isTutorial in
            if wasTutorial && !isTutorial {
                dismiss()
            }
        }
        .onChange(of: appSession.dismissBenchModeRequested) { _, requested in
            if requested {
                dismiss()
            }
        }
    }
}

private struct MacOSWindowLevelAccessor: NSViewRepresentable {
    let isFloating: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            applyLevel(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            applyLevel(to: nsView.window)
        }
    }

    private func applyLevel(to window: NSWindow?) {
        guard let window else { return }
        window.level = isFloating ? .floating : .normal
    }
}
#endif

private struct BenchOntologyStoreKey: EnvironmentKey {
    static let defaultValue: ModelContainer? = nil
}

extension EnvironmentValues {
    var benchOntologyStore: ModelContainer? {
        get { self[BenchOntologyStoreKey.self] }
        set { self[BenchOntologyStoreKey.self] = newValue }
    }
}

private struct BenchModeInterruptionModifier: ViewModifier {
    let appSession: AppSession
    let dismiss: DismissAction

    func body(content: Content) -> some View {
        content
            .onChange(of: appSession.dismissBenchModeRequested) { _, requested in
                if requested {
                    appSession.dismissBenchModeRequested = false
                    dismiss()
                }
            }
            .confirmationDialog(
                "Link Received",
                isPresented: Binding(
                    get: { appSession.pendingBenchModeInterruption != nil },
                    set: { if !$0 { appSession.resolvePendingBenchModeInterruption(openResource: false) } }
                ),
                titleVisibility: .visible,
                presenting: appSession.pendingBenchModeInterruption
            ) { pending in
                Button("Open \(pending.resourceDescription)") {
                    appSession.resolvePendingBenchModeInterruption(openResource: true)
                }
                Button("Treat as Bench Mode Scan") {
                    appSession.resolvePendingBenchModeInterruption(openResource: false)
                }
            } message: { pending in
                Text("A link to \(pending.resourceDescription) was received while Bench Mode is active. You can open it now (and return to Bench Mode afterward), or treat it as a Bench Mode scan.")
            }
    }
}

struct BenchModeView: View {
    let sessionClientID: UUID
    let sessionServerID: Int64?
    let sessionName: String
    let protocols: [CachedProtocol]
    let onTakePhoto: (CachedProtocolStep, Data) -> Void
    let onSaveAudio: (CachedProtocolStep, URL, String?, String?, String?) async throws -> UUID
    let onRefreshTimeKeepers: () async -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.benchOntologyStore) private var ontologyStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var secondaryLabelStyle: Color {
        isHighContrast ? Color.primary : Color.primary.opacity(0.75)
    }

    private var cardSurfaceColor: Color {
        ReadingComfortColors.cardSurface(for: colorScheme, increasedContrast: isHighContrast)
    }

    private var cardBorderColor: Color {
        ReadingComfortColors.cardBorder(for: colorScheme, increasedContrast: isHighContrast)
    }

    private var cardBorderWidth: CGFloat {
        isHighContrast ? 1.5 : 1.0
    }

    private var usesTwoPaneLayout: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    @AppStorage("benchFeedbackVerbosity") private var verbosityRawValue = BenchFeedbackVerbosity.fullReadback.rawValue
    @AppStorage("benchHapticsEnabled") private var hapticsEnabled = true
    @AppStorage("spokenLanguageCode") private var spokenLanguageCode = Locale.current.identifier
    @AppStorage(BenchWakeWordModelStore.enabledDefaultsKey) private var wakeWordEnabled = false
    @AppStorage(BenchWakeWordModelStore.phraseDefaultsKey) private var wakeWordPhrase = BenchWakeWordModelStore.defaultPhrase
    @AppStorage(BenchWakeWordModelStore.sensitivityDefaultsKey) private var wakeWordSensitivityRaw = BenchWakeWordSensitivity.normalLab.rawValue
    @AppStorage(BenchSLMEngine.enabledDefaultsKey) private var benchSLMEnabled = false
    @AppStorage(BenchInputKeys.configData) private var benchInputConfigData = Data()
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false

    private var benchInputConfig: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: benchInputConfigData)
    }

    private var minTapTarget: CGFloat {
        AccessibleTapTargetMetrics.minimumDimension(largerTargets: largerTapTargets)
    }

    private var primaryControlHeight: CGFloat {
        AccessibleTapTargetMetrics.benchPrimaryControlHeight(largerTargets: largerTapTargets)
    }

    private var stepButtonSize: CGFloat {
        AccessibleTapTargetMetrics.benchStepButtonSize(largerTargets: largerTapTargets)
    }

    @Query private var allStepAnnotations: [CachedStepAnnotation]
    @Query private var allStepReagents: [CachedStepReagent]
    @Query private var allReagents: [CachedReagent]
    @Query private var allStoredReagents: [CachedStoredReagent]
    @Query private var allReagentActions: [CachedReagentAction]
    @Query private var allStorageObjects: [CachedStorageObject]
    @Query private var allInstruments: [CachedInstrument]
    @Query private var allTimeKeepers: [CachedTimeKeeper]
    @Query private var allMetadataColumns: [CachedMetadataColumn]
    @Query private var allSessionAnnotations: [CachedSessionAnnotation]
    @Query private var allMetadataLinks: [CachedSessionAnnotationMetadataLink]
    @State private var valuesTargetClientID: UUID?
    @Query private var allFavourites: [CachedFavouriteMetadataOption]

    @State private var currentStepIndex = 0
    @State private var speechEngine = BenchLiveSpeechEngine()
    @State private var wakeWordEngine = BenchWakeWordEngine()
    @State private var resumeWakeWordTask: Task<Void, Never>?
    @State private var feedback = BenchAudioFeedback()
    @State private var timerMilestoneTracker = BenchTimerMilestoneTracker()
    @State private var visualCue: BenchVisualCue?
    @State private var timerMilestoneTask: Task<Void, Never>?
    @State private var bluetoothTrigger = BenchBluetoothTrigger()
    @State private var gameControllerTrigger = BenchGameControllerTrigger()
    @State private var statusBanner = "Ready for voice or hotkey command"
    @State private var auditLog: [BenchAuditEntry] = []
    @State private var checklistStore = BenchChecklistStore.shared
    @AppStorage(BenchInputKeys.focusModeEnabled) private var isFocusMode = false
    @State private var isShowingFocusCommandField = false
    @State private var isShowingSimulatedController = false

    private var checklistContextKey: String {
        appSession.activeAttachmentContextKey
    }
    @State private var pendingConfirmation: PendingBenchMutation?
    @State private var lastUndoAction: BenchUndoAction?
    @State private var manualCommandText = ""
    @FocusState private var isCommandFieldFocused: Bool
    @State private var isShowingCamera = false
    @State private var isShowingAudioRecorder = false
    @State private var isShowingOCRCapture = false
    @State private var ocrCaptureMode: BenchOCRCaptureMode = .staticDisplay
    @State private var ocrCapturePreset: BenchOCRInstrumentPreset = .general
    @State private var isShowingScanStand = false
    @State private var isShowingBenchQRDeck = false
    @State private var isShowingBLESensors = false
    @State private var isProcessingSLM = false
    @State private var nfcService = CupcakeNFCService()
    @State private var bleController = BenchBLEController()
    @State private var unmatchedScanStandBarcode: String?
    @State private var bindBarcodeTarget: String?
    @State private var registerReagentBarcodeTarget: String?
    @State private var isShowingTutorialExitConfirm = false
    #if os(macOS)
    @State private var isFloatingOnTop = false
    #endif

    private static let commonBufferMolecularWeights: [String: Double] = [
        "tris": 121.14,
        "nacl": 58.44,
        "sodium chloride": 58.44,
        "hepes": 238.30,
        "edta": 292.24,
        "dtt": 154.25,
        "iaa": 184.96,
        "iodoacetamide": 184.96,
        "urea": 60.06,
        "sds": 288.38,
        "ammonium bicarbonate": 79.06,
    ]

    private enum BenchSLMResolvedActionKind {
        case reagentAction(storedReagentClientID: UUID, reagentName: String, quantity: Double, unit: String, actionType: String, stepClientID: UUID?)
        case addVariation(stepClientID: UUID, text: String)
        case addNote(stepClientID: UUID, text: String)
        case timer(action: TimeKeeperActionKind, label: String?, stepClientID: UUID?)
        case setMetadata(columnName: String, value: String, sourceLabel: String, isNewColumn: Bool)
    }

    private struct BenchSLMResolvedItem: Identifiable {
        let id: UUID
        var isIncluded: Bool
        let title: String
        let detail: String
        let kind: BenchSLMResolvedActionKind
    }

    private struct BenchSLMResolvedProposal {
        let transcript: String
        let engineLabel: String
        let rawJSON: String
        var items: [BenchSLMResolvedItem]
        let unresolvedWarnings: [String]
    }

    private enum PendingBenchMutation {
        case deductReagent(storedReagentClientID: UUID, reagentName: String, quantity: Double, unit: String, spoken: String, stepClientID: UUID?, transcript: String)
        case setMetadata(columnName: String, value: String, sourceLabel: String, isNewColumn: Bool, transcript: String)
        case addVariation(stepClientID: UUID, text: String, transcript: String)
        case resetTimer(stepClientID: UUID, stepNumber: Int, transcript: String)
        case slmBatch(BenchSLMResolvedProposal)

        var promptText: String {
            switch self {
            case .deductReagent(_, let reagentName, let quantity, let unit, let spoken, _, _):
                return "Reserve \(BenchModeView.amountLabel(spoken: spoken, quantity: quantity, unit: unit)) of \(reagentName). Confirm?"
            case .setMetadata(let columnLabel, let value, _, let isNewColumn, _):
                return "Set \(columnLabel)\(isNewColumn ? " (new column)" : "") to \(value). Confirm?"
            case .addVariation(_, let text, _):
                return "Log variation: \(text). Confirm?"
            case .resetTimer(_, let stepNumber, _):
                return "Reset timer for Step \(stepNumber)? Confirm?"
            case .slmBatch(let batch):
                let includedCount = batch.items.filter(\.isIncluded).count
                return "Apply \(includedCount) action\(includedCount == 1 ? "" : "s") from narration?"
            }
        }
    }

    private enum BenchUndoAction {
        case annotation(clientID: UUID)
        case reagentAction(actionClientID: UUID, storedReagentClientID: UUID, previousQuantity: Double)
    }

    private var verbosity: BenchFeedbackVerbosity {
        get { BenchFeedbackVerbosity(rawValue: verbosityRawValue) ?? .fullReadback }
        nonmutating set { verbosityRawValue = newValue.rawValue }
    }

    private var wakeWordSensitivity: BenchWakeWordSensitivity {
        BenchWakeWordSensitivity(rawValue: wakeWordSensitivityRaw) ?? .normalLab
    }

    private var orderedSteps: [(sectionTitle: String, step: CachedProtocolStep)] {
        protocols.flatMap { proto in
            proto.sections
                .sorted { $0.order < $1.order }
                .flatMap { section in
                    let title = section.sectionDescription?.isEmpty == false ? section.sectionDescription! : proto.protocolTitle
                    return section.steps
                        .sorted { $0.order < $1.order }
                        .map { (sectionTitle: title, step: $0) }
                }
        }
    }

    private var currentEntry: (sectionTitle: String, step: CachedProtocolStep)? {
        guard orderedSteps.indices.contains(currentStepIndex) else { return orderedSteps.first }
        return orderedSteps[currentStepIndex]
    }

    private var currentStep: CachedProtocolStep? {
        currentEntry?.step
    }

    private var sessionNotes: [CachedSessionAnnotation] {
        allSessionAnnotations
            .filter { $0.sessionClientID == sessionClientID && !$0.scratched }
            .sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    private var valuesTarget: CachedSessionAnnotation? {
        let notes = sessionNotes
        if let picked = valuesTargetClientID, let note = notes.first(where: { $0.clientID == picked }) {
            return note
        }
        return notes.first { $0.annotationType == "text" && $0.annotationText == SessionAnnotationMetadata.benchValuesTitle }
    }

    private var valuesTargetColumns: [CachedMetadataColumn] {
        guard let target = valuesTarget,
              let tableID = allMetadataLinks.first(where: { $0.sessionAnnotationClientID == target.clientID })?.metadataTableServerID else { return [] }
        return allMetadataColumns
            .filter { $0.metadataTableServerID == tableID && !$0.readonly && !$0.hidden }
            .sorted { $0.columnPosition < $1.columnPosition }
    }

    private var valuesTargetLabel: String {
        valuesTarget.map(noteLabel) ?? "New \"\(SessionAnnotationMetadata.benchValuesTitle)\" note"
    }

    private var valuesTargetDefaultsKey: String {
        "bench.valuesTarget.\(sessionClientID.uuidString)"
    }

    private func noteLabel(_ note: CachedSessionAnnotation) -> String {
        let text = note.annotationText.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = text.isEmpty ? "\(note.annotationType.capitalized) note" : text
        return label.count > 40 ? String(label.prefix(40)) + "…" : label
    }

    private func resolveBenchColumn(_ query: String) -> (name: String, ontologyType: String?, isNew: Bool)? {
        let columns = valuesTargetColumns
        let candidates = columns.map {
            BenchMetadataColumnCandidate(serverID: $0.serverID, name: $0.name, displayName: $0.displayName, ontologyType: $0.ontologyType)
        }
        if let match = BenchEntityResolver.bestColumnMatch(query: query, candidates: candidates) {
            return (match.name, match.ontologyType, false)
        }
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return (cleaned.prefix(1).uppercased() + cleaned.dropFirst(), nil, true)
    }

    private func recordBenchValue(columnName: String, value: String) async -> String? {
        let services = appSession.makeSyncServices()
        let target: UUID
        if let existing = valuesTarget {
            guard appSession.isEditableInContext(serverID: existing.serverID) else { return nil }
            target = existing.clientID
        } else {
            guard let created = try? await services.sessionAnnotationSync.createLocalTextAnnotation(
                sessionClientID: sessionClientID,
                text: SessionAnnotationMetadata.benchValuesTitle
            ) else { return nil }
            target = created
            valuesTargetClientID = created
            UserDefaults.standard.set(created.uuidString, forKey: valuesTargetDefaultsKey)
            if appSession.isForceOffline {
                try? await services.outboxSync.enqueueCreateSessionTextAnnotation(clientID: created)
            } else {
                do {
                    try await services.sessionAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: created)
                } catch {
                    try? await services.outboxSync.enqueueCreateSessionTextAnnotation(clientID: created)
                }
            }
        }
        guard (try? await services.sessionAnnotationSync.recordMetadataValueLocally(annotationClientID: target, columnName: columnName, value: value)) != nil else {
            return nil
        }
        let queued = (try? await services.outboxSync.hasPendingEntries(relatedClientID: target)) ?? false
        if appSession.isForceOffline || queued {
            try? await services.outboxSync.enqueueSetSessionAnnotationMetadataValue(annotationClientID: target, columnName: columnName, value: value)
        } else {
            do {
                try await services.sessionAnnotationSync.pushMetadataValue(annotationClientID: target, columnName: columnName, value: value)
            } catch {
                try? await services.outboxSync.enqueueSetSessionAnnotationMetadataValue(annotationClientID: target, columnName: columnName, value: value)
            }
        }
        return "Set \(columnName) to \(value) in \(valuesTargetLabel)."
    }

    private func step(withClientID clientID: UUID?) -> CachedProtocolStep? {
        guard let clientID else { return nil }
        return orderedSteps.first { $0.step.clientID == clientID }?.step
    }

    static func amountLabel(spoken: String, quantity: Double, unit: String) -> String {
        let stock = "\(quantity.formatted()) \(unit)"
        return spoken == stock ? stock : "\(spoken) (\(stock) from stock)"
    }

    private var availableStoredReagents: [CachedStoredReagent] {
        allStoredReagents.filter { !$0.isMissing }
    }

    private func stockAmount(_ quantity: Double, unit spokenUnit: String, storedReagentClientID: UUID) -> (quantity: Double, unit: String)? {
        guard let stockUnit = allStoredReagents.first(where: { $0.clientID == storedReagentClientID })?.reagentUnit,
              let converted = BenchUnitConverter.convert(quantity, from: spokenUnit, to: stockUnit) else { return nil }
        return (converted, stockUnit)
    }

    private func stockUnitLabel(_ storedReagentClientID: UUID) -> String {
        let unit = allStoredReagents.first(where: { $0.clientID == storedReagentClientID })?.reagentUnit ?? ""
        return unit.trimmingCharacters(in: .whitespaces).isEmpty ? "no unit" : unit
    }

    private func stepReagents(for step: CachedProtocolStep) -> [(stepReagent: CachedStepReagent, reagent: CachedReagent)] {
        allStepReagents
            .filter { $0.stepClientID == step.clientID }
            .compactMap { sr in
                guard let reagent = allReagents.first(where: { $0.clientID == sr.reagentClientID }) else { return nil }
                return (sr, reagent)
            }
    }

    private func annotations(for step: CachedProtocolStep) -> [CachedStepAnnotation] {
        allStepAnnotations
            .filter { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID && !$0.scratched }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        benchNavigationBody
            .tutorialScreen("benchMode:\(sessionClientID.uuidString.lowercased())")
            .tutorialOverlayHost(showsCompletionDialog: true, isBenchModeHost: true) {
                isShowingTutorialExitConfirm = true
            }
            .onChange(of: appSession.isTutorialNotebook) { _, isTutorial in
                if !isTutorial {
                    dismiss()
                }
            }
            .alert("Exit tutorial?", isPresented: $isShowingTutorialExitConfirm) {
                Button("Leave Tutorial", role: .destructive) {
                    Task {
                        await appSession.exitTutorial()
                        dismiss()
                    }
                }
                .accessibilityIdentifier("confirmExitTutorialButton")
                Button("Stay", role: .cancel) {}
            } message: {
                Text("Your tutorial progress is saved so you can resume anytime. Leaving returns you to your own notebook.")
            }
            #if os(macOS)
            .frame(minWidth: 780, minHeight: 540)
            #endif
    }

    private var benchNavigationBody: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let entry = currentEntry {
                    if isFocusMode && usesTwoPaneLayout {
                        focusModeBenchBody(entry: entry)
                            .tutorialScreen("benchFocusMode:\(sessionClientID.uuidString.lowercased())")
                    } else if usesTwoPaneLayout {
                        twoPaneBenchBody(entry: entry)
                    } else {
                        compactBenchScrollBody(entry: entry, isFocusMode: isFocusMode)
                            .background {
                                if isFocusMode {
                                    Color.clear
                                        .tutorialScreen("benchFocusMode:\(sessionClientID.uuidString.lowercased())")
                                }
                            }
                    }
                } else {
                    ContentUnavailableView("No Protocol Steps", systemImage: "list.bullet.clipboard")
                }

                Divider()
                if isFocusMode {
                    focusModeBottomControl
                } else {
                    bottomControls
                }
            }
            #if os(macOS)
            .navigationTitle("Bench Mode: \(sessionName)")
            .background(MacOSWindowLevelAccessor(isFloating: isFloatingOnTop))
            #else
            .navigationTitle("Bench Mode")
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeBenchModeButton")
                }
                #else
                ToolbarItem(placement: .navigation) {
                    Button {
                        isFloatingOnTop.toggle()
                    } label: {
                        Label(
                            isFloatingOnTop ? "Floating on Top" : "Float on Top",
                            systemImage: isFloatingOnTop ? "pin.fill" : "pin"
                        )
                    }
                    .help("Keep the Bench Mode window above other apps")
                    .accessibilityIdentifier("benchFloatOnTopToggle")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("closeBenchModeButton")
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        setFocusMode(!isFocusMode, transcript: "Focus mode")
                    } label: {
                        Label(
                            isFocusMode ? "Exit Focus" : "Focus",
                            systemImage: isFocusMode ? "viewfinder.circle.fill" : "viewfinder"
                        )
                    }
                    .tutorialAnchor("bench.focusMode", setAccessibilityIdentifier: false)
                    .accessibilityLabel(isFocusMode ? "Exit Focus Mode" : "Focus Mode")
                    .accessibilityIdentifier("benchFocusModeButton")
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Toggle(
                            "Focus Mode",
                            isOn: Binding(
                                get: { isFocusMode },
                                set: { setFocusMode($0, transcript: "Focus mode") }
                            )
                        )
                        .accessibilityIdentifier("benchMenuFocusModeToggle")
                        if appSession.isTutorialNotebook {
                            Button {
                                isShowingSimulatedController = true
                            } label: {
                                Label("Simulate External Controller", systemImage: "gamecontroller")
                            }
                            .accessibilityIdentifier("benchMenuSimulateControllerButton")
                        }
                        Divider()
                        Picker("Audio Feedback", selection: $verbosityRawValue) {
                            ForEach(BenchFeedbackVerbosity.allCases) { option in
                                Text(option.label).tag(option.rawValue)
                            }
                        }
                        Toggle("Haptic Feedback", isOn: $hapticsEnabled)
                            .accessibilityIdentifier("benchMenuHapticsToggle")
                        Divider()
                        Toggle("Wake Word (\"\(wakeWordPhrase)\")", isOn: $wakeWordEnabled)
                            .disabled(!BenchWakeWordModelStore.isDownloaded())
                        if !BenchWakeWordModelStore.isDownloaded() {
                            Text("Download wake-word model in Settings > Transcription")
                        }
                        Picker("Wake Sensitivity", selection: $wakeWordSensitivityRaw) {
                            ForEach(BenchWakeWordSensitivity.allCases) { preset in
                                Text(preset.label).tag(preset.rawValue)
                            }
                        }
                        Divider()
                        Toggle("Free-Form SLM Narration (Experimental)", isOn: $benchSLMEnabled)
                            .accessibilityIdentifier("benchMenuSLMToggle")
                        Picker("Values Go To", selection: Binding(
                            get: { valuesTarget?.clientID },
                            set: { picked in
                                valuesTargetClientID = picked
                                if let picked {
                                    UserDefaults.standard.set(picked.uuidString, forKey: valuesTargetDefaultsKey)
                                } else {
                                    UserDefaults.standard.removeObject(forKey: valuesTargetDefaultsKey)
                                }
                            }
                        )) {
                            if !sessionNotes.contains(where: { $0.annotationType == "text" && $0.annotationText == SessionAnnotationMetadata.benchValuesTitle }) {
                                Text("New \"\(SessionAnnotationMetadata.benchValuesTitle)\" note").tag(UUID?.none)
                            }
                            ForEach(sessionNotes) { note in
                                Text(noteLabel(note)).tag(Optional(note.clientID))
                            }
                        }
                        .accessibilityIdentifier("benchMenuValuesTargetPicker")
                        Divider()
                        Button {
                            unmatchedScanStandBarcode = nil
                            isShowingScanStand = true
                        } label: {
                            Label("Continuous Scan Stand", systemImage: "qrcode.viewfinder")
                        }
                        .accessibilityIdentifier("benchMenuScanStandButton")
                        Button {
                            isShowingBenchQRDeck = true
                        } label: {
                            Label("Print / Export Bench QR Deck", systemImage: "qrcode")
                        }
                        .accessibilityIdentifier("benchMenuExportQRDeckButton")
                        Button {
                            isShowingBLESensors = true
                        } label: {
                            Label("BLE Lab Sensors", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        .accessibilityIdentifier("benchMenuBLESensorsButton")
                        #if os(iOS)
                        Button {
                            appSession.watchBenchSync.pushSnapshot(
                                appSession: appSession,
                                activeSessionClientID: sessionClientID,
                                activeStepIndex: currentStepIndex
                            )
                            statusBanner = "Synced active session to Apple Watch"
                        } label: {
                            Label("Sync to Apple Watch", systemImage: "applewatch")
                        }
                        .accessibilityIdentifier("benchMenuSyncWatchButton")
                        #endif
                        if CupcakeNFCAvailability.isSupported {
                            Button {
                                nfcService.startReading(alertMessage: "Hold a Cupcake NFC tag near your iPhone.") { payload in
                                    Task { await handleBenchScannedPayload(payload) }
                                }
                            } label: {
                                Label("Scan NFC Tag", systemImage: "wave.3.right")
                            }
                            .accessibilityIdentifier("benchMenuScanNFCButton")
                        }
                    } label: {
                        Label(
                            verbosity.label,
                            systemImage: wakeWordEngine.isArmed ? "waveform.badge.mic" : (verbosity == .quiet ? "speaker.slash" : "speaker.wave.2")
                        )
                    }
                    .accessibilityIdentifier("benchVerbosityMenu")
                }
            }
            .onKeyPress(keys: [.space], phases: .down) { press in
                guard !isCommandFieldFocused, press.modifiers.isEmpty else { return .ignored }
                handleHardwareTrigger(.pushToTalkToggle)
                return .handled
            }
            .onKeyPress(keys: [.return], phases: .down) { press in
                guard !isCommandFieldFocused, press.modifiers.isEmpty else { return .ignored }
                handleHardwareTrigger(.pushToTalkToggle)
                return .handled
            }
            .onKeyPress(keys: [.escape], phases: .down) { press in
                guard press.modifiers.isEmpty else { return .ignored }
                if isCommandFieldFocused {
                    isCommandFieldFocused = false
                    #if os(macOS)
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    #endif
                    if pendingConfirmation != nil && manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        handleHardwareTrigger(.cancel)
                    }
                    return .handled
                }
                handleHardwareTrigger(.cancel)
                return .handled
            }
            .onKeyPress(phases: .down) { press in
                guard let trigger = benchInputConfig.resolveKeyPress(
                    keyEquivalent: press.key,
                    characters: press.characters,
                    modifiers: press.modifiers,
                    isTextFieldFocused: isCommandFieldFocused
                ) else {
                    return .ignored
                }
                handleHardwareTrigger(trigger)
                return .handled
            }
            #if os(iOS)
            .background(
                BenchHardwareKeyInterceptor(
                    shouldHoldFirstResponder: !isCommandFieldFocused && !isBenchPresentationActive,
                    priorityNavigationKeys: Set(
                        [BenchRemappableKey.pageUp, .pageDown, .leftArrow, .rightArrow].filter {
                            benchInputConfig.action(for: $0) != .disabled
                        }
                    ),
                    onRemappableKey: { key, modifiers in
                        guard let trigger = benchInputConfig.resolveRemappableKey(
                            key,
                            modifiers: modifiers,
                            isTextFieldFocused: isCommandFieldFocused
                        ) else {
                            return false
                        }
                        handleHardwareTrigger(trigger)
                        return true
                    },
                    onCharacterKey: { character, characters, modifiers in
                        guard let trigger = benchInputConfig.resolveKeyPress(
                            keyCharacter: character,
                            characters: characters,
                            modifiers: modifiers,
                            isTextFieldFocused: isCommandFieldFocused
                        ) else {
                            return false
                        }
                        handleHardwareTrigger(trigger)
                        return true
                    },
                    onDirectTrigger: { trigger in
                        guard !isCommandFieldFocused else { return false }
                        handleHardwareTrigger(trigger)
                        return true
                    },
                    onEscape: {
                        if isCommandFieldFocused {
                            isCommandFieldFocused = false
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            if pendingConfirmation != nil && manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                handleHardwareTrigger(.cancel)
                            }
                            return true
                        }
                        handleHardwareTrigger(.cancel)
                        return true
                    }
                )
                .frame(width: 1, height: 1)
            )
            #elseif os(macOS)
            .background(
                BenchHardwareKeyInterceptor(
                    onRemappableKey: { key, modifiers, isEditingText in
                        guard let trigger = benchInputConfig.resolveRemappableKey(
                            key,
                            modifiers: modifiers,
                            isTextFieldFocused: isCommandFieldFocused || isEditingText
                        ) else {
                            return false
                        }
                        handleHardwareTrigger(trigger)
                        return true
                    },
                    onEscape: { isEditingText in
                        if isCommandFieldFocused || isEditingText {
                            isCommandFieldFocused = false
                            NSApp.keyWindow?.makeFirstResponder(nil)
                            if pendingConfirmation != nil && manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                handleHardwareTrigger(.cancel)
                            }
                            return true
                        }
                        if pendingConfirmation != nil {
                            handleHardwareTrigger(.cancel)
                            return true
                        }
                        return false
                    }
                )
                .frame(width: 0, height: 0)
            )
            #endif
            .onChange(of: statusBanner) { _, newValue in
                if !newValue.isEmpty {
                    AccessibilityNotification.Announcement(newValue).post()
                }
                if let current = visualCue, !current.survives(statusChangeTo: newValue) {
                    visualCue = nil
                }
            }
            .onChange(of: feedback.lastCue) { _, cue in
                if let raised = BenchVisualCue.raised(by: cue, status: statusBanner) {
                    visualCue = raised
                }
            }
            .onChange(of: hapticsEnabled) { _, enabled in
                feedback.hapticsEnabled = enabled
            }
            .onChange(of: pendingConfirmation?.promptText) { _, newPrompt in
                if let newPrompt, !newPrompt.isEmpty, newPrompt != statusBanner {
                    AccessibilityNotification.Announcement(newPrompt).post()
                }
            }
            .onAppear {
                valuesTargetClientID = UserDefaults.standard.string(forKey: valuesTargetDefaultsKey).flatMap(UUID.init(uuidString:))
                #if os(iOS)
                UIApplication.shared.isIdleTimerDisabled = true
                if let pendingShortcut = PendingBenchShortcutStore.consume() {
                    Task { await handleUtterance(pendingShortcut) }
                }
                #endif
                bluetoothTrigger.activate { trigger in
                    handleHardwareTrigger(trigger)
                }
                gameControllerTrigger.activate { trigger in
                    handleHardwareTrigger(trigger)
                }
                appSession.activeBenchScanHandler = { raw in
                    Task { await handleBenchScannedPayload(raw) }
                }
                if let simEnv = ProcessInfo.processInfo.environment["CUPCAKE_UI_TEST_BLE_SIM_PAYLOAD"],
                   !simEnv.isEmpty {
                    let parts = simEnv.split(separator: "|", maxSplits: 1).map(String.init)
                    if parts.count == 2, let data = (parts[1] + "\r\n").data(using: .utf8) {
                        bleController.injectSimulatedPacket(
                            characteristicUUID: BenchBLEGATTUUIDs.nordicUARTTXChar,
                            data: data,
                            deviceName: parts[0]
                        )
                    }
                }
                syncWakeWordState()
                feedback.hapticsEnabled = hapticsEnabled
                startTimerMilestoneMonitor()
                #if os(iOS)
                appSession.watchBenchSync.pushSnapshot(
                    appSession: appSession,
                    activeSessionClientID: sessionClientID,
                    activeStepIndex: currentStepIndex
                )
                #endif
            }
            #if os(iOS)
            .onChange(of: currentStepIndex) { _, newIndex in
                appSession.watchBenchSync.pushSnapshot(
                    appSession: appSession,
                    activeSessionClientID: sessionClientID,
                    activeStepIndex: newIndex
                )
            }
            #endif
            .onChange(of: wakeWordEnabled) { _, _ in
                syncWakeWordState(restartIfNeeded: true)
            }
            .onChange(of: wakeWordPhrase) { _, _ in
                syncWakeWordState(restartIfNeeded: true)
            }
            .onChange(of: wakeWordSensitivityRaw) { _, _ in
                syncWakeWordState(restartIfNeeded: true)
            }
            .onChange(of: speechEngine.isListening) { _, _ in
                syncWakeWordState()
            }
            .onChange(of: feedback.isSpeaking) { _, _ in
                syncWakeWordState()
            }
            .onChange(of: isShowingCamera) { _, _ in
                syncWakeWordState()
            }
            .onChange(of: isShowingAudioRecorder) { _, _ in
                syncWakeWordState()
            }
            .onChange(of: isShowingOCRCapture) { _, _ in
                syncWakeWordState()
            }
            .onChange(of: isShowingScanStand) { _, _ in
                syncWakeWordState()
            }
            .onDisappear {
                timerMilestoneTask?.cancel()
                timerMilestoneTask = nil
                timerMilestoneTracker.reset()
                resumeWakeWordTask?.cancel()
                resumeWakeWordTask = nil
                wakeWordEngine.stop()
                speechEngine.stopListening(deliverPartial: false)
                feedback.stopSpeaking()
                bluetoothTrigger.deactivate()
                gameControllerTrigger.deactivate()
                nfcService.cancelSession()
                bleController.disconnect()
                appSession.activeBenchScanHandler = nil
                #if os(iOS)
                UIApplication.shared.isIdleTimerDisabled = false
                #endif
            }
            .modifier(BenchModeInterruptionModifier(appSession: appSession, dismiss: dismiss))
            #if os(iOS)
            .fullScreenCover(isPresented: $isShowingCamera) {
                CameraPhotoCaptureView(
                    onCapture: { data in
                        isShowingCamera = false
                        if let step = currentStep {
                            onTakePhoto(step, data)
                            statusBanner = "Photo saved."
                            recordAudit(transcript: "Take photo", summary: "Saved photo to step \(currentStepIndex + 1).")
                            feedback.playEarcon(.captured, verbosity: verbosity)
                            feedback.speak("Photo saved.", verbosity: verbosity)
                        }
                    },
                    onCancel: {
                        isShowingCamera = false
                    }
                )
                .ignoresSafeArea()
            }
            #endif
            .sheet(isPresented: $isShowingAudioRecorder) {
                if let step = currentStep {
                    RecordMediaAnnotationSheet(
                        initialMode: .audio,
                        onSaveLocally: { _, url, transcription, language, translation in
                            _ = try await onSaveAudio(step, url, transcription, language, translation)
                        },
                        onSaved: {
                            isShowingAudioRecorder = false
                            recordAudit(transcript: "Record audio", summary: "Saved audio note to step \(currentStepIndex + 1).")
                            feedback.playEarcon(.captured, verbosity: verbosity)
                        },
                        contextualVocabulary: protocolVocabulary(),
                        onSaveToQueue: { _, url, snapshot, translate, duration in
                            let clientID = try await onSaveAudio(step, url, nil, nil, nil)
                            try await OnDeviceTranscriptionQueue.shared.enqueue(
                                annotationClientID: clientID,
                                audioURL: url,
                                snapshot: snapshot,
                                translateToEnglish: translate,
                                clipDurationSeconds: duration,
                                session: appSession
                            )
                        }
                    )
                }
            }
            .sheet(isPresented: $isShowingOCRCapture) {
                BenchOCRCaptureView(
                    initialMode: ocrCaptureMode,
                    initialPreset: ocrCapturePreset,
                    onSpeak: { text in
                        feedback.speak(text, verbosity: verbosity, announceWhenScreenReaderActive: true)
                    },
                    onSaveStatic: { noteText, proofJPEG, _ in
                        await saveOCRStaticResult(noteText: noteText, proofJPEG: proofJPEG)
                    },
                    onSaveStream: { videoURL, vtt in
                        await saveOCRStreamResult(videoURL: videoURL, vtt: vtt)
                    }
                )
            }
            .sheet(isPresented: $isShowingScanStand) {
                ContinuousScanStandSheet(
                    title: "Bench Scan Stand",
                    statusText: statusBanner,
                    unmatchedBarcode: unmatchedScanStandBarcode,
                    onScan: { payload in
                        Task { await handleBenchScannedPayload(payload) }
                    },
                    onRegisterNewReagent: allStorageObjects.first != nil ? { code in
                        isShowingScanStand = false
                        unmatchedScanStandBarcode = nil
                        registerReagentBarcodeTarget = code
                    } : nil,
                    onBindExistingReagent: { code in
                        isShowingScanStand = false
                        unmatchedScanStandBarcode = nil
                        bindBarcodeTarget = code
                    },
                    bannerContent: {
                        if let pending = pendingConfirmation {
                            confirmationBanner(pending)
                        }
                    }
                )
            }
            .sheet(isPresented: $isShowingBenchQRDeck) {
                QRLabelExportSheet.benchActionDeck()
            }
            .sheet(isPresented: $isShowingBLESensors) {
                BenchBLESensorSheet(
                    bleController: bleController,
                    onLogReadings: { readings in
                        await saveBLESnapshotReadings(readings, transcript: "BLE sensor")
                    },
                    onLogContinuousStream: { deviceName, readings in
                        await saveBLEContinuousLog(deviceName: deviceName, readings: readings)
                    }
                )
            }
            .sheet(isPresented: $isShowingSimulatedController) {
                TutorialSimulatedControllerSheet(
                    hasPendingConfirmation: pendingConfirmation != nil,
                    isFocusMode: isFocusMode,
                    onTrigger: { trigger in
                        appSession.reportSimulatedTutorialAction("external controller input")
                        handleHardwareTrigger(trigger)
                    }
                )
            }
            .sheet(
                isPresented: Binding(
                    get: { bindBarcodeTarget != nil },
                    set: { if !$0 { bindBarcodeTarget = nil } }
                )
            ) {
                if let code = bindBarcodeTarget {
                    BindBarcodeToReagentSheet(barcode: code) { bound in
                        bindBarcodeTarget = nil
                        let summary = "Bound barcode \(code) to \(bound.reagentName ?? "reagent")."
                        statusBanner = summary
                        feedback.playEarcon(.captured, verbosity: verbosity)
                        feedback.speak(summary, verbosity: verbosity)
                        recordAudit(transcript: "Bind barcode", summary: summary)
                    }
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { registerReagentBarcodeTarget != nil },
                    set: { if !$0 { registerReagentBarcodeTarget = nil } }
                )
            ) {
                if let code = registerReagentBarcodeTarget,
                   let firstStorage = allStorageObjects.sorted(by: { $0.objectName < $1.objectName }).first {
                    AddStoredReagentSheet(
                        storageObjectServerID: firstStorage.serverID,
                        storageObjectName: firstStorage.objectName,
                        initialBarcode: code
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func focusModeBenchBody(entry: (sectionTitle: String, step: CachedProtocolStep)) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                stepHeader(sectionTitle: entry.sectionTitle)
                visualCueBanner
                stepStageContent(entry: entry)
                if let pending = pendingConfirmation {
                    confirmationBanner(pending)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .clipped()
    }

    private var focusModeBottomControl: some View {
        let showsTypedFallback = isShowingFocusCommandField || speechEngine.lastError != nil
        return VStack(spacing: 8) {
            if showsTypedFallback {
                HStack(spacing: 8) {
                    TextField("Type a command (e.g. \"Start timer\", \"Check off step\")", text: $manualCommandText)
                        .accessibleInlineFieldStyle()
                        .focused($isCommandFieldFocused)
                        .accessibilityLabel("Focus Mode command")
                        .accessibilityIdentifier("benchFocusCommandTextField")
                        .onSubmit {
                            submitManualCommand()
                        }
                    Button {
                        submitManualCommand()
                    } label: {
                        Text("Run")
                            .frame(minWidth: minTapTarget, minHeight: minTapTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("benchFocusRunCommandButton")
                }
            }
            HStack(spacing: 10) {
                Button {
                    togglePushToTalk()
                } label: {
                    Label(
                        speechEngine.isListening ? "Stop Listening" : "Speak",
                        systemImage: speechEngine.isListening ? "stop.circle.fill" : "mic.fill"
                    )
                    .font(.headline)
                    .foregroundStyle(
                        speechEngine.isListening
                            ? ReadingComfortColors.alertForeground(for: colorScheme, increasedContrast: isHighContrast)
                            : ReadingComfortColors.primaryForeground(for: colorScheme, increasedContrast: isHighContrast)
                    )
                    .frame(maxWidth: 480, minHeight: primaryControlHeight)
                }
                .buttonStyle(.borderedProminent)
                .tint(
                    speechEngine.isListening
                        ? ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: isHighContrast)
                        : ReadingComfortColors.primaryFill(for: colorScheme, increasedContrast: isHighContrast)
                )
                .accessibilityIdentifier("benchFocusPushToTalkButton")

                Button {
                    isShowingFocusCommandField.toggle()
                    if !isShowingFocusCommandField {
                        isCommandFieldFocused = false
                    }
                } label: {
                    Image(systemName: showsTypedFallback ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.title3)
                        .frame(minWidth: minTapTarget, minHeight: primaryControlHeight)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(showsTypedFallback ? "Hide typed command" : "Type command")
                .accessibilityIdentifier("benchFocusToggleCommandFieldButton")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("benchFocusModeContainer")
    }

    @ViewBuilder
    private func compactBenchScrollBody(entry: (sectionTitle: String, step: CachedProtocolStep), isFocusMode: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                stepHeader(sectionTitle: entry.sectionTitle)
                visualCueBanner
                stepStageContent(entry: entry)
                if let pending = pendingConfirmation {
                    confirmationBanner(pending)
                }
                if !isFocusMode {
                    statusCard
                    recentNotesSection(for: entry.step)
                    commandAuditSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .clipped()
    }

    @ViewBuilder
    private func twoPaneBenchBody(entry: (sectionTitle: String, step: CachedProtocolStep)) -> some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    stepHeader(sectionTitle: entry.sectionTitle)
                    visualCueBanner
                    stepStageContent(entry: entry)
                    if let pending = pendingConfirmation {
                        confirmationBanner(pending)
                    }
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    statusCard
                    hotkeysCard
                    recentNotesSection(for: entry.step)
                    commandAuditSection
                }
                .padding(16)
            }
            .frame(width: 320)
            .background(.quaternary.opacity(0.18))
        }
    }

    private var hotkeysCard: some View {
        let timerKey = benchInputConfig.timerShortcutDisplay ?? "Off"
        let confirmKey = benchInputConfig.confirmShortcutDisplay.map { "\($0) / Esc" } ?? "Esc"
        let activeFunctionKeys = benchInputConfig.activeFunctionKeyBindings
        let leftArrowAction = benchInputConfig.action(for: .leftArrow)
        let rightArrowAction = benchInputConfig.action(for: .rightArrow)
        return VStack(alignment: .leading, spacing: 6) {
            Text("HOTKEYS")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            if leftArrowAction != .disabled || rightArrowAction != .disabled {
                hotkeyRow(keys: "← / →", action: "\(leftArrowAction.label) / \(rightArrowAction.label)")
            }
            hotkeyRow(keys: "PgUp / PgDn", action: "\(benchInputConfig.action(for: .pageUp).label) / \(benchInputConfig.action(for: .pageDown).label)")
            hotkeyRow(keys: "Space", action: "Start / Stop voice")
            hotkeyRow(keys: timerKey, action: "Start / Pause timer")
            hotkeyRow(keys: confirmKey, action: "Confirm / Cancel")
            if !activeFunctionKeys.isEmpty {
                Divider()
                    .padding(.vertical, 2)
                Text("FUNCTION KEYS")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(activeFunctionKeys, id: \.0.id) { functionKey, action in
                    hotkeyRow(keys: functionKey.label, action: action.label)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private func hotkeyRow(keys: String, action: String) -> some View {
        HStack {
            Text(keys)
                .font(.caption.monospaced().weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.background, in: RoundedRectangle(cornerRadius: 4))
            Spacer()
            Text(action)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func stepStageContent(entry: (sectionTitle: String, step: CachedProtocolStep)) -> some View {
        let reagents = stepReagents(for: entry.step)
        let renderedHTML = StepTemplateRenderer.render(stepDescription: entry.step.stepDescription, reagents: reagents)

        VStack(alignment: .leading, spacing: 8) {
            Text("INSTRUCTIONS")
                .font(.caption.weight(.bold))
                .foregroundStyle(secondaryLabelStyle)
                .accessibilityAddTraits(.isHeader)
            if renderedHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("No instructions provided")
                    .italic()
                    .foregroundStyle(secondaryLabelStyle)
            } else {
                HTMLText(html: renderedHTML, baseFontSize: usesTwoPaneLayout ? 20 : 19)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("benchStepInstructions")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurfaceColor, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorderColor, lineWidth: cardBorderWidth))

        if !reagents.isEmpty {
            let reagentRowHeight = AccessibleTapTargetMetrics.denseRowActionHeight(largerTargets: largerTapTargets)
            let checkedReagentCount = checklistStore.completedReagentCount(
                sessionClientID: sessionClientID,
                reagentClientIDs: reagents.map(\.stepReagent.clientID),
                contextKey: checklistContextKey
            )
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("REAGENTS REQUIRED")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isHighContrast ? Color.primary : Color.primary.opacity(0.78))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(checkedReagentCount)/\(reagents.count) checked")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(secondaryLabelStyle)
                }
                ForEach(reagents, id: \.stepReagent.clientID) { item in
                    let isChecked = checklistStore.isReagentCompleted(
                        sessionClientID: sessionClientID,
                        stepReagentClientID: item.stepReagent.clientID,
                        contextKey: checklistContextKey
                    )
                    Button {
                        let next = checklistStore.toggleReagent(
                            sessionClientID: sessionClientID,
                            stepReagentClientID: item.stepReagent.clientID,
                            contextKey: checklistContextKey
                        )
                        let msg = next ? "Marked \(item.reagent.name) done." : "Unchecked \(item.reagent.name)."
                        statusBanner = msg
                        feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundStyle(isChecked ? Color.accentColor : secondaryLabelStyle)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.reagent.name)
                                        .font(.body.weight(.semibold))
                                        .strikethrough(isChecked)
                                        .foregroundStyle(isChecked ? secondaryLabelStyle : .primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if isChecked {
                                        Text("Done")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(secondaryLabelStyle)
                                    }
                                }
                                Text("Quantity: \(StepTemplateRenderer.formatQuantity(item.stepReagent.quantity)) \(item.reagent.unit)")
                                    .font(.callout)
                                    .foregroundStyle(isHighContrast ? Color.primary : Color.primary.opacity(0.82))
                                    .fixedSize(horizontal: false, vertical: true)
                                if item.stepReagent.scalable {
                                    let scaled = item.stepReagent.quantity * item.stepReagent.scalableFactor
                                    Text("Scalable (factor \(StepTemplateRenderer.formatQuantity(item.stepReagent.scalableFactor))): \(StepTemplateRenderer.formatQuantity(scaled)) \(item.reagent.unit)")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: reagentRowHeight, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.reagent.name), \(StepTemplateRenderer.formatQuantity(item.stepReagent.quantity)) \(item.reagent.unit)")
                    .accessibilityValue(isChecked ? "Done" : "Not done")
                    .accessibilityIdentifier("benchReagentCheck_\(item.stepReagent.clientID.uuidString.lowercased())")
                    .accessibilityActions {
                        Button(isChecked ? "Mark not done" : "Mark done") {
                            checklistStore.setReagentCompleted(
                                !isChecked,
                                sessionClientID: sessionClientID,
                                stepReagentClientID: item.stepReagent.clientID,
                                contextKey: checklistContextKey
                            )
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHighContrast ? AnyShapeStyle(cardSurfaceColor) : AnyShapeStyle(.quaternary.opacity(0.5)), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isHighContrast ? cardBorderColor : .clear, lineWidth: cardBorderWidth))
        }

        if let stepDuration = entry.step.stepDuration, stepDuration > 0 {
            StepTimerView(
                sessionServerID: sessionServerID,
                sessionClientID: sessionClientID,
                step: entry.step,
                onTimeKeeperChanged: onRefreshTimeKeepers,
                onRequestReset: {
                    requestResetCurrentTimer(transcript: "Reset timer")
                }
            )
            .padding()
            .background(isHighContrast ? AnyShapeStyle(cardSurfaceColor) : AnyShapeStyle(.quaternary.opacity(0.5)), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isHighContrast ? cardBorderColor : .clear, lineWidth: cardBorderWidth))
        }
    }

    @ViewBuilder
    private func recentNotesSection(for step: CachedProtocolStep) -> some View {
        let stepNotes = annotations(for: step)
        if !stepNotes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("RECENT STEP NOTES")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(secondaryLabelStyle)
                    .accessibilityAddTraits(.isHeader)
                ForEach(stepNotes.prefix(3)) { note in
                    Text(!note.annotationText.isEmpty ? note.annotationText : (note.transcription ?? "[\(note.annotationType)]"))
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(cardSurfaceColor, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorderColor, lineWidth: cardBorderWidth))
                }
            }
        }
    }

    @ViewBuilder
    private var commandAuditSection: some View {
        if !auditLog.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("VOICE & COMMAND LOG")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(auditLog.prefix(5)) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\"\(item.transcript)\"")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(item.summary)
                            .font(.callout)
                            .foregroundStyle(item.isError ? .red : .primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var currentStepIsDone: Bool {
        currentStep.map {
            checklistStore.isStepCompleted(sessionClientID: sessionClientID, stepClientID: $0.clientID, contextKey: checklistContextKey)
        } ?? false
    }

    private var showsStepNavigationInHeader: Bool {
        usesTwoPaneLayout || isFocusMode
    }

    private func stepHeader(sectionTitle: String) -> some View {
        let completedSteps = checklistStore.completedStepCount(
            sessionClientID: sessionClientID,
            stepClientIDs: orderedSteps.map(\.step.clientID),
            contextKey: checklistContextKey
        )
        #if os(iOS)
        let stacksNavigation = dynamicTypeSize.isAccessibilitySize || !usesTwoPaneLayout
        #else
        let stacksNavigation = false
        #endif
        let layout: AnyLayout = stacksNavigation
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sectionTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(secondaryLabelStyle)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Step \(currentStepIndex + 1) of \(max(orderedSteps.count, 1))")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("benchStepCounter")
                    if completedSteps > 0 {
                        Text("\(completedSteps) of \(orderedSteps.count) steps done")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(secondaryLabelStyle)
                            .accessibilityIdentifier("benchChecklistProgress")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsStepNavigationInHeader {
                    stepNavigationButtons(expandsCheckOff: stacksNavigation)
                }
            }
        }
    }

    private func stepNavigationButtons(expandsCheckOff: Bool) -> some View {
        let currentIsDone = currentStepIsDone
        return HStack(spacing: 12) {
            Button {
                toggleCurrentStepCompleted(explicit: nil, transcript: "Step checklist")
            } label: {
                Label(
                    currentIsDone ? "Done" : "Check Off",
                    systemImage: currentIsDone ? "checkmark.circle.fill" : "circle"
                )
                .lineLimit(1)
                .fixedSize()
                .frame(maxWidth: expandsCheckOff ? .infinity : nil, minHeight: stepButtonSize)
            }
            .buttonStyle(.bordered)
            .tint(currentIsDone ? ReadingComfortColors.primaryFill(for: colorScheme, increasedContrast: isHighContrast) : nil)
            .accessibilityLabel("Step \(currentStepIndex + 1) checklist")
            .accessibilityValue(currentIsDone ? "Done" : "Not done")
            .accessibilityIdentifier("benchStepCompleteToggle")
            .accessibilityActions {
                Button(currentIsDone ? "Mark step not done" : "Mark step done") {
                    toggleCurrentStepCompleted(explicit: !currentIsDone, transcript: "Step checklist")
                }
            }

            Button {
                goToPreviousStep()
            } label: {
                Label("Previous", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
                    .frame(width: stepButtonSize, height: stepButtonSize)
            }
            .buttonStyle(.bordered)
            .disabled(currentStepIndex <= 0)
            .accessibilityIdentifier("benchPreviousStepButton")

            Button {
                goToNextStep()
            } label: {
                Label("Next", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
                    .frame(width: stepButtonSize, height: stepButtonSize)
            }
            .buttonStyle(.bordered)
            .disabled(currentStepIndex >= orderedSteps.count - 1)
            .tutorialAnchor("bench.nextStep", setAccessibilityIdentifier: false)
            .accessibilityIdentifier("benchNextStepButton")
        }
        .fixedSize(horizontal: !expandsCheckOff, vertical: false)
    }

    private func confirmationBanner(_ pending: PendingBenchMutation) -> some View {
        let confirmDisabled: Bool = {
            if case .slmBatch(let batch) = pending {
                return batch.items.allSatisfy { !$0.isIncluded }
            }
            return false
        }()

        return VStack(alignment: .leading, spacing: 12) {
            if case .slmBatch(let batch) = pending {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Experimental · \(batch.engineLabel)")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.tint.opacity(0.16), in: Capsule())
                        .foregroundStyle(.tint)
                    Text(pending.promptText)
                        .font(.headline)
                }

                Text("\"\(batch.transcript)\"")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(batch.items) { item in
                        Button {
                            toggleSLMProposalItem(id: item.id)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: item.isIncluded ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(item.isIncluded ? Color.accentColor : Color.secondary)
                                    .font(.body)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.callout.weight(.semibold))
                                        .foregroundStyle(item.isIncluded ? .primary : .secondary)
                                    if !item.detail.isEmpty {
                                        Text(item.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: minTapTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(item.isIncluded ? "Selected" : "Not selected")
                        .accessibilityAddTraits(item.isIncluded ? .isSelected : [])
                        .accessibilityIdentifier("benchSLMItem_\(item.id.uuidString)")
                    }
                }

                if !batch.unresolvedWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(batch.unresolvedWarnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                }
            } else {
                Text(pending.promptText)
                    .font(.headline)
            }

            HStack(spacing: 12) {
                Button {
                    Task { await commitPendingConfirmation() }
                } label: {
                    Label("Confirm", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(ReadingComfortColors.successForeground(for: colorScheme, increasedContrast: isHighContrast))
                        .frame(maxWidth: .infinity, minHeight: minTapTarget)
                }
                .buttonStyle(.borderedProminent)
                .tint(ReadingComfortColors.successFill(for: colorScheme, increasedContrast: isHighContrast))
                .disabled(confirmDisabled)
                .accessibilityIdentifier("benchConfirmButton")

                Button(role: .destructive) {
                    cancelPendingConfirmation()
                } label: {
                    Label("Cancel", systemImage: "xmark.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: minTapTarget)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("benchCancelButton")
            }
        }
        .padding()
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if differentiateWithoutColor {
                    Image(systemName: speechEngine.isListening ? "mic.fill" : (wakeWordEngine.isArmed ? "waveform" : "checkmark.circle.fill"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isHighContrast ? Color.primary : (speechEngine.isListening ? Color.red : (wakeWordEngine.isArmed ? Color.teal : Color.green)))
                        .accessibilityHidden(true)
                } else {
                    Circle()
                        .fill(speechEngine.isListening ? Color.red : (wakeWordEngine.isArmed ? Color.teal : Color.green))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                }
                Text(speechEngine.isListening ? "Listening…" : statusBanner)
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("benchStatusBanner")
            }
            if isProcessingSLM {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Parsing multi-entity narration on-device…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let bleName = bleController.connectionState.connectedDeviceName {
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.caption)
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("BLE · \(bleName)")
                            .font(.caption.weight(.semibold))
                        if !bleController.latestReadings.isEmpty {
                            Text(bleController.latestReadings.map(\.formattedValue).joined(separator: ", "))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if !bleController.latestReadings.isEmpty {
                        Button("Log") {
                            let snapshot = bleController.latestReadings
                            Task { await saveBLESnapshotReadings(snapshot, transcript: "Log sensor reading") }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(largerTapTargets ? .large : .regular)
                        .accessibleTapTarget()
                        .accessibilityIdentifier("benchQuickLogBLEButton")
                    }
                }
                .padding(.top, 2)
            }
            if wakeWordEnabled {
                HStack(spacing: 6) {
                    Image(systemName: wakeWordEngine.isArmed ? "waveform" : "waveform.slash")
                        .font(.caption)
                        .foregroundStyle(wakeWordEngine.isArmed ? .teal : .secondary)
                    Text(
                        wakeWordEngine.isArmed
                            ? "Wake word armed: say \"\(wakeWordPhrase)\""
                            : (BenchWakeWordModelStore.isDownloaded() ? "Wake word paused while busy" : "Wake-word model not downloaded")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("benchWakeWordStatusLabel")
                }
            }
            if speechEngine.isListening {
                ProgressView(value: Double(speechEngine.audioLevel), total: 1.0)
                    .tint(.red)
                if !speechEngine.partialTranscript.isEmpty {
                    Text(speechEngine.partialTranscript)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
            if let speechError = speechEngine.lastError {
                Text(speechError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let wakeError = wakeWordEngine.lastError {
                Text(wakeError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHighContrast ? AnyShapeStyle(cardSurfaceColor) : AnyShapeStyle(.quaternary.opacity(0.4)), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isHighContrast ? cardBorderColor : .clear, lineWidth: cardBorderWidth))
    }

    @ViewBuilder
    private var visualCueBanner: some View {
        if let cue = visualCue {
            let kind = cue.kind
            let style = visualCueStyle(for: kind)
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: style.icon)
                        .font(.body.weight(.bold))
                        .foregroundStyle(style.foreground)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(style.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(style.foreground)
                        Text(cue.message)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(style.foreground)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                if cue.isDismissible {
                    Button {
                        visualCue = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(style.foreground)
                            .frame(minWidth: minTapTarget, minHeight: minTapTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss alert banner")
                    .accessibilityIdentifier("benchDismissVisualCueButton")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(style.border, lineWidth: 1.5)
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("benchVisualCueBanner_\(kind.rawValue)")
        }
    }

    private func visualCueStyle(for kind: BenchEarconKind) -> (title: String, icon: String, background: Color, foreground: Color, border: Color) {
        switch kind {
        case .timerDone:
            return (
                "TIMER COMPLETE",
                "alarm.fill",
                Color(red: 0.0, green: 0.294, blue: 0.604),
                .white,
                Color(red: 0.0, green: 0.20, blue: 0.45)
            )
        case .captured:
            return (
                "CAPTURED",
                "checkmark.circle.fill",
                Color(red: 0.106, green: 0.369, blue: 0.125),
                .white,
                Color(red: 0.07, green: 0.27, blue: 0.09)
            )
        case .confirmNeeded:
            return (
                "CONFIRMATION NEEDED",
                "exclamationmark.triangle.fill",
                Color(red: 1.0, green: 0.953, blue: 0.804),
                Color(red: 0.29, green: 0.196, blue: 0.0),
                Color(red: 0.541, green: 0.353, blue: 0.0)
            )
        case .timerWarning:
            return (
                "TIMER",
                "timer",
                Color(red: 0.0, green: 0.294, blue: 0.604),
                .white,
                Color(red: 0.0, green: 0.20, blue: 0.45)
            )
        case .error:
            return (
                "ERROR",
                "xmark.octagon.fill",
                Color(red: 0.718, green: 0.11, blue: 0.11),
                .white,
                Color(red: 0.50, green: 0.07, blue: 0.07)
            )
        case .listening:
            return (
                "LISTENING",
                "mic.fill",
                Color(red: 0.718, green: 0.11, blue: 0.11),
                .white,
                Color(red: 0.50, green: 0.07, blue: 0.07)
            )
        }
    }

    private func startTimerMilestoneMonitor() {
        timerMilestoneTask?.cancel()
        timerMilestoneTask = Task { @MainActor in
            while !Task.isCancelled {
                evaluateRunningTimerMilestones()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func evaluateRunningTimerMilestones() {
        let now = Date()
        let runningSnapshots: [BenchRunningTimerSnapshot] = allTimeKeepers.compactMap { tk in
            guard tk.sessionClientID == sessionClientID,
                  tk.started,
                  let startTimeString = tk.startTime else { return nil }
            let startDate = Date.parsedISO8601(startTimeString)
            let elapsed = Int(now.timeIntervalSince(startDate))
            let remaining = max(0, tk.currentDuration - elapsed)
            let stepIndex = tk.stepClientID.flatMap { stepID in
                orderedSteps.firstIndex(where: { $0.step.clientID == stepID })
            }
            let stepLabel = stepIndex.map { "Step \($0 + 1)" } ?? "active step"
            return BenchRunningTimerSnapshot(
                id: tk.clientID.uuidString,
                stepLabel: stepLabel,
                runSignature: "\(startTimeString)#\(tk.currentDuration)",
                totalDurationSeconds: tk.currentDuration,
                remainingSeconds: remaining
            )
        }
        let events = timerMilestoneTracker.evaluate(runningTimers: runningSnapshots)
        for event in events {
            statusBanner = event.message
            feedback.playEarcon(event.earconKind, verbosity: verbosity)
            feedback.speak(event.message, verbosity: verbosity)
            recordAudit(transcript: "Timer milestone", summary: event.message)
        }
    }

    private var bottomControls: some View {
        Group {
            if usesTwoPaneLayout {
                HStack(spacing: 10) {
                    TextField("Type a command (e.g. \"Start timer\", \"Note: lysed on ice\")", text: $manualCommandText)
                        .accessibleInlineFieldStyle()
                        .focused($isCommandFieldFocused)
                        .tutorialAnchor("bench.commandField", setAccessibilityIdentifier: false)
                        .accessibilityLabel("Command")
                        .accessibilityHint("Examples: Start timer, Note: lysed on ice")
                        .accessibilityIdentifier("benchCommandTextField")
                        .onSubmit {
                            submitManualCommand()
                        }
                    Button("Run") {
                        submitManualCommand()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(largerTapTargets ? .large : .regular)
                    .disabled(manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("benchRunCommandButton")

                    Button {
                        togglePushToTalk()
                    } label: {
                        Label(
                            speechEngine.isListening ? "Stop Listening" : "Speak (Space)",
                            systemImage: speechEngine.isListening ? "stop.circle.fill" : "mic.fill"
                        )
                        .foregroundStyle(
                            speechEngine.isListening
                                ? ReadingComfortColors.alertForeground(for: colorScheme, increasedContrast: isHighContrast)
                                : ReadingComfortColors.primaryForeground(for: colorScheme, increasedContrast: isHighContrast)
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(largerTapTargets ? .large : .regular)
                    .tint(
                        speechEngine.isListening
                            ? ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: isHighContrast)
                            : ReadingComfortColors.primaryFill(for: colorScheme, increasedContrast: isHighContrast)
                    )
                    .accessibilityIdentifier("benchPushToTalkButton")

                    Button {
                        ocrCaptureMode = .staticDisplay
                        ocrCapturePreset = .general
                        isShowingOCRCapture = true
                    } label: {
                        Label("OCR", systemImage: "text.viewfinder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(largerTapTargets ? .large : .regular)
                    .accessibilityIdentifier("benchOCRButton")

                    Button {
                        unmatchedScanStandBarcode = nil
                        isShowingScanStand = true
                    } label: {
                        Label("Scan Stand", systemImage: "qrcode.viewfinder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(largerTapTargets ? .large : .regular)
                    .accessibilityIdentifier("benchScanStandButton")

                    #if os(iOS)
                    if CameraPhotoCaptureAvailability.isAvailable || appSession.isTutorialNotebook {
                        Button {
                            triggerPhotoCapture(transcript: "Take photo")
                        } label: {
                            Image(systemName: "camera.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(largerTapTargets ? .large : .regular)
                        .accessibilityLabel("Take photo")
                        .accessibilityIdentifier("benchCameraButton")
                    }
                    #else
                    if appSession.isTutorialNotebook {
                        Button {
                            triggerPhotoCapture(transcript: "Take photo")
                        } label: {
                            Image(systemName: "camera.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(largerTapTargets ? .large : .regular)
                        .accessibilityLabel("Take photo")
                        .accessibilityIdentifier("benchCameraButton")
                    }
                    #endif
                }
                .padding(12)
                .background(.bar)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        #if os(iOS)
                        TextField("Command", text: $manualCommandText)
                            .accessibleInlineFieldStyle()
                            .focused($isCommandFieldFocused)
                            .tutorialAnchor("bench.commandField", setAccessibilityIdentifier: false)
                            .accessibilityLabel("Command")
                            .accessibilityHint("Examples: Start timer, Note: lysed on ice")
                            .accessibilityIdentifier("benchCommandTextField")
                            .onSubmit {
                                submitManualCommand()
                            }
                        #else
                        TextField("Type a command (e.g. \"Start timer\", \"Note: lysed on ice\")", text: $manualCommandText)
                            .accessibleInlineFieldStyle()
                            .focused($isCommandFieldFocused)
                            .tutorialAnchor("bench.commandField", setAccessibilityIdentifier: false)
                            .accessibilityLabel("Command")
                            .accessibilityHint("Examples: Start timer, Note: lysed on ice")
                            .accessibilityIdentifier("benchCommandTextField")
                            .onSubmit {
                                submitManualCommand()
                            }
                        #endif
                        Button {
                            submitManualCommand()
                        } label: {
                            Text("Run")
                                .frame(minWidth: largerTapTargets ? minTapTarget : nil, minHeight: largerTapTargets ? minTapTarget : nil)
                        }
                        .buttonStyle(.bordered)
                        .disabled(manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("benchRunCommandButton")
                    }
                    #if os(iOS)
                    Text("Examples: \"Start timer\", \"Note: lysed on ice\"")
                        .font(.caption)
                        .foregroundStyle(Color(uiColor: .label))
                        .fixedSize(horizontal: false, vertical: true)
                    #endif

                    if currentEntry != nil && !showsStepNavigationInHeader {
                        stepNavigationButtons(expandsCheckOff: true)
                    }

                    HStack(spacing: 10) {
                        Button {
                            togglePushToTalk()
                        } label: {
                            Label(
                                speechEngine.isListening ? "Stop Listening" : "Tap to Speak Command",
                                systemImage: speechEngine.isListening ? "stop.circle.fill" : "mic.fill"
                            )
                            .labelStyle(.iconOnly)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(
                                speechEngine.isListening
                                    ? ReadingComfortColors.alertForeground(for: colorScheme, increasedContrast: isHighContrast)
                                    : ReadingComfortColors.primaryForeground(for: colorScheme, increasedContrast: isHighContrast)
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: primaryControlHeight)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(
                            speechEngine.isListening
                                ? ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: isHighContrast)
                                : ReadingComfortColors.primaryFill(for: colorScheme, increasedContrast: isHighContrast)
                        )
                        .accessibilityIdentifier("benchPushToTalkButton")

                        Button {
                            ocrCaptureMode = .staticDisplay
                            ocrCapturePreset = .general
                            isShowingOCRCapture = true
                        } label: {
                            Image(systemName: "text.viewfinder")
                                .font(.title2)
                                .frame(width: primaryControlHeight, height: primaryControlHeight)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Instrument Display OCR")
                        .accessibilityIdentifier("benchOCRButton")

                        Button {
                            unmatchedScanStandBarcode = nil
                            isShowingScanStand = true
                        } label: {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.title2)
                                .frame(width: primaryControlHeight, height: primaryControlHeight)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Continuous Scan Stand")
                        .accessibilityIdentifier("benchScanStandButton")

                        #if os(iOS)
                        if CameraPhotoCaptureAvailability.isAvailable || appSession.isTutorialNotebook {
                            Button {
                                triggerPhotoCapture(transcript: "Take photo")
                            } label: {
                                Image(systemName: "camera.fill")
                                    .font(.title2)
                                    .frame(width: primaryControlHeight, height: primaryControlHeight)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Take photo")
                            .accessibilityIdentifier("benchCameraButton")
                        }
                        #else
                        if appSession.isTutorialNotebook {
                            Button {
                                triggerPhotoCapture(transcript: "Take photo")
                            } label: {
                                Image(systemName: "camera.fill")
                                    .font(.title2)
                                    .frame(width: primaryControlHeight, height: primaryControlHeight)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Take photo")
                            .accessibilityIdentifier("benchCameraButton")
                        }
                        #endif
                    }
                }
                .padding()
                #if os(iOS)
                .background(Color(uiColor: .systemBackground))
                #else
                .background(Color(nsColor: .windowBackgroundColor))
                #endif
            }
        }
    }

    private func submitManualCommand() {
        let trimmed = manualCommandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manualCommandText = ""
        isCommandFieldFocused = false
        Task { await handleUtterance(trimmed) }
    }

    private func togglePushToTalk() {
        if speechEngine.isListening {
            speechEngine.stopListening(deliverPartial: true)
        } else {
            resumeWakeWordTask?.cancel()
            wakeWordEngine.pause()
            feedback.stopSpeaking()
            feedback.playEarcon(.listening, verbosity: verbosity)
            Task {
                await speechEngine.startListening(
                    localeIdentifier: spokenLanguageCode,
                    vocabulary: contextualVocabulary()
                ) { transcript in
                    Task { @MainActor in
                        await handleUtterance(transcript)
                    }
                }
            }
        }
    }

    private func handleWakeWordTriggered(_ keyword: String) {
        resumeWakeWordTask?.cancel()
        statusBanner = "Heard \"\(keyword)\". Listening…"
        if !speechEngine.isListening {
            togglePushToTalk()
        }
    }

    private func syncWakeWordState(restartIfNeeded: Bool = false) {
        resumeWakeWordTask?.cancel()
        resumeWakeWordTask = nil

        guard wakeWordEnabled,
              BenchWakeWordModelStore.isDownloaded(),
              !isShowingCamera,
              !isShowingAudioRecorder,
              !isShowingOCRCapture,
              !isShowingScanStand else {
            wakeWordEngine.stop()
            return
        }

        if speechEngine.isListening || feedback.isSpeaking {
            wakeWordEngine.pause()
            return
        }

        if restartIfNeeded {
            wakeWordEngine.stop()
        }

        if wakeWordEngine.isPaused {
            resumeWakeWordTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled,
                      wakeWordEnabled,
                      !speechEngine.isListening,
                      !feedback.isSpeaking,
                      !isShowingCamera,
                      !isShowingAudioRecorder,
                      !isShowingOCRCapture,
                      !isShowingScanStand else { return }
                wakeWordEngine.resume()
            }
        } else if !wakeWordEngine.isArmed {
            let phrase = wakeWordPhrase
            let sensitivity = wakeWordSensitivity
            resumeWakeWordTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled,
                      wakeWordEnabled,
                      !speechEngine.isListening,
                      !feedback.isSpeaking,
                      !isShowingCamera,
                      !isShowingAudioRecorder,
                      !isShowingOCRCapture,
                      !isShowingScanStand else { return }
                await wakeWordEngine.start(phrase: phrase, sensitivity: sensitivity) { keyword in
                    handleWakeWordTriggered(keyword)
                }
            }
        }
    }

    private func handleHardwareTrigger(_ trigger: BenchCommandTrigger) {
        switch trigger {
        case .pushToTalkToggle:
            togglePushToTalk()
        case .pushToTalkStart:
            if !speechEngine.isListening { togglePushToTalk() }
        case .pushToTalkStop:
            if speechEngine.isListening { speechEngine.stopListening(deliverPartial: true) }
        case .nextStep:
            goToNextStep()
        case .previousStep:
            goToPreviousStep()
        case .toggleTimer:
            Task { await toggleCurrentStepTimer() }
        case .takePhoto:
            triggerPhotoCapture(transcript: "Take photo")
        case .logBLEReading:
            let snapshot = bleController.latestReadings
            if !snapshot.isEmpty {
                Task { await saveBLESnapshotReadings(snapshot, transcript: "Log sensor reading") }
            } else {
                statusBanner = "No BLE sensor reading available to log"
                feedback.playEarcon(.error, verbosity: verbosity)
            }
        case .captureOCR:
            ocrCaptureMode = .staticDisplay
            ocrCapturePreset = .general
            isShowingOCRCapture = true
        case .toggleStepComplete:
            toggleCurrentStepCompleted(explicit: nil, transcript: "External controller")
        case .markReagentDone:
            markStepReagentDone(query: nil, transcript: "External controller")
        case .toggleFocusMode:
            setFocusMode(!isFocusMode, transcript: "External controller")
        case .confirm:
            Task { await commitPendingConfirmation() }
        case .cancel:
            cancelPendingConfirmation()
        }
    }

    private var isBenchPresentationActive: Bool {
        isShowingCamera
            || isShowingAudioRecorder
            || isShowingOCRCapture
            || isShowingScanStand
            || isShowingBenchQRDeck
            || isShowingBLESensors
            || isShowingSimulatedController
            || bindBarcodeTarget != nil
            || registerReagentBarcodeTarget != nil
            || isShowingTutorialExitConfirm
            || appSession.pendingBenchModeInterruption != nil
    }

    private func protocolVocabulary() -> [String] {
        let step = currentStep
        let automatic = ProtocolTranscriptionContext.vocabulary(
            protocols: protocols,
            stepReagents: allStepReagents,
            reagents: allReagents,
            currentStep: step,
            currentStepText: step.map {
                StepTemplateRenderer.renderPlainText(stepDescription: $0.stepDescription, reagents: stepReagents(for: $0))
            }
        )
        return DictationTerms.vocabulary(in: modelContext, protocols: protocols, session: benchSession, automatic: automatic)
    }

    private var benchSession: CachedSession? {
        let id = sessionClientID
        return try? modelContext.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == id })).first
    }

    private func contextualVocabulary() -> [String] {
        let protocolTerms = protocolVocabulary()
        let storedNames = availableStoredReagents.compactMap(\.reagentName)
        let favDisplay = allFavourites.compactMap { $0.displayValue ?? $0.value }
        return BenchContextualVocabulary.build(
            protocolTerms: protocolTerms,
            storedReagentNames: storedNames,
            favouriteDisplayNames: favDisplay
        )
    }

    private func handleUtterance(_ transcript: String) async {
        let command = BenchCommandParser.parse(transcript)
        switch command {
        case .confirm:
            await commitPendingConfirmation()
            return
        case .cancel:
            cancelPendingConfirmation()
            return
        case .undoLast:
            await undoLastAction(transcript: transcript)
            return
        default:
            break
        }

        if benchSLMEnabled && BenchSLMNarrationExtractor.looksLikeCompoundNarration(transcript) {
            await handleSLMNarration(transcript)
            return
        }

        switch command {
        case .confirm, .cancel, .undoLast:
            break
        case .nextStep:
            goToNextStep()
            recordAudit(transcript: transcript, summary: "Moved to step \(currentStepIndex + 1).")
        case .previousStep:
            goToPreviousStep()
            recordAudit(transcript: transcript, summary: "Moved to step \(currentStepIndex + 1).")
        case .goToStep(let number):
            if number >= 1, number <= orderedSteps.count {
                currentStepIndex = number - 1
                statusBanner = "Step \(number) of \(orderedSteps.count)"
                feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
                feedback.speak("Step \(number).", verbosity: verbosity)
                recordAudit(transcript: transcript, summary: "Jumped to step \(number).")
            } else {
                reportError("Step \(number) is out of range.", transcript: transcript)
            }
        case .readStep:
            if let step = currentStep {
                let text = plainStepText(for: step)
                statusBanner = "Reading step \(currentStepIndex + 1)"
                feedback.speak(text, verbosity: verbosity, announceWhenScreenReaderActive: true)
                recordAudit(transcript: transcript, summary: "Read step \(currentStepIndex + 1).")
            }
        case .readReagents:
            if let step = currentStep {
                let list = stepReagents(for: step)
                let summary = list.isEmpty
                    ? "No reagents attached to this step."
                    : list.map { "\($0.stepReagent.quantity.formatted()) \($0.reagent.unit) \($0.reagent.name)" }.joined(separator: ", ")
                statusBanner = summary
                feedback.speak(summary, verbosity: verbosity)
                recordAudit(transcript: transcript, summary: summary)
            }
        case .startTimer:
            await mutateCurrentTimer(action: .start, transcript: transcript)
        case .stopTimer:
            await mutateCurrentTimer(action: .stop, transcript: transcript)
        case .resetTimer:
            requestResetCurrentTimer(transcript: transcript)
        case .toggleStepComplete(let completed):
            toggleCurrentStepCompleted(explicit: completed, transcript: transcript)
        case .markReagentDone(let query):
            markStepReagentDone(query: query, transcript: transcript)
        case .toggleFocusMode(let enabled):
            setFocusMode(enabled ?? !isFocusMode, transcript: transcript)
        case .addNote(let text):
            await saveLocalNote(text: text, transcript: transcript)
        case .addVariation(let text):
            guard let step = currentStep else { return }
            let mutation = PendingBenchMutation.addVariation(stepClientID: step.clientID, text: text, transcript: transcript)
            pendingConfirmation = mutation
            statusBanner = mutation.promptText
            feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
            feedback.speak(mutation.promptText, verbosity: verbosity)
        case .takePhoto:
            triggerPhotoCapture(transcript: transcript)
        case .recordAudio:
            isShowingAudioRecorder = true
            feedback.playEarcon(.captured, verbosity: verbosity)
        case .readDisplay(let kind):
            ocrCaptureMode = .staticDisplay
            ocrCapturePreset = BenchOCRInstrumentPreset.fromQuery(kind)
            isShowingOCRCapture = true
            statusBanner = "Instrument OCR ready (\(ocrCapturePreset.title))"
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Instrument display reader ready.", verbosity: verbosity)
            recordAudit(transcript: transcript, summary: "Opened OCR reader (\(ocrCapturePreset.title)).")
        case .openOCRStream(let kind):
            ocrCaptureMode = .continuousStream
            ocrCapturePreset = BenchOCRInstrumentPreset.fromQuery(kind)
            isShowingOCRCapture = true
            statusBanner = "OCR stream ready (\(ocrCapturePreset.title))"
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Continuous display OCR ready.", verbosity: verbosity)
            recordAudit(transcript: transcript, summary: "Opened OCR stream (\(ocrCapturePreset.title)).")
        case .connectSensor:
            isShowingBLESensors = true
            statusBanner = "BLE lab sensors ready"
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Bluetooth lab sensors ready.", verbosity: verbosity)
            recordAudit(transcript: transcript, summary: "Opened BLE lab sensors.")
        case .logSensorReading:
            if !bleController.latestReadings.isEmpty {
                await saveBLESnapshotReadings(bleController.latestReadings, transcript: transcript)
            } else {
                isShowingBLESensors = true
                reportError("No active BLE sensor reading. Connect a sensor first.", transcript: transcript)
            }
        case .deductReagent(let quantity, let unit, let reagentQuery):
            let candidates = availableStoredReagents.compactMap { item -> BenchReagentCandidate? in
                guard let name = item.reagentName, !name.isEmpty else { return nil }
                return BenchReagentCandidate(
                    clientID: item.clientID,
                    name: name,
                    molecularWeight: item.molecularWeight,
                    currentQuantity: item.currentQuantity,
                    unit: item.reagentUnit ?? unit
                )
            }
            guard let match = BenchEntityResolver.bestReagentMatch(query: reagentQuery, candidates: candidates) else {
                reportError("No cached reagent matched \"\(reagentQuery)\".", transcript: transcript)
                return
            }
            guard let stock = stockAmount(quantity, unit: unit, storedReagentClientID: match.clientID) else {
                reportError("\(match.name) is stocked in \(stockUnitLabel(match.clientID)), so \(quantity.formatted()) \(unit) can't be reserved.", transcript: transcript)
                return
            }
            let mutation = PendingBenchMutation.deductReagent(
                storedReagentClientID: match.clientID,
                reagentName: match.name,
                quantity: stock.quantity,
                unit: stock.unit,
                spoken: "\(quantity.formatted()) \(unit)",
                stepClientID: currentStep?.clientID,
                transcript: transcript
            )
            pendingConfirmation = mutation
            statusBanner = mutation.promptText
            feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
            feedback.speak(mutation.promptText, verbosity: verbosity)
        case .setMetadata(let columnQuery, let valueQuery):
            guard let matchedCol = resolveBenchColumn(columnQuery) else {
                reportError("Say which value to record.", transcript: transcript)
                return
            }
            let favCandidates = allFavourites
                .filter { !$0.pendingDeletion }
                .map { BenchFavouriteCandidate(columnName: $0.name, value: $0.value ?? "", displayValue: $0.displayValue) }
            let ontologyOptions = await ontologyCandidates(forColumnName: matchedCol.name, explicitType: matchedCol.ontologyType, query: valueQuery)
            let resolved = BenchEntityResolver.resolveMetadataValue(
                query: valueQuery,
                columnName: matchedCol.name,
                favourites: favCandidates,
                ontologyCandidates: ontologyOptions
            )
            let mutation = PendingBenchMutation.setMetadata(
                columnName: matchedCol.name,
                value: resolved.value,
                sourceLabel: resolved.sourceLabel,
                isNewColumn: matchedCol.isNew,
                transcript: transcript
            )
            pendingConfirmation = mutation
            statusBanner = mutation.promptText
            feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
            feedback.speak(mutation.promptText, verbosity: verbosity)
        case .calculateMolarity(let concentration, let concentrationUnit, let volume, let volumeUnit, let reagentQuery):
            let candidates = availableStoredReagents.compactMap { item -> BenchReagentCandidate? in
                guard let name = item.reagentName, !name.isEmpty else { return nil }
                return BenchReagentCandidate(clientID: item.clientID, name: name, molecularWeight: item.molecularWeight)
            }
            let matchedReagent = BenchEntityResolver.bestReagentMatch(query: reagentQuery, candidates: candidates)
            let mw = matchedReagent?.molecularWeight ?? Self.commonBufferMolecularWeights[reagentQuery.lowercased()]
            guard let mw,
                  let result = BenchEntityResolver.calculateMolarityMass(
                      concentration: concentration,
                      concentrationUnit: concentrationUnit,
                      volume: volume,
                      volumeUnit: volumeUnit,
                      molecularWeight: mw,
                      reagentName: matchedReagent?.name ?? (reagentQuery.isEmpty ? nil : reagentQuery)
                  ) else {
                reportError("Need molecular weight for \"\(reagentQuery)\" to compute molarity.", transcript: transcript)
                return
            }
            statusBanner = result.spokenSummary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(result.spokenSummary, verbosity: verbosity)
            recordAudit(transcript: transcript, summary: result.spokenSummary)
        case .unknown(let text):
            if benchSLMEnabled {
                await handleSLMNarration(text)
            } else {
                reportError("Unrecognized command: \"\(text)\"", transcript: transcript)
            }
        }
    }

    private func toggleSLMProposalItem(id: UUID) {
        guard case .slmBatch(var batch) = pendingConfirmation,
              let index = batch.items.firstIndex(where: { $0.id == id }) else {
            return
        }
        batch.items[index].isIncluded.toggle()
        pendingConfirmation = .slmBatch(batch)
    }

    private func handleSLMNarration(_ transcript: String) async {
        isProcessingSLM = true
        statusBanner = "Analyzing narration on-device…"
        defer { isProcessingSLM = false }

        let context = BenchSLMContext(
            stepDescription: currentStep.map { plainStepText(for: $0) },
            stepReagentNames: currentStep.map { stepReagents(for: $0).map(\.reagent.name) } ?? [],
            cachedStoredReagentNames: availableStoredReagents.compactMap(\.reagentName),
            editableMetadataColumns: valuesTargetColumns.map { $0.displayName ?? $0.name }
        )

        let result = await BenchSLMEngine.parseNarration(transcript: transcript, context: context)
        let proposal = result.proposal
        var items: [BenchSLMResolvedItem] = []
        var warnings: [String] = []

        let reagentCandidates = availableStoredReagents.compactMap { item -> BenchReagentCandidate? in
            guard let name = item.reagentName, !name.isEmpty else { return nil }
            return BenchReagentCandidate(
                clientID: item.clientID,
                name: name,
                molecularWeight: item.molecularWeight,
                currentQuantity: item.currentQuantity,
                unit: item.reagentUnit ?? ""
            )
        }

        for call in proposal.reagentActions {
            if let match = BenchEntityResolver.bestReagentMatch(query: call.reagentQuery, candidates: reagentCandidates) {
                guard let stock = stockAmount(call.quantity, unit: call.unit, storedReagentClientID: match.clientID) else {
                    warnings.append("\(match.name) is stocked in \(stockUnitLabel(match.clientID)), so \(call.quantity.formatted()) \(call.unit) can't be applied.")
                    continue
                }
                let verb = call.actionType == "add" ? "Add" : "Reserve"
                let amount = Self.amountLabel(spoken: "\(call.quantity.formatted()) \(call.unit)", quantity: stock.quantity, unit: stock.unit)
                items.append(
                    BenchSLMResolvedItem(
                        id: UUID(),
                        isIncluded: true,
                        title: "\(verb) \(amount) of \(match.name)",
                        detail: call.actionType == "add" ? "Restock inventory" : "Inventory reservation",
                        kind: .reagentAction(
                            storedReagentClientID: match.clientID,
                            reagentName: match.name,
                            quantity: stock.quantity,
                            unit: stock.unit,
                            actionType: call.actionType,
                            stepClientID: currentStep?.clientID
                        )
                    )
                )
            } else {
                warnings.append("Reagent \"\(call.reagentQuery)\" was not found in cached inventory.")
            }
        }

        if let step = currentStep {
            for variation in proposal.variations {
                items.append(
                    BenchSLMResolvedItem(
                        id: UUID(),
                        isIncluded: true,
                        title: "Log variation",
                        detail: variation.text,
                        kind: .addVariation(stepClientID: step.clientID, text: variation.text)
                    )
                )
            }
            for note in proposal.notes {
                items.append(
                    BenchSLMResolvedItem(
                        id: UUID(),
                        isIncluded: true,
                        title: "Add step note",
                        detail: note.text,
                        kind: .addNote(stepClientID: step.clientID, text: note.text)
                    )
                )
            }
        }

        for timerCall in proposal.timers {
            guard let presetDuration = currentStep?.stepDuration, presetDuration > 0 else {
                warnings.append("This step has no preset timer.")
                continue
            }
            let kind: TimeKeeperActionKind
            let title: String
            var detail: String
            var included = true
            switch timerCall.action {
            case "stop":
                kind = .stop
                title = "Pause step timer"
                detail = timerCall.label ?? "Active step timer"
            case "reset":
                kind = .reset
                title = "Reset step timer"
                detail = timerCall.label ?? "Active step timer"
            default:
                kind = .start
                let durationLabel = CupcakeDuration.compact(presetDuration)
                title = "Start step timer (\(durationLabel))"
                detail = timerCall.label ?? "Preset step timer"
                if let spoken = timerCall.durationSeconds, spoken != presetDuration {
                    let spokenLabel = CupcakeDuration.compact(spoken)
                    detail = "You said \(spokenLabel); this step's timer is \(durationLabel). Tick to start it anyway."
                    included = false
                    warnings.append("You said \(spokenLabel), but the step timer is \(durationLabel), so it isn't started unless you tick it.")
                }
            }
            items.append(
                BenchSLMResolvedItem(
                    id: UUID(),
                    isIncluded: included,
                    title: title,
                    detail: detail,
                    kind: .timer(action: kind, label: timerCall.label, stepClientID: currentStep?.clientID)
                )
            )
        }

        if !proposal.metadataUpdates.isEmpty {
            let favCandidates = allFavourites
                .filter { !$0.pendingDeletion }
                .map { BenchFavouriteCandidate(columnName: $0.name, value: $0.value ?? "", displayValue: $0.displayValue) }

            for update in proposal.metadataUpdates {
                if let matchedCol = resolveBenchColumn(update.columnQuery) {
                    let ontologyOptions = await ontologyCandidates(
                        forColumnName: matchedCol.name,
                        explicitType: matchedCol.ontologyType,
                        query: update.valueQuery
                    )
                    let resolved = BenchEntityResolver.resolveMetadataValue(
                        query: update.valueQuery,
                        columnName: matchedCol.name,
                        favourites: favCandidates,
                        ontologyCandidates: ontologyOptions
                    )
                    items.append(
                        BenchSLMResolvedItem(
                            id: UUID(),
                            isIncluded: true,
                            title: "Set \(matchedCol.name) to \(resolved.value)",
                            detail: matchedCol.isNew ? "New column in \(valuesTargetLabel)" : "\(valuesTargetLabel) · \(resolved.sourceLabel)",
                            kind: .setMetadata(
                                columnName: matchedCol.name,
                                value: resolved.value,
                                sourceLabel: resolved.sourceLabel,
                                isNewColumn: matchedCol.isNew
                            )
                        )
                    )
                }
            }
        }

        if items.isEmpty {
            if let step = currentStep {
                items.append(
                    BenchSLMResolvedItem(
                        id: UUID(),
                        isIncluded: true,
                        title: "Add step note",
                        detail: transcript,
                        kind: .addNote(stepClientID: step.clientID, text: transcript)
                    )
                )
            } else {
                reportError("Could not extract actionable items from narration.", transcript: transcript)
                return
            }
        }

        let resolvedProposal = BenchSLMResolvedProposal(
            transcript: transcript,
            engineLabel: result.engineLabel,
            rawJSON: result.rawJSON,
            items: items,
            unresolvedWarnings: warnings
        )
        let mutation = PendingBenchMutation.slmBatch(resolvedProposal)
        pendingConfirmation = mutation
        statusBanner = mutation.promptText

        let spokenItems = items.prefix(4).map(\.title).joined(separator: "; ")
        let spoken = "Proposed \(items.count) action\(items.count == 1 ? "" : "s"): \(spokenItems). Confirm or cancel?"
        feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
        feedback.speak(CupcakeDuration.speakable(spoken), verbosity: verbosity)
        let fallbackNote = result.fallbackReason.map { " (Fallback: \($0))" } ?? ""
        recordAudit(
            transcript: transcript,
            summary: "[\(result.engineLabel)] Proposed \(items.count) action\(items.count == 1 ? "" : "s").\(fallbackNote)"
        )
    }

    private func commitPendingConfirmation() async {
        guard let pending = pendingConfirmation else { return }
        pendingConfirmation = nil
        let services = appSession.makeSyncServices()

        switch pending {
        case .deductReagent(let storedReagentClientID, let reagentName, let quantity, let unit, let spoken, let stepClientID, let transcript):
            guard let stored = allStoredReagents.first(where: { $0.clientID == storedReagentClientID }) else { return }
            let previousQuantity = stored.currentQuantity
            stored.currentQuantity = max(0, stored.currentQuantity - quantity)
            let matchedStepReagent = step(withClientID: stepClientID).flatMap { step in
                stepReagents(for: step).first { pair in
                    if let storedReagentID = stored.reagentServerID, pair.reagent.serverID == storedReagentID {
                        return true
                    }
                    return pair.reagent.name.caseInsensitiveCompare(reagentName) == .orderedSame
                }?.stepReagent
            }
            let action = CachedReagentAction(
                storedReagentClientID: storedReagentClientID,
                actionType: "reserve",
                quantity: quantity,
                notes: "Bench voice command: \(transcript)",
                sessionServerID: sessionServerID,
                stepServerID: step(withClientID: stepClientID)?.serverID,
                stepReagentServerID: matchedStepReagent?.serverID
            )
            modelContext.insert(action)
            try? modelContext.save()
            lastUndoAction = .reagentAction(
                actionClientID: action.clientID,
                storedReagentClientID: storedReagentClientID,
                previousQuantity: previousQuantity
            )
            if appSession.isForceOffline {
                try? await services.outboxSync.enqueueCreateReagentAction(clientID: action.clientID)
            } else {
                do {
                    try await services.inventorySync.syncLocallyCreatedReagentAction(clientID: action.clientID)
                } catch {
                    try? await services.outboxSync.enqueueCreateReagentAction(clientID: action.clientID)
                }
            }
            let summary = "Reserved \(Self.amountLabel(spoken: spoken, quantity: quantity, unit: unit)) of \(reagentName)."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(summary, verbosity: verbosity)
            recordAudit(transcript: transcript, summary: summary)

        case .setMetadata(let columnName, let value, _, _, let transcript):
            guard let summary = await recordBenchValue(columnName: columnName, value: value) else {
                reportError(Self.fromBackupMessage, transcript: transcript)
                return
            }
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(summary, verbosity: verbosity)
            recordAudit(transcript: transcript, summary: summary)

        case .addVariation(let stepClientID, let text, let transcript):
            let note = CachedStepAnnotation(
                sessionClientID: sessionClientID,
                stepClientID: stepClientID,
                annotationText: "Variation: \(text)",
                annotationType: "text"
            )
            modelContext.insert(note)
            try? modelContext.save()
            lastUndoAction = .annotation(clientID: note.clientID)
            if appSession.isForceOffline {
                try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
            } else {
                do {
                    try await services.stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: note.clientID)
                } catch {
                    try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
                }
            }
            let summary = "Logged variation on step \(currentStepIndex + 1)."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(summary, verbosity: verbosity)
            recordAudit(transcript: transcript, summary: summary)

        case .resetTimer(let stepClientID, _, let transcript):
            await mutateCurrentTimer(action: .reset, transcript: transcript, stepClientID: stepClientID)

        case .slmBatch(let batch):
            let selectedItems = batch.items.filter(\.isIncluded)
            guard !selectedItems.isEmpty else { return }
            var completedSummaries: [String] = []

            for item in selectedItems {
                switch item.kind {
                case .reagentAction(let storedReagentClientID, let reagentName, let quantity, let unit, let actionType, let stepClientID):
                    guard let stored = allStoredReagents.first(where: { $0.clientID == storedReagentClientID }) else { continue }
                    let previousQuantity = stored.currentQuantity
                    if actionType == "add" {
                        stored.currentQuantity = stored.currentQuantity + quantity
                    } else {
                        stored.currentQuantity = max(0, stored.currentQuantity - quantity)
                    }
                    let matchedStepReagent = step(withClientID: stepClientID).flatMap { step in
                        stepReagents(for: step).first { pair in
                            if let storedReagentID = stored.reagentServerID, pair.reagent.serverID == storedReagentID {
                                return true
                            }
                            return pair.reagent.name.caseInsensitiveCompare(reagentName) == .orderedSame
                        }?.stepReagent
                    }
                    let action = CachedReagentAction(
                        storedReagentClientID: storedReagentClientID,
                        actionType: actionType,
                        quantity: quantity,
                        notes: "Bench SLM (\(batch.engineLabel)): \(batch.transcript)",
                        sessionServerID: sessionServerID,
                        stepServerID: step(withClientID: stepClientID)?.serverID,
                        stepReagentServerID: matchedStepReagent?.serverID
                    )
                    modelContext.insert(action)
                    try? modelContext.save()
                    lastUndoAction = .reagentAction(
                        actionClientID: action.clientID,
                        storedReagentClientID: storedReagentClientID,
                        previousQuantity: previousQuantity
                    )
                    if appSession.isForceOffline {
                        try? await services.outboxSync.enqueueCreateReagentAction(clientID: action.clientID)
                    } else {
                        do {
                            try await services.inventorySync.syncLocallyCreatedReagentAction(clientID: action.clientID)
                        } catch {
                            try? await services.outboxSync.enqueueCreateReagentAction(clientID: action.clientID)
                        }
                    }
                    completedSummaries.append("\(actionType == "add" ? "Added" : "Reserved") \(quantity.formatted()) \(unit) \(reagentName)")

                case .addVariation(let stepClientID, let text):
                    let annotationText = "Variation: \(text)\n[Transcript: \(batch.transcript)]"
                    let note = CachedStepAnnotation(
                        sessionClientID: sessionClientID,
                        stepClientID: stepClientID,
                        annotationText: annotationText,
                        annotationType: "text"
                    )
                    modelContext.insert(note)
                    try? modelContext.save()
                    lastUndoAction = .annotation(clientID: note.clientID)
                    if appSession.isForceOffline {
                        try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
                    } else {
                        do {
                            try await services.stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: note.clientID)
                        } catch {
                            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
                        }
                    }
                    completedSummaries.append("Logged variation")

                case .addNote(let stepClientID, let text):
                    let note = CachedStepAnnotation(
                        sessionClientID: sessionClientID,
                        stepClientID: stepClientID,
                        annotationText: text,
                        annotationType: "text"
                    )
                    modelContext.insert(note)
                    try? modelContext.save()
                    lastUndoAction = .annotation(clientID: note.clientID)
                    if appSession.isForceOffline {
                        try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
                    } else {
                        do {
                            try await services.stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: note.clientID)
                        } catch {
                            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
                        }
                    }
                    completedSummaries.append("Added note")

                case .timer(let action, _, let stepClientID):
                    if let target = step(withClientID: stepClientID) ?? currentStep, timerIsLocked(for: target) {
                        completedSummaries.append("skipped \(item.title) (from backup)")
                    } else {
                        await mutateCurrentTimer(action: action, transcript: batch.transcript, announce: false, stepClientID: stepClientID)
                        completedSummaries.append(item.title)
                    }

                case .setMetadata(let columnName, let value, _, _):
                    if await recordBenchValue(columnName: columnName, value: value) != nil {
                        completedSummaries.append("Set \(columnName)")
                    } else {
                        completedSummaries.append("skipped \(columnName) (from backup)")
                    }
                }
            }

            let appliedCount = completedSummaries.filter { !$0.hasPrefix("skipped ") }.count
            let summary = "Applied \(appliedCount) action\(appliedCount == 1 ? "" : "s"): \(completedSummaries.joined(separator: ", "))."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Applied \(appliedCount) action\(appliedCount == 1 ? "" : "s").", verbosity: verbosity)
            recordAudit(transcript: batch.transcript, summary: "[\(batch.engineLabel)] \(summary)")
        }
    }

    private func cancelPendingConfirmation() {
        guard pendingConfirmation != nil else { return }
        pendingConfirmation = nil
        statusBanner = "Cancelled"
        feedback.playEarcon(.captured, verbosity: verbosity)
        feedback.speak("Cancelled.", verbosity: verbosity)
    }

    private func undoLastAction(transcript: String) async {
        guard let undo = lastUndoAction else {
            reportError("Nothing to undo.", transcript: transcript)
            return
        }
        lastUndoAction = nil
        switch undo {
        case .annotation(let clientID):
            if let existing = allStepAnnotations.first(where: { $0.clientID == clientID }) {
                modelContext.delete(existing)
                try? modelContext.save()
            }
            statusBanner = "Undid last note"
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Undid last note.", verbosity: verbosity)
            recordAudit(transcript: transcript, summary: "Undid last note.")
        case .reagentAction(_, let storedReagentClientID, let previousQuantity):
            if let stored = allStoredReagents.first(where: { $0.clientID == storedReagentClientID }) {
                stored.currentQuantity = previousQuantity
                try? modelContext.save()
            }
            statusBanner = "Restored reagent quantity"
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Restored reagent quantity.", verbosity: verbosity)
            recordAudit(transcript: transcript, summary: "Restored reagent quantity.")
        }
    }

    private func saveLocalNote(text: String, transcript: String, announce: Bool = true) async {
        guard let step = currentStep else { return }
        let note = CachedStepAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: step.clientID,
            annotationText: text,
            annotationType: "text"
        )
        modelContext.insert(note)
        try? modelContext.save()
        lastUndoAction = .annotation(clientID: note.clientID)
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
        } else {
            do {
                try await services.stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: note.clientID)
            } catch {
                try? await services.outboxSync.enqueueCreateTextAnnotation(clientID: note.clientID)
            }
        }
        if announce {
            let summary = "Added note to step \(currentStepIndex + 1)."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(summary, verbosity: verbosity)
            recordAudit(transcript: transcript, summary: summary)
        }
    }

    private func toggleCurrentStepTimer() async {
        guard let step = currentStep else { return }
        let existing = allTimeKeepers.first { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID }
        if existing?.started == true {
            await mutateCurrentTimer(action: .stop, transcript: "Stop timer")
        } else {
            await mutateCurrentTimer(action: .start, transcript: "Start timer")
        }
    }

    private func requestResetCurrentTimer(transcript: String) {
        guard let step = currentStep else { return }
        guard !timerIsLocked(for: step) else {
            reportError(Self.fromBackupMessage, transcript: transcript)
            return
        }
        guard let stepDuration = step.stepDuration, stepDuration > 0 else {
            reportError("This step has no preset timer.", transcript: transcript)
            return
        }
        let mutation = PendingBenchMutation.resetTimer(
            stepClientID: step.clientID,
            stepNumber: currentStepIndex + 1,
            transcript: transcript
        )
        pendingConfirmation = mutation
        statusBanner = mutation.promptText
        feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
        feedback.speak(mutation.promptText, verbosity: verbosity)
    }

    private func toggleCurrentStepCompleted(explicit: Bool?, transcript: String) {
        guard let step = currentStep else { return }
        let next = explicit ?? !checklistStore.isStepCompleted(sessionClientID: sessionClientID, stepClientID: step.clientID, contextKey: checklistContextKey)
        checklistStore.setStepCompleted(next, sessionClientID: sessionClientID, stepClientID: step.clientID, contextKey: checklistContextKey)
        let summary = next ? "Marked Step \(currentStepIndex + 1) done." : "Unchecked Step \(currentStepIndex + 1)."
        statusBanner = summary
        feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
        feedback.speak(summary, verbosity: verbosity)
        recordAudit(transcript: transcript, summary: summary)
    }

    private func markStepReagentDone(query: String?, transcript: String) {
        guard let step = currentStep else { return }
        let reagents = stepReagents(for: step)
        guard !reagents.isEmpty else {
            reportError("No reagents attached to this step.", transcript: transcript)
            return
        }
        let target: (stepReagent: CachedStepReagent, reagent: CachedReagent)?
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            target = reagents.first { $0.reagent.name.lowercased().contains(trimmed) }
                ?? reagents.first { trimmed.contains($0.reagent.name.lowercased()) }
        } else {
            target = reagents.first {
                !checklistStore.isReagentCompleted(sessionClientID: sessionClientID, stepReagentClientID: $0.stepReagent.clientID, contextKey: checklistContextKey)
            }
        }
        guard let matched = target else {
            let message = query == nil ? "All reagents on this step are already checked." : "Could not match reagent \"\(query ?? "")\" on this step."
            reportError(message, transcript: transcript)
            return
        }
        checklistStore.setReagentCompleted(true, sessionClientID: sessionClientID, stepReagentClientID: matched.stepReagent.clientID, contextKey: checklistContextKey)
        let summary = "Marked \(matched.reagent.name) done."
        statusBanner = summary
        feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
        feedback.speak(summary, verbosity: verbosity)
        recordAudit(transcript: transcript, summary: summary)
    }

    private func setFocusMode(_ enabled: Bool, transcript: String) {
        isFocusMode = enabled
        let summary = enabled ? "Focus Mode enabled." : "Focus Mode exited."
        statusBanner = summary
        feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
        feedback.speak(summary, verbosity: verbosity)
        recordAudit(transcript: transcript, summary: summary)
    }

    private func triggerPhotoCapture(transcript: String) {
        if appSession.isTutorialNotebook {
            guard let step = currentStep else { return }
            let sampleData = Data([
                0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
                0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
                0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
                0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
                0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D, 0xB0, 0x00, 0x00, 0x00,
                0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
            ])
            onTakePhoto(step, sampleData)
            appSession.reportSimulatedTutorialAction("simulated camera photo")
            let summary = "Simulated photo saved to step \(currentStepIndex + 1)."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Simulated photo saved.", verbosity: verbosity)
            recordAudit(transcript: transcript, summary: summary)
            return
        }
        #if os(iOS)
        if CameraPhotoCaptureAvailability.isAvailable {
            isShowingCamera = true
            statusBanner = "Camera ready"
            feedback.playEarcon(.captured, verbosity: verbosity)
        } else {
            reportError("Camera is not available on this device.", transcript: transcript)
        }
        #else
        reportError("Live camera capture is only available on iOS.", transcript: transcript)
        #endif
    }

    private static let fromBackupMessage = "That came from the server, so it is read-only in this restored copy."

    private var currentTimerIsLocked: Bool {
        guard let step = currentStep else { return false }
        return timerIsLocked(for: step)
    }

    private func timerIsLocked(for step: CachedProtocolStep) -> Bool {
        let existing = allTimeKeepers.first { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID }
        return !appSession.isEditableInContext(serverID: existing?.serverID)
    }

    private func mutateCurrentTimer(action: TimeKeeperActionKind, transcript: String, announce: Bool = true, stepClientID: UUID? = nil) async {
        guard let step = step(withClientID: stepClientID) ?? currentStep else { return }
        guard !timerIsLocked(for: step) else {
            if announce {
                reportError(Self.fromBackupMessage, transcript: transcript)
            }
            return
        }
        guard let stepDuration = step.stepDuration, stepDuration > 0 else {
            if announce {
                reportError("This step has no preset timer.", transcript: transcript)
            }
            return
        }
        let existing = allTimeKeepers.first { $0.sessionClientID == sessionClientID && $0.stepClientID == step.clientID }
        let nowString = ISO8601DateFormatter().string(from: Date())
        let target: CachedTimeKeeper
        switch action {
        case .start:
            if let existing {
                if existing.currentDuration <= 0 {
                    existing.currentDuration = stepDuration
                }
                existing.started = true
                existing.startTime = nowString
                target = existing
            } else {
                let created = CachedTimeKeeper(
                    serverID: nil,
                    sessionClientID: sessionClientID,
                    stepClientID: step.clientID,
                    started: true,
                    startTime: nowString,
                    currentDuration: stepDuration,
                    originalDuration: stepDuration
                )
                modelContext.insert(created)
                target = created
            }
            if appSession.isTutorialNotebook {
                appSession.reportSimulatedTutorialAction("timer notification")
            } else {
                LocalTimerAlertScheduler.schedule(timerClientID: target.clientID, stepDescription: plainStepText(for: step), remainingSeconds: target.currentDuration)
            }
        case .stop:
            guard let existing else {
                reportError("No active timer on this step.", transcript: transcript)
                return
            }
            if existing.started, let startTime = existing.startTime, let startDate = ISO8601DateFormatter().date(from: startTime) {
                let elapsed = Int(Date().timeIntervalSince(startDate))
                existing.currentDuration = max(0, existing.currentDuration - elapsed)
            }
            existing.started = false
            existing.startTime = nil
            target = existing
            if !appSession.isTutorialNotebook {
                LocalTimerAlertScheduler.cancel(timerClientID: target.clientID)
            }
        case .reset:
            guard let existing else {
                reportError("No timer to reset on this step.", transcript: transcript)
                return
            }
            existing.started = false
            existing.startTime = nil
            existing.currentDuration = existing.originalDuration
            target = existing
            if !appSession.isTutorialNotebook {
                LocalTimerAlertScheduler.cancel(timerClientID: target.clientID)
            }
        }
        try? modelContext.save()
        let services = appSession.makeSyncServices()
        if appSession.isForceOffline {
            try? await services.outboxSync.enqueueTimeKeeperAction(clientID: target.clientID, action: action)
        } else {
            do {
                try await services.timeKeeperSync.syncLocalAction(clientID: target.clientID, action: action)
                await onRefreshTimeKeepers()
            } catch {
                try? await services.outboxSync.enqueueTimeKeeperAction(clientID: target.clientID, action: action)
            }
        }
        let summary: String
        switch action {
        case .start: summary = "Timer started (\(CupcakeDuration.compact(target.currentDuration)))."
        case .stop: summary = "Timer paused."
        case .reset: summary = "Timer reset."
        }
        if announce {
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(CupcakeDuration.speakable(summary), verbosity: verbosity)
            recordAudit(transcript: transcript, summary: summary)
        }
    }

    private func goToNextStep() {
        guard currentStepIndex < orderedSteps.count - 1 else {
            statusBanner = "Already on the last step."
            feedback.playEarcon(.error, verbosity: verbosity)
            feedback.speak("Already on the last step.", verbosity: verbosity)
            return
        }
        currentStepIndex += 1
        statusBanner = "Step \(currentStepIndex + 1) of \(orderedSteps.count)"
        feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
        feedback.speak("Step \(currentStepIndex + 1).", verbosity: verbosity)
    }

    private func goToPreviousStep() {
        guard currentStepIndex > 0 else {
            statusBanner = "Already on the first step."
            feedback.playEarcon(.error, verbosity: verbosity)
            feedback.speak("Already on the first step.", verbosity: verbosity)
            return
        }
        currentStepIndex -= 1
        statusBanner = "Step \(currentStepIndex + 1) of \(orderedSteps.count)"
        feedback.playEarcon(.captured, verbosity: verbosity, showsVisualCue: false)
        feedback.speak("Step \(currentStepIndex + 1).", verbosity: verbosity)
    }

    private func offlineOntologyType(forColumnName columnName: String, explicitType: String?) -> String? {
        if let explicitType, !explicitType.isEmpty { return explicitType }
        if let ontologyStore {
            let context = ModelContext(ontologyStore)
            if let template = try? context.fetch(
                FetchDescriptor<CachedColumnTemplate>(predicate: #Predicate { $0.columnName == columnName })
            ).first, let ontologyType = template.ontologyType {
                return ontologyType
            }
        }
        return SDRFColumnOntologyMapping.defaultConfig(for: columnName)?.ontologyType
    }

    private func ontologyCandidates(forColumnName columnName: String, explicitType: String?, query: String) async -> [BenchOntologyCandidate] {
        guard let ontologyStore, let typeKey = offlineOntologyType(forColumnName: columnName, explicitType: explicitType) else { return [] }
        let service = OfflineOntologySearchService(modelContainer: ontologyStore)
        guard let buckets = try? await service.search(text: query, enabledTypeKeys: [typeKey], matchType: .contains, limitPerType: 10),
              let results = buckets[typeKey] else {
            return []
        }
        return results.map { result in
            let title = result.searchTitle
            switch result {
            case .taxonomy:
                return BenchOntologyCandidate(displayName: title, formattedValue: title)
            case .simpleTerm(let term):
                return BenchOntologyCandidate(displayName: title, formattedValue: SDRFColumnOntologyMapping.formatSuggestionValue(displayName: title, name: term.title, accession: term.accession))
            case .chemicalCompound(let term):
                return BenchOntologyCandidate(displayName: title, formattedValue: SDRFColumnOntologyMapping.formatSuggestionValue(displayName: title, name: term.name, accession: term.accession))
            case .subcellularLocation(let term):
                return BenchOntologyCandidate(displayName: title, formattedValue: SDRFColumnOntologyMapping.formatSuggestionValue(displayName: title, name: term.title, accession: term.accession))
            case .unimod(let term):
                return BenchOntologyCandidate(displayName: title, formattedValue: SDRFColumnOntologyMapping.formatSuggestionValue(displayName: title, name: term.name, accession: term.accession))
            }
        }
    }

    private func reportError(_ message: String, transcript: String) {
        statusBanner = message
        feedback.playEarcon(.error, verbosity: verbosity)
        feedback.speak(message, verbosity: verbosity)
        recordAudit(transcript: transcript, summary: message, isError: true)
    }

    private func recordAudit(transcript: String, summary: String, isError: Bool = false) {
        auditLog.insert(BenchAuditEntry(transcript: transcript, summary: summary, isError: isError), at: 0)
    }

    private func saveBLESnapshotReadings(_ readings: [BenchBLEReading], transcript: String) async {
        guard !readings.isEmpty else { return }
        let noteText = BenchBLESessionFormatter.formatSnapshotNote(readings: readings)
        guard !noteText.isEmpty else { return }
        await saveLocalNote(text: noteText, transcript: transcript, announce: false)
        let spokenValues = readings.map(\.formattedValue).joined(separator: ", ")
        let summary = "Logged BLE reading: \(spokenValues)"
        statusBanner = summary
        feedback.playEarcon(.captured, verbosity: verbosity)
        feedback.speak("Logged \(spokenValues).", verbosity: verbosity)
        recordAudit(transcript: transcript, summary: noteText)
    }

    private func saveBLEContinuousLog(deviceName: String, readings: [BenchBLEReading]) async {
        guard !readings.isEmpty else { return }
        let noteText = BenchBLESessionFormatter.formatContinuousLogNote(deviceName: deviceName, readings: readings)
        guard !noteText.isEmpty else { return }
        await saveLocalNote(text: noteText, transcript: "BLE stream", announce: false)
        let summary = "Saved BLE stream (\(readings.count) readings) from \(deviceName)."
        statusBanner = summary
        feedback.playEarcon(.captured, verbosity: verbosity)
        feedback.speak("Saved \(readings.count) sensor readings from \(deviceName).", verbosity: verbosity)
        recordAudit(transcript: "BLE stream", summary: noteText)
    }

    private func saveOCRStaticResult(noteText: String, proofJPEG: Data?) async {
        guard let step = currentStep else { return }
        await saveLocalNote(text: "[OCR] \(noteText)", transcript: "Read display")
        if let proofJPEG {
            let services = appSession.makeSyncServices()
            if let clientID = try? await services.stepAnnotationSync.createImageAnnotation(
                sessionClientID: sessionClientID,
                stepClientID: step.clientID,
                imageData: proofJPEG
            ) {
                if appSession.isForceOffline {
                    try? await services.outboxSync.enqueueCreateStepImageAnnotation(clientID: clientID)
                } else {
                    do {
                        try await services.stepAnnotationSync.syncLocallyCreatedImageAnnotation(clientID: clientID)
                    } catch {
                        try? await services.outboxSync.enqueueCreateStepImageAnnotation(clientID: clientID)
                    }
                }
            }
        }
        statusBanner = "Saved OCR reading: \(noteText)"
        feedback.playEarcon(.captured, verbosity: verbosity)
        feedback.speak("Saved reading \(noteText).", verbosity: verbosity)
        recordAudit(transcript: "Read display", summary: "Saved OCR reading: \(noteText)")
    }

    private func saveOCRStreamResult(videoURL: URL, vtt: String) async {
        guard let step = currentStep else { return }
        let services = appSession.makeSyncServices()
        let ext = videoURL.pathExtension.isEmpty ? "mp4" : videoURL.pathExtension.lowercased()
        do {
            let clientID = try await services.stepAnnotationSync.createFileAnnotation(
                sessionClientID: sessionClientID,
                stepClientID: step.clientID,
                fileURL: videoURL,
                fileExtension: ext,
                annotationType: "video",
                transcription: vtt,
                language: nil,
                translation: nil
            )
            if appSession.isForceOffline {
                try? await services.outboxSync.enqueueCreateStepVideoAnnotation(clientID: clientID)
            } else {
                do {
                    try await services.stepAnnotationSync.syncLocallyCreatedVideoAnnotation(clientID: clientID)
                } catch {
                    try? await services.outboxSync.enqueueCreateStepVideoAnnotation(clientID: clientID)
                }
            }
            let cueCount = WebVTTFormatter.parse(vtt).count
            let summary = "Saved OCR stream video with \(cueCount) WebVTT cues."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(summary, verbosity: verbosity)
            recordAudit(transcript: "OCR stream", summary: summary)
        } catch {
            reportError("Could not save OCR stream: \(error.localizedDescription)", transcript: "OCR stream")
        }
    }

    private func handleBenchScannedPayload(_ raw: String) async {
        guard let payload = CupcakeScanPayloadParser.parse(raw) else { return }
        unmatchedScanStandBarcode = nil
        switch payload {
        case .benchAction(let action):
            await executeBenchActionCard(action)
        case .storedReagent(let serverID, _):
            if let matched = allStoredReagents.first(where: { $0.serverID == serverID }) {
                proposeReagentDeduction(for: matched, sourceLabel: "QR scan #\(serverID)")
            } else {
                reportError("Stored reagent #\(serverID) is not in local cache.", transcript: "QR scan")
            }
        case .barcode(let code):
            if let matched = allStoredReagents.first(where: { $0.barcode?.caseInsensitiveCompare(code) == .orderedSame }) {
                proposeReagentDeduction(for: matched, sourceLabel: "Barcode \(code)")
            } else {
                unmatchedScanStandBarcode = code
                reportError("Barcode \(code) not found in cached inventory.", transcript: "Barcode scan")
            }
        case .storageObject(let serverID):
            let name = allStorageObjects.first(where: { $0.serverID == serverID })?.objectName ?? "Storage #\(serverID)"
            let summary = "Scanned storage location: \(name)."
            statusBanner = summary
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak(summary, verbosity: verbosity)
            recordAudit(transcript: "QR scan", summary: summary)
        case .instrument(let serverID):
            await handleScannedInstrument(serverID: serverID)
        case .sessionAnnotation:
            break
        }
    }

    private func executeBenchActionCard(_ action: CupcakeBenchAction) async {
        let label = "QR Card: \(action.displayTitle)"
        switch action {
        case .nextStep:
            goToNextStep()
            recordAudit(transcript: label, summary: "Moved to step \(currentStepIndex + 1).")
        case .previousStep:
            goToPreviousStep()
            recordAudit(transcript: label, summary: "Moved to step \(currentStepIndex + 1).")
        case .timerToggle:
            await toggleCurrentStepTimer()
        case .takePhoto:
            isShowingScanStand = false
            handleHardwareTrigger(.takePhoto)
            recordAudit(transcript: label, summary: "Opened photo capture.")
        case .startNote:
            isShowingScanStand = false
            if !speechEngine.isListening {
                togglePushToTalk()
            }
            recordAudit(transcript: label, summary: "Started voice note capture.")
        case .readDisplay:
            isShowingScanStand = false
            ocrCaptureMode = .staticDisplay
            ocrCapturePreset = .general
            isShowingOCRCapture = true
            statusBanner = "Instrument OCR ready"
            feedback.playEarcon(.captured, verbosity: verbosity)
            feedback.speak("Instrument display reader ready.", verbosity: verbosity)
            recordAudit(transcript: label, summary: "Opened display OCR reader.")
        case .confirm:
            await commitPendingConfirmation()
        case .cancel:
            cancelPendingConfirmation()
        }
    }

    private func proposeReagentDeduction(for stored: CachedStoredReagent, sourceLabel: String) {
        let name = stored.reagentName ?? "Reagent"
        let inputs: [BenchStepReagentInput] = currentStep.map { step in
            stepReagents(for: step).map { pair in
                BenchStepReagentInput(
                    stepReagentServerID: pair.stepReagent.serverID,
                    reagentServerID: pair.reagent.serverID,
                    reagentName: pair.reagent.name,
                    requiredQuantity: pair.stepReagent.quantity,
                    unit: pair.reagent.unit
                )
            }
        } ?? []

        var reservedByStepReagent: [Int64: Double] = [:]
        if let stepServerID = currentStep?.serverID {
            for action in allReagentActions where action.actionType == "reserve"
                && action.stepServerID == stepServerID
                && (sessionServerID == nil || action.sessionServerID == sessionServerID) {
                if let srID = action.stepReagentServerID {
                    reservedByStepReagent[srID, default: 0] += action.quantity
                }
            }
        }

        let suggestion = BenchScanSuggestionCalculator.suggest(
            storedReagentServerID: stored.reagentServerID,
            storedReagentName: name,
            storedReagentUnit: stored.reagentUnit,
            stepReagents: inputs,
            alreadyReservedForStepReagentID: reservedByStepReagent
        )
        guard let stock = stockAmount(suggestion.quantity, unit: suggestion.unit, storedReagentClientID: stored.clientID) else {
            reportError("\(name) is stocked in \(stockUnitLabel(stored.clientID)), so \(suggestion.quantity.formatted()) \(suggestion.unit) can't be reserved.", transcript: sourceLabel)
            return
        }
        let mutation = PendingBenchMutation.deductReagent(
            storedReagentClientID: stored.clientID,
            reagentName: name,
            quantity: stock.quantity,
            unit: stock.unit,
            spoken: "\(suggestion.quantity.formatted()) \(suggestion.unit)",
            stepClientID: currentStep?.clientID,
            transcript: sourceLabel
        )
        pendingConfirmation = mutation
        let stockUnit = stored.reagentUnit ?? suggestion.unit
        let stepNote = suggestion.matchesActiveStep ? " Matches current step." : ""
        let spoken = "Scanned \(name). \(stored.currentQuantity.formatted()) \(stockUnit) remaining.\(stepNote) \(mutation.promptText)"
        statusBanner = mutation.promptText
        feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
        feedback.speak(spoken, verbosity: verbosity)
        recordAudit(transcript: sourceLabel, summary: "Scanned \(name), proposed reserving \(suggestion.quantity.formatted()) \(suggestion.unit).")
    }

    private func handleScannedInstrument(serverID: Int64) async {
        let instrument = allInstruments.first(where: { $0.serverID == serverID })
        let instrumentName = instrument?.instrumentName ?? "Instrument #\(serverID)"

        let instrumentColumn = valuesTargetColumns.first { column in
            column.name.localizedCaseInsensitiveContains("instrument") ||
                (column.displayName?.localizedCaseInsensitiveContains("instrument") == true)
        }
        let targetColumn = instrumentColumn.map { (name: $0.name, ontologyType: $0.ontologyType, isNew: false) }
            ?? (name: "Instrument", ontologyType: nil, isNew: true)

        var resolvedValue = instrumentName
        if let instrumentTableID = instrument?.metadataTableServerID,
           let instrumentSpec = allMetadataColumns.first(where: {
               $0.metadataTableServerID == instrumentTableID &&
               $0.name.localizedCaseInsensitiveContains("instrument") &&
               ($0.value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
           }),
           let specValue = instrumentSpec.value {
            resolvedValue = specValue
        } else {
            let ontologyOptions = await ontologyCandidates(
                forColumnName: targetColumn.name,
                explicitType: targetColumn.ontologyType,
                query: instrumentName
            )
            let favCandidates = allFavourites
                .filter { !$0.pendingDeletion }
                .map { BenchFavouriteCandidate(columnName: $0.name, value: $0.value ?? "", displayValue: $0.displayValue) }
            let resolved = BenchEntityResolver.resolveMetadataValue(
                query: instrumentName,
                columnName: targetColumn.name,
                favourites: favCandidates,
                ontologyCandidates: ontologyOptions
            )
            resolvedValue = resolved.value
        }

        let label = targetColumn.name
        let mutation = PendingBenchMutation.setMetadata(
            columnName: targetColumn.name,
            value: resolvedValue,
            sourceLabel: "NFC / QR scan",
            isNewColumn: targetColumn.isNew,
            transcript: "Scanned \(instrumentName)"
        )
        pendingConfirmation = mutation
        let spoken = "Scanned \(instrumentName). \(mutation.promptText)"
        statusBanner = mutation.promptText
        feedback.playEarcon(.confirmNeeded, verbosity: verbosity)
        feedback.speak(spoken, verbosity: verbosity)
        recordAudit(transcript: "NFC / QR scan", summary: "Scanned \(instrumentName), proposed setting \(label) to \(resolvedValue).")
    }

    private func plainStepText(for step: CachedProtocolStep) -> String {
        StepTemplateRenderer.renderPlainText(stepDescription: step.stepDescription, reagents: stepReagents(for: step))
    }
}
