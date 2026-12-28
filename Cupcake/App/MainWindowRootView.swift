import CupcakeModels
import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct MainWindowRootView: View {
    let ontologyStore: ModelContainer

    @State private var appSession: AppSession?
    @State private var modelContainer: ModelContainer?
    private let initialContext: AppSession.ActiveContext
    private let isUITesting: Bool
    @State private var namespaceID = UUID()
    @State private var recoveryPreparation: Task<Void, Never>?
    @State private var recoveryArchive: NotebookRecoveryArchive?
    @State private var isExportingRecovery = false
    @State private var recoveryExportMessage: String?
    @AppStorage("appAppearance") private var appearanceRawValue: String = AppAppearance.system.rawValue

    private static var hasCreatedInitialWindow = false

    init(ontologyStore: ModelContainer) {
        self.ontologyStore = ontologyStore

        let isFirstWindow = !Self.hasCreatedInitialWindow
        Self.hasCreatedInitialWindow = true

        isUITesting = ProcessInfo.processInfo.arguments.contains("--ui-testing-reset-state")
        if isFirstWindow, isUITesting {
            AppSession.resetPersistedStateForUITesting()
            if !ProcessInfo.processInfo.arguments.contains("--ui-testing-enable-ontology-preload-prompt") {
                AppSession.suppressOntologyPreloadPromptForUITesting()
            }
        }

        let seedBackupDemo = isFirstWindow && ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-backup-demo")
        if seedBackupDemo {
            let demo = Self.prepareBackupDemoContext()
            initialContext = demo.context
            guard let store = try? CupcakeApp.makeCupcakeStore(storeFileName: AppSession.storeFileName(for: demo.context), inMemoryOnly: false) else {
                return
            }
            RealProtocolFixture.seed(into: ModelContext(store), includeNotebookSession: true)
            _modelContainer = State(initialValue: store)
            let session = AppSession(modelContainer: store, activeContext: demo.context, isUITesting: isUITesting)
            session.recordVerifiedBackupDate(Date(timeIntervalSince1970: 1_797_168_000))
            _appSession = State(initialValue: session)
            return
        }

        initialContext = (isFirstWindow && !isUITesting) ? AppSession.resolveInitialContext() : .none
        guard let store = try? CupcakeApp.makeCupcakeStore(storeFileName: AppSession.storeFileName(for: initialContext), inMemoryOnly: isUITesting) else {
            return
        }
        _modelContainer = State(initialValue: store)
        _appSession = State(initialValue: AppSession(modelContainer: store, activeContext: initialContext, isUITesting: isUITesting))

        if isFirstWindow {
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-missing-resources") {
                let context = ModelContext(store)
                let missingSince = Date(timeIntervalSince1970: 1_766_000_000)
                context.insert(CachedStorageObject(serverID: 9101, objectType: "shelf", objectName: "Missing Test Shelf"))
                context.insert(CachedStoredReagent(serverID: 9111, reagentName: "Available Buffer", reagentUnit: "mL", storageObjectServerID: 9101, quantity: 50, currentQuantity: 50))
                let deletedStock = CachedStoredReagent(serverID: 9112, reagentName: "Deleted Trypsin", reagentUnit: "ug", storageObjectServerID: 9101, quantity: 100, currentQuantity: 100)
                deletedStock.missingSince = missingSince
                context.insert(deletedStock)
                let retiredInstrument = CachedInstrument(
                    serverID: 9121,
                    instrumentName: "Retired Q Exactive",
                    enabled: true,
                    acceptsBookings: true,
                    allowOverlappingBookings: false,
                    maintenanceOverdue: false
                )
                retiredInstrument.missingSince = missingSince
                context.insert(retiredInstrument)
                let archivedProject = CachedProject(serverID: 9131, projectName: "Archived Proteomics Study")
                archivedProject.missingSince = missingSince
                context.insert(archivedProject)
                context.insert(CachedInstrumentJob(jobName: "Missing references job", projectClientID: archivedProject.clientID, instrumentServerID: 9121))
                try? context.save()
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-storage-instrument") {
                let context = ModelContext(store)
                let location = CachedStorageObject(serverID: 9001, objectType: "shelf", objectName: "Test Shelf")
                context.insert(location)
                let instrument = CachedInstrument(
                    serverID: 9002,
                    instrumentName: "Test Centrifuge",
                    enabled: true,
                    acceptsBookings: true,
                    allowOverlappingBookings: false,
                    maintenanceOverdue: false
                )
                context.insert(instrument)
                try? context.save()
            }

            let seedNotebookSession = ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-notebook-session")
            if seedNotebookSession || ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-real-protocol") {
                RealProtocolFixture.seed(into: ModelContext(store), includeNotebookSession: seedNotebookSession)
            }
        }
    }

    var body: some View {
        Group {
            if let appSession, let modelContainer {
                notebookView(appSession: appSession, modelContainer: modelContainer)
            } else {
                recoveryView
            }
        }
        .fileExporter(
            isPresented: $isExportingRecovery,
            item: recoveryArchive,
            contentTypes: [.zip],
            defaultFilename: "Cupcake Notebook Recovery.zip"
        ) { result in
            discardRecoveryArchive()
            switch result {
            case .success:
                recoveryExportMessage = "The recovery ZIP was saved."
            case .failure(let error):
                recoveryExportMessage = error.localizedDescription
            }
        } onCancellation: {
            discardRecoveryArchive()
        }
        .alert(
            "Recovery Copy",
            isPresented: Binding(
                get: { recoveryExportMessage != nil },
                set: { if !$0 { recoveryExportMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recoveryExportMessage ?? "")
        }
        .onDisappear {
            recoveryPreparation?.cancel()
            discardRecoveryArchive()
        }
    }

    private static func prepareBackupDemoContext() -> (context: AppSession.ActiveContext, metadata: RestoredNotebookMetadata) {
        let instanceID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let restoredID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        let instance = KnownInstance(
            id: instanceID,
            label: "Lab Server",
            baseURLString: "https://lab.example.org/api/v1/",
            lastUsername: "researcher",
            lastSignedInAt: Date(timeIntervalSince1970: 1_797_168_000)
        )
        KnownInstanceRegistry.add(instance)

        let storeFileName = RestoredNotebookSummary.storeFileName(for: restoredID)
        let storeURL = CupcakeApp.applicationSupportDirectory.appendingPathComponent(storeFileName)
        NotebookStoreUpdates.removeStoreFiles(at: storeURL)
        try? FileManager.default.removeItem(at: RestoredNotebookMetadata.sidecarURL(forStoreURL: storeURL))

        let op1 = PortablePendingOperationV1(
            id: "33333333-3333-4333-8333-333333333331",
            sourcePlatform: .apple,
            operation: "createTextAnnotation",
            targetKind: .local,
            relatedId: "44444444-4444-4444-8444-444444444441",
            payloadBase64: nil,
            sourceState: .pending,
            dispatch: .paused,
            retryCount: 0,
            createdAtUnixMs: 1_765_632_000_000,
            sequence: "1"
        )
        let op2 = PortablePendingOperationV1(
            id: "33333333-3333-4333-8333-333333333332",
            sourcePlatform: .android,
            operation: "UPDATE_ANNOTATION",
            targetKind: .server,
            relatedId: "501",
            payloadBase64: nil,
            sourceState: .pending,
            dispatch: .paused,
            retryCount: 0,
            createdAtUnixMs: 1_765_632_001_000,
            sequence: "2"
        )
        let metadata = RestoredNotebookMetadata(
            id: restoredID,
            label: "Bench Run Backup",
            storeFileName: storeFileName,
            restoredAt: Date(timeIntervalSince1970: 1_797_168_000),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org/api/v1/",
            sourceUsername: "researcher",
            excludedAttachmentIDs: ["55555555-5555-4555-8555-555555555551"],
            pausedPendingOperations: [op1, op2],
            recordCounts: ["sessions": 1, "protocols": 1, "annotations": 2]
        )
        try? FileManager.default.createDirectory(at: CupcakeApp.applicationSupportDirectory, withIntermediateDirectories: true)
        try? metadata.save(forStoreURL: storeURL)
        RestoredNotebookRegistry.add(metadata.summary)
        return (.restored(metadata.summary), metadata)
    }

    private var recoveryView: some View {
        let fileName = AppSession.storeFileName(for: initialContext)
        return ContentUnavailableView {
            Label("Notebook Unavailable", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            VStack(spacing: 8) {
                Text(AppSessionError.storeUnavailable(fileName).localizedDescription)
                Text("The recovery ZIP contains unencrypted notebook data. Save it somewhere private.")
            }
        } actions: {
            if recoveryPreparation != nil {
                ProgressView("Preparing recovery copy…")
            }
            Button("Try Again") {
                guard let store = try? CupcakeApp.makeCupcakeStore(
                    storeFileName: fileName,
                    inMemoryOnly: isUITesting
                ) else { return }
                modelContainer = store
                appSession = AppSession(modelContainer: store, activeContext: initialContext, isUITesting: isUITesting)
            }
            .disabled(recoveryPreparation != nil || recoveryArchive != nil)
            Button("Save Recovery Copy") { prepareRecoveryExport(fileName: fileName) }
                .disabled(recoveryPreparation != nil || recoveryArchive != nil)
        }
    }

    private func prepareRecoveryExport(fileName: String) {
        guard recoveryPreparation == nil, recoveryArchive == nil else { return }
        let store = CupcakeApp.applicationSupportDirectory.appendingPathComponent(fileName)
        recoveryPreparation = Task {
            defer { recoveryPreparation = nil }
            do {
                let archive = try await Task.detached(priority: .userInitiated) {
                    try NotebookRecoveryArchive.prepare(for: store)
                }.value
                if Task.isCancelled {
                    archive.discard()
                    return
                }
                recoveryArchive = archive
                isExportingRecovery = true
            } catch {
                if !Task.isCancelled {
                    recoveryExportMessage = error.localizedDescription
                }
            }
        }
    }

    private func discardRecoveryArchive() {
        recoveryArchive?.discard()
        recoveryArchive = nil
    }

    private func notebookView(appSession: AppSession, modelContainer: ModelContainer) -> some View {
        RootNavigationView(ontologyStore: ontologyStore)
            .environment(appSession)
            .environment(\.namespaceID, namespaceID)
            .modelContainer(modelContainer)
            .preferredColorScheme((appSession.appearanceOverride ?? AppAppearance(rawValue: appearanceRawValue) ?? .system).colorScheme)
            .id(ObjectIdentifier(modelContainer))
            .onOpenURL { url in
                appSession.handleDeepLink(url)
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL {
                    appSession.handleDeepLink(url)
                }
            }
            #if os(macOS)
            .background(MainWindowFocusTracker(namespaceID: namespaceID))
            #endif
            .onAppear {
                NamespaceRegistry.shared.register(appSession, for: namespaceID)
                #if os(macOS)
                NamespaceRegistry.shared.noteMainWindowFocused(namespaceID: namespaceID)
                #endif
                appSession.onRequestContainerSwap = { newContainer in
                    self.modelContainer = newContainer
                }
            }
            .task {
                OnDeviceTranscriptionQueue.shared.resume(for: appSession)
                if let pendingAction = NamespaceRegistry.shared.dequeuePendingLaunchAction() {
                    await perform(pendingAction, using: appSession)
                }
            }
            .alert(
                "Notebook Unavailable",
                isPresented: Binding(
                    get: { appSession.storeOpenFailure != nil },
                    set: { if !$0 { appSession.storeOpenFailure = nil } }
                )
            ) {
                if case .storeUnavailable(let fileName) = appSession.storeOpenFailure,
                   recoveryPreparation == nil, recoveryArchive == nil {
                    Button("Save Recovery Copy") { prepareRecoveryExport(fileName: fileName) }
                }
                Button("OK", role: .cancel) {}
            } message: {
                if case .storeUnavailable = appSession.storeOpenFailure {
                    Text("\(appSession.storeOpenFailure?.localizedDescription ?? "") The recovery ZIP contains unencrypted notebook data.")
                } else {
                    Text(appSession.storeOpenFailure?.localizedDescription ?? "")
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { appSession.pendingRestoreFileURL != nil },
                    set: { if !$0 { appSession.pendingRestoreFileURL = nil } }
                )
            ) {
                RestoreBackupSheet(initialFileURL: appSession.pendingRestoreFileURL)
                    .environment(appSession)
            }
            .onDisappear {
                NamespaceRegistry.shared.unregister(namespaceID)
            }
    }

    private func perform(_ action: PendingLaunchAction, using appSession: AppSession) async {
        switch action {
        case .knownInstance(let instance):
            appSession.switchToInstance(instance)
        case .restoredNotebook(let summary):
            appSession.switchToRestoredNotebook(summary)
        case .signIn(let serverURLString, let username, let password):
            do {
                try await appSession.signIn(serverURLString: serverURLString, username: username, password: password)
            } catch {
                if let failure = error as? AppSessionError, case .storeUnavailable = failure {
                    appSession.storeOpenFailure = failure
                }
                return
            }
            await appSession.checkForLocalRecordsToImport()
            appSession.checkForOntologyPreloadPrompt()
        case .signInWithORCID(let serverURLString):
            do {
                try await appSession.signInWithORCID(serverURLString: serverURLString)
            } catch {
                if let failure = error as? AppSessionError, case .storeUnavailable = failure {
                    appSession.storeOpenFailure = failure
                }
                return
            }
            await appSession.checkForLocalRecordsToImport()
            appSession.checkForOntologyPreloadPrompt()
        case .continueOffline:
            appSession.continueOffline()
            appSession.checkForOntologyPreloadPrompt()
        }
    }
}
