import AuthenticationServices
import CupcakeAuth
import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import CupcakeTranscription
import Foundation
import Network
import SwiftData
import SwiftUI

struct DeepLinkTarget: Equatable {
    let sessionClientID: UUID
    let annotationServerID: Int64?
}

enum InventoryDeepLinkTarget: Equatable {
    case storedReagent(serverID: Int64, storageObjectServerID: Int64?)
    case storageObject(serverID: Int64)
    case instrument(serverID: Int64)
}

struct PendingBenchModeInterruption {
    let rawPayload: String
    let payload: CupcakeScanPayload

    var resourceDescription: String {
        switch payload {
        case .storedReagent: return "a stored reagent"
        case .storageObject: return "a storage location"
        case .instrument: return "an instrument"
        case .benchAction: return "a Bench Mode action card"
        case .barcode: return "a barcode"
        case .sessionAnnotation: return "a session note"
        }
    }
}

struct SyncServices {
    let protocolSync: ProtocolSyncService
    let sessionSync: SessionSyncService
    let stepAnnotationSync: StepAnnotationSyncService
    let sessionAnnotationSync: SessionAnnotationSyncService
    let inventorySync: InventorySyncService
    let instrumentSync: InstrumentSyncService
    let stepReagentSync: StepReagentSyncService
    let projectSync: ProjectSyncService
    let instrumentJobSync: InstrumentJobSyncService
    let labGroupSync: LabGroupSyncService
    let metadataTableTemplateSync: MetadataTableTemplateSyncService
    let instrumentJobAnnotationSync: InstrumentJobAnnotationSyncService
    let metadataColumnSync: MetadataColumnSyncService
    let metadataColumnTemplateSync: MetadataColumnTemplateSyncService
    let favouriteMetadataOptionSync: FavouriteMetadataOptionSyncService
    let annotationFolderSync: AnnotationFolderSyncService
    let outboxSync: OutboxService
    let localNotebookImportSync: LocalNotebookImportService
    let timeKeeperSync: TimeKeeperSyncService
    let maintenanceLogSync: MaintenanceLogSyncService
    let stepVariationSync: StepVariationSyncService
    let protocolRatingSync: ProtocolRatingSyncService
    let storedReagentAnnotationSync: StoredReagentAnnotationSyncService
    let reagentSubscriptionSync: ReagentSubscriptionSyncService
    let samplePoolSync: SamplePoolSyncService
    let metadataTableSync: MetadataTableSyncService
    let ontologySearchSync: OnlineOntologySearchService
    let userProfileSync: UserProfileSyncService
    let deviceTokenSync: DeviceTokenSyncService
    let asyncTaskSync: AsyncTaskSyncService
    let protocolsIOAccountSync: ProtocolsIOAccountSyncService
    let protocolsIOBrowseSync: ProtocolsIOBrowseSyncService
    let protocolsIOExportSync: ProtocolsIOExportSyncService
    let vocabularySync: VocabularySyncService
    let transcriptionTermSync: TranscriptionTermSyncService
    let instrumentJobNoteSync: InstrumentJobNoteSyncService
    let metadataToolsSync: MetadataToolsSyncService
    let instrumentManagementSync: InstrumentManagementSyncService
}

struct SignInPrefill: Equatable {
    let serverURLString: String
    let username: String
}

@Observable
@MainActor
final class AppSession {
    enum ActiveContext: Equatable {
        case none
        case standalone
        case instance(KnownInstance)
        case restored(RestoredNotebookSummary)
        case tutorial

        var knownInstance: KnownInstance? {
            if case .instance(let instance) = self { return instance }
            return nil
        }

        var restoredNotebook: RestoredNotebookSummary? {
            if case .restored(let summary) = self { return summary }
            return nil
        }

        var isTutorial: Bool {
            if case .tutorial = self { return true }
            return false
        }
    }

    private(set) var activeContext: ActiveContext
    private(set) var knownInstances: [KnownInstance]
    private(set) var restoredNotebooks: [RestoredNotebookSummary]
    private(set) var activeRestoredMetadata: RestoredNotebookMetadata?
    var pendingRestoreFileURL: URL?
    private(set) var baseURL: URL?
    private(set) var deviceToken: String?
    private(set) var currentUserID: Int64?
    private(set) var isStaff: Bool = false
    private(set) var currentUsername: String?
    private(set) var currentEmail: String?
    private(set) var currentFirstName: String?
    private(set) var currentLastName: String?
    private(set) var pendingLocalImportCount: Int?
    private(set) var isImportingLocalNotebook = false
    private(set) var isShowingOntologyPreloadPrompt = false
    private(set) var pendingDeepLink: DeepLinkTarget?
    private(set) var pendingInventoryDeepLink: InventoryDeepLinkTarget?
    var isShowingPushedDetail = false
    private(set) var syncProgress: SyncProgress?
    private(set) var unreadSystemNotificationCount: Int?
    private(set) var isForceOffline = false
    private(set) var appearanceOverride: AppAppearance?
    private(set) var transcriptionEngineOverride: TranscriptionEngineKind?
    private(set) var defaultSDRFSchemaOverride: String?
    @ObservationIgnored private var retryableAsyncTasks: [String: AsyncTaskRetryAction] = [:]
    @ObservationIgnored private var inFlightSyncAll: Task<Void, Error>?
    @ObservationIgnored var activeBenchScanHandler: ((String) -> Void)?
    let watchBenchSync = WatchBenchSyncManager()
    let tutorialEngine: TutorialEngine
    private(set) var pendingBenchModeInterruption: PendingBenchModeInterruption?
    var dismissBenchModeRequested = false
    private(set) var simulatedTutorialNotice: String?
    private(set) var signInPrefill: SignInPrefill?

    var isAuthenticated: Bool { deviceToken != nil && !isRestoredNotebook && !isTutorialNotebook }
    var canUseApp: Bool { activeContext != .none }
    var isStandalone: Bool { activeContext == .standalone }
    var isRestoredNotebook: Bool { activeContext.restoredNotebook != nil }
    var isTutorialNotebook: Bool { activeContext.isTutorial }
    var canExportBackup: Bool { activeContext != .none && !isTutorialNotebook }
    var canReconcileBackup: Bool { isRestoredNotebook && !isTutorialNotebook }

    var locksServerRecords: Bool { canReconcileBackup }

    func isEditableInContext(serverID: Int64?) -> Bool {
        serverID == nil || !locksServerRecords
    }
    var activeInstance: KnownInstance? { activeContext.knownInstance }
    var activeRestoredNotebook: RestoredNotebookSummary? { activeContext.restoredNotebook }
    var activeStoreURL: URL {
        storeDirectory.appendingPathComponent(activeStoreFileName)
    }
    var activeAttachmentContextKey: String {
        PendingAnnotationFileStorage.contextKey(forStoreFileName: activeStoreFileName)
    }

    private var activeStoreFileName: String {
        isTutorialNotebook
            ? TutorialNotebook.selectedStoreFileName(defaults: defaults)
            : Self.storeFileName(for: activeContext)
    }

    private(set) var modelContainer: ModelContainer
    var storeOpenFailure: AppSessionError?
    @ObservationIgnored var onRequestContainerSwap: ((ModelContainer) -> Void)?
    @ObservationIgnored private var pendingLocalImportSourceContainer: ModelContainer?
    @ObservationIgnored private(set) var isEnteringTutorial = false
    @ObservationIgnored private var preTutorialContext: ActiveContext?
    @ObservationIgnored private var preTutorialForceOffline: Bool?
    @ObservationIgnored private var preTutorialInMemoryContainer: ModelContainer?
    @ObservationIgnored private var retiredTutorialContainer: ModelContainer?
    @ObservationIgnored private var retiredContainerReleaseTask: Task<Void, Never>?
    @ObservationIgnored private var simulatedNoticeTask: Task<Void, Never>?
    private let storeDirectory: URL
    private let defaults: UserDefaults
    private let urlSession: URLSession
    private var keychain: KeychainStore
    private var apiClient: APIClient?
    private var authManager: AuthManager?
    private var pathMonitor: NWPathMonitor?
    private var lastPathStatus: NWPath.Status?
    private var transcriptionNotificationService: TranscriptionNotificationService?
    private var timeKeeperNotificationService: TimeKeeperNotificationService?
    private var asyncTaskNotificationService: AsyncTaskNotificationService?
    private let isUITesting: Bool

    private static let baseURLDefaultsKey = "cupcake.baseURL"
    private static let standaloneDefaultsKey = "cupcake.isStandalone"
    private static let currentUserIDDefaultsKey = "cupcake.currentUserID"
    private static let isStaffDefaultsKey = "cupcake.isStaff"
    private static let hasPromptedOntologyPreloadDefaultsKey = "cupcake.hasPromptedOntologyPreload"
    private static let activeContextDefaultsKey = "cupcake.activeContextIdentifier"
    private static let lastVerifiedBackupPrefix = "cupcake.lastVerifiedBackup."

    static func resolveInitialContext(defaults: UserDefaults = .standard) -> ActiveContext {
        guard let identifier = defaults.string(forKey: activeContextDefaultsKey) else { return .none }
        if identifier == "standalone" { return .standalone }
        if identifier.hasPrefix("restored:") {
            let rawID = String(identifier.dropFirst("restored:".count))
            guard let uuid = UUID(uuidString: rawID),
                  let restored = RestoredNotebookRegistry.allNotebooks(defaults: defaults).first(where: { $0.id == uuid }) else {
                return .none
            }
            return .restored(restored)
        }
        guard let uuid = UUID(uuidString: identifier),
              let instance = KnownInstanceRegistry.allInstances(defaults: defaults).first(where: { $0.id == uuid }),
              KeychainStore(account: instance.keychainAccount).load() != nil else {
            return .none
        }
        return .instance(instance)
    }

    static func storeFileName(for context: ActiveContext) -> String {
        switch context {
        case .none, .standalone:
            return "CupcakeStore.store"
        case .instance(let instance):
            return instance.storeFileName
        case .restored(let summary):
            return summary.storeFileName
        case .tutorial:
            return TutorialNotebook.storeFileName
        }
    }

    private static func keychain(for context: ActiveContext) -> KeychainStore {
        switch context {
        case .none, .standalone, .restored:
            return KeychainStore()
        case .tutorial:
            return .emptyInMemory
        case .instance(let instance):
            return KeychainStore(account: instance.keychainAccount)
        }
    }

    init(
        modelContainer: ModelContainer,
        activeContext: ActiveContext,
        isUITesting: Bool,
        storeDirectory: URL = CupcakeApp.applicationSupportDirectory,
        defaults: UserDefaults = .standard,
        urlSession: URLSession = .shared
    ) {
        self.modelContainer = modelContainer
        self.activeContext = activeContext
        self.isUITesting = isUITesting
        self.storeDirectory = storeDirectory
        self.defaults = defaults
        self.urlSession = urlSession
        self.tutorialEngine = TutorialEngine(defaults: defaults)
        self.knownInstances = KnownInstanceRegistry.allInstances(defaults: defaults)
        self.restoredNotebooks = RestoredNotebookRegistry.allNotebooks(defaults: defaults)
        self.keychain = Self.keychain(for: activeContext)
        self.tutorialEngine.attach(appSession: self)
        CachedSession.backfillProtocolClientIDsIfNeeded(in: modelContainer)
        loadActiveInstanceState()
        startMonitoringConnectivity()
        if !activeContext.isTutorial {
            watchBenchSync.activate(appSession: self)
        }
    }

    private func loadActiveInstanceState() {
        switch activeContext {
        case .none, .standalone:
            activeRestoredMetadata = nil
            currentUserID = nil
            isStaff = false
            currentUsername = nil
            currentEmail = nil
            currentFirstName = nil
            currentLastName = nil
            baseURL = nil
            deviceToken = nil
            apiClient = nil
            authManager = nil
            isForceOffline = false
            appearanceOverride = nil
            transcriptionEngineOverride = nil
            defaultSDRFSchemaOverride = nil
        case .restored(let summary):
            let storeURL = storeDirectory.appendingPathComponent(summary.storeFileName)
            activeRestoredMetadata = RestoredNotebookMetadata.load(forStoreURL: storeURL)
            let context = ModelContext(modelContainer)
            let metadata = (try? context.fetch(FetchDescriptor<InstanceMetadata>()))?.first
            currentUserID = metadata?.currentUserID
            isStaff = metadata?.isStaff ?? false
            currentUsername = metadata?.username ?? summary.sourceUsername
            currentEmail = metadata?.email
            currentFirstName = metadata?.firstName
            currentLastName = metadata?.lastName
            baseURL = nil
            deviceToken = nil
            apiClient = nil
            authManager = nil
            isForceOffline = true
            appearanceOverride = metadata?.appearanceOverrideRawValue.flatMap(AppAppearance.init(rawValue:))
            transcriptionEngineOverride = metadata?.transcriptionEngineOverrideRawValue.flatMap(TranscriptionEngineKind.init(rawValue:))
            defaultSDRFSchemaOverride = metadata?.defaultSDRFSchemaOverride
        case .tutorial:
            activeRestoredMetadata = nil
            currentUserID = nil
            isStaff = false
            currentUsername = nil
            currentEmail = nil
            currentFirstName = nil
            currentLastName = nil
            baseURL = nil
            deviceToken = nil
            let offlineClient = APIClient(baseURL: Self.placeholderBaseURL, session: urlSession)
            apiClient = offlineClient
            authManager = nil
            transcriptionNotificationService = nil
            timeKeeperNotificationService = nil
            asyncTaskNotificationService = nil
            isForceOffline = true
            Task { await offlineClient.setForceOffline(true) }
            appearanceOverride = nil
            transcriptionEngineOverride = nil
            defaultSDRFSchemaOverride = nil
        case .instance(let instance):
            activeRestoredMetadata = nil
            deviceToken = keychain.load()
            let context = ModelContext(modelContainer)
            let metadata = (try? context.fetch(FetchDescriptor<InstanceMetadata>()))?.first
            currentUserID = metadata?.currentUserID
            isStaff = metadata?.isStaff ?? false
            currentUsername = metadata?.username
            currentEmail = metadata?.email
            currentFirstName = metadata?.firstName
            currentLastName = metadata?.lastName
            isForceOffline = metadata?.isForceOffline ?? false
            appearanceOverride = metadata?.appearanceOverrideRawValue.flatMap(AppAppearance.init(rawValue:))
            transcriptionEngineOverride = metadata?.transcriptionEngineOverrideRawValue.flatMap(TranscriptionEngineKind.init(rawValue:))
            defaultSDRFSchemaOverride = metadata?.defaultSDRFSchemaOverride
            let urlString = metadata?.baseURLString ?? instance.baseURLString
            if let url = URL(string: urlString) {
                configureClient(baseURL: url)
            }
        }
    }

    private func saveActiveInstanceMetadata() {
        guard case .instance = activeContext else { return }
        let context = ModelContext(modelContainer)
        let existing = (try? context.fetch(FetchDescriptor<InstanceMetadata>()))?.first
        let metadata = existing ?? InstanceMetadata()
        if existing == nil { context.insert(metadata) }
        metadata.currentUserID = currentUserID
        metadata.isStaff = isStaff
        metadata.username = currentUsername
        metadata.email = currentEmail
        metadata.firstName = currentFirstName
        metadata.lastName = currentLastName
        metadata.baseURLString = baseURL?.absoluteString
        metadata.isForceOffline = isForceOffline
        metadata.appearanceOverrideRawValue = appearanceOverride?.rawValue
        metadata.transcriptionEngineOverrideRawValue = transcriptionEngineOverride?.rawValue
        metadata.defaultSDRFSchemaOverride = defaultSDRFSchemaOverride
        try? context.save()
    }

    func setAppearanceOverride(_ value: AppAppearance?) {
        appearanceOverride = value
        saveActiveInstanceMetadata()
    }

    func setTranscriptionEngineOverride(_ value: TranscriptionEngineKind?) {
        transcriptionEngineOverride = value
        saveActiveInstanceMetadata()
    }

    func setDefaultSDRFSchemaOverride(_ value: String?) {
        defaultSDRFSchemaOverride = value
        saveActiveInstanceMetadata()
    }

    private func startMonitoringConnectivity() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let cameBackOnline = path.status == .satisfied && self.lastPathStatus != .satisfied
                self.lastPathStatus = path.status
                if cameBackOnline {
                    await self.replayOutbox()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "cupcake.connectivity"))
        pathMonitor = monitor
    }

    func setForceOffline(_ value: Bool) async {
        guard !isRestoredNotebook, !isTutorialNotebook else { return }
        isForceOffline = value
        saveActiveInstanceMetadata()
        await apiClient?.setForceOffline(value)
        if !value {
            await replayOutbox()
        }
    }

    func replayOutbox() async {
        guard isAuthenticated, !isRestoredNotebook, !isTutorialNotebook else { return }
        await makeSyncServices().outboxSync.replayPending(onProgress: { [weak self] progress in
            self?.syncProgress = progress
        })
        syncProgress = nil
    }

    func syncAll() async throws {
        guard isAuthenticated, !isRestoredNotebook, !isTutorialNotebook else { return }
        if let inFlightSyncAll {
            return try await inFlightSyncAll.value
        }
        let task = Task {
            do {
                try await performSyncAll()
            } catch {
                await refreshSystemNotificationCount()
                throw error
            }
            await refreshSystemNotificationCount()
        }
        inFlightSyncAll = task
        defer { inFlightSyncAll = nil }
        try await task.value
    }

    func makeSystemNotificationService() -> SystemNotificationService? {
        guard isAuthenticated, let apiClient else { return nil }
        let tokenSnapshot = deviceToken
        return SystemNotificationService(apiClient: apiClient, deviceToken: { tokenSnapshot })
    }

    func refreshSystemNotificationCount() async {
        guard let service = makeSystemNotificationService() else {
            unreadSystemNotificationCount = nil
            return
        }
        do {
            unreadSystemNotificationCount = try await service.unreadCount()
        } catch SystemNotificationError.unavailable {
            unreadSystemNotificationCount = nil
        } catch {
        }
    }

    func noteSystemNotificationsChanged(unreadCount: Int) {
        unreadSystemNotificationCount = unreadCount
    }

    private func performSyncAll() async throws {
        defer { syncProgress = nil }
        let services = makeSyncServices()
        await replayOutbox()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling protocols…")
        try await services.protocolSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling sessions…")
        try await services.sessionSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling step annotations…")
        try await services.stepAnnotationSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling session annotations…")
        try await services.sessionAnnotationSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling step reagents…")
        try await services.stepReagentSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling storage locations…")
        try await services.inventorySync.refetchStorageObjects()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling reagents…")
        try await services.inventorySync.refetchReagents()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling stored reagents…")
        try await services.inventorySync.refetchStoredReagents()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling reagent actions…")
        try await services.inventorySync.refetchReagentActions()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling instruments…")
        try await services.instrumentSync.refetchInstruments()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling instrument bookings…")
        try await services.instrumentSync.refetchInstrumentUsage()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling projects…")
        try await services.projectSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling jobs…")
        try await services.instrumentJobSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling lab groups…")
        try await services.labGroupSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling table templates…")
        try await services.metadataTableTemplateSync.refetchAll()
        syncProgress = SyncProgress(direction: .pull, label: "Pulling dictation terms…")
        try await services.transcriptionTermSync.refetchAll()
        await DictationTerms.importDeviceListIfNeeded(context: modelContainer.mainContext, appSession: self)
    }

    private func configureClient(baseURL: URL) {
        self.baseURL = baseURL
        let client = APIClient(baseURL: baseURL, session: urlSession)
        apiClient = client
        unreadSystemNotificationCount = nil
        authManager = AuthManager(authService: AuthService(apiClient: client), keychain: keychain)
        transcriptionNotificationService = nil
        timeKeeperNotificationService = nil
        asyncTaskNotificationService = nil
        if isForceOffline {
            Task { await client.setForceOffline(true) }
        }
    }

    func transcriptionEvents() async -> AsyncStream<TranscriptionNotificationService.Event> {
        guard !isTutorialNotebook, let client = apiClient else {
            return AsyncStream { $0.finish() }
        }
        let tokenSnapshot = deviceToken
        let service = transcriptionNotificationService ?? TranscriptionNotificationService(apiClient: client, deviceToken: { tokenSnapshot })
        transcriptionNotificationService = service
        return await service.subscribe()
    }

    func timeKeeperEvents() async -> AsyncStream<TimeKeeperNotificationService.Event> {
        guard !isTutorialNotebook, let client = apiClient else {
            return AsyncStream { $0.finish() }
        }
        let tokenSnapshot = deviceToken
        let service = timeKeeperNotificationService ?? TimeKeeperNotificationService(apiClient: client, deviceToken: { tokenSnapshot })
        timeKeeperNotificationService = service
        return await service.subscribe()
    }

    func asyncTaskEvents() async -> AsyncStream<AsyncTaskNotificationService.Event> {
        guard !isTutorialNotebook, let client = apiClient else {
            return AsyncStream { $0.finish() }
        }
        let tokenSnapshot = deviceToken
        let service = asyncTaskNotificationService ?? AsyncTaskNotificationService(apiClient: client, deviceToken: { tokenSnapshot })
        asyncTaskNotificationService = service
        return await service.subscribe()
    }

    func recordRetryAction(_ action: AsyncTaskRetryAction, forTaskID taskID: String) {
        retryableAsyncTasks[taskID] = action
    }

    func retryAction(forTaskID taskID: String) -> AsyncTaskRetryAction? {
        retryableAsyncTasks[taskID]
    }

    private func persistActiveContext() {
        switch activeContext {
        case .none:
            defaults.removeObject(forKey: Self.activeContextDefaultsKey)
        case .standalone:
            defaults.set("standalone", forKey: Self.activeContextDefaultsKey)
        case .instance(let instance):
            defaults.set(instance.id.uuidString, forKey: Self.activeContextDefaultsKey)
        case .restored(let summary):
            defaults.set("restored:\(summary.id.uuidString)", forKey: Self.activeContextDefaultsKey)
        case .tutorial:
            return
        }
    }

    func reportSimulatedTutorialAction(_ detail: String) {
        guard isTutorialNotebook else { return }
        simulatedTutorialNotice = "Simulated in tutorial: \(detail)"
        simulatedNoticeTask?.cancel()
        simulatedNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.simulatedTutorialNotice = nil
        }
    }

    func enterTutorial(seedURL: URL? = nil, bundle: Bundle = .main) async throws {
        if isTutorialNotebook { return }
        guard !isEnteringTutorial, !NamespaceRegistry.shared.hasOtherWindowInTutorial(than: self) else {
            throw TutorialEngineError.tutorialOpenInAnotherWindow
        }
        isEnteringTutorial = true
        defer { isEnteringTutorial = false }
        retiredContainerReleaseTask?.cancel()
        retiredContainerReleaseTask = nil
        retiredTutorialContainer = nil
        let savedContext = activeContext
        let savedForceOffline = isForceOffline
        let (container, _) = try TutorialNotebook.prepare(
            seedURL: seedURL, storeDirectory: storeDirectory, bundle: bundle, defaults: defaults
        )
        await apiClient?.setForceOffline(true)
        preTutorialContext = savedContext
        preTutorialForceOffline = savedForceOffline
        preTutorialInMemoryContainer = isUITesting ? modelContainer : nil
        keychain = .emptyInMemory
        activeContext = .tutorial
        modelContainer = container
        loadActiveInstanceState()
        if let client = apiClient {
            await client.setForceOffline(true)
        }
        onRequestContainerSwap?(container)
    }

    func resetTutorial(seedURL: URL? = nil, bundle: Bundle = .main) async throws {
        let (container, _) = try TutorialNotebook.prepare(
            seedURL: seedURL, storeDirectory: storeDirectory, bundle: bundle, defaults: defaults, forceReset: true
        )
        TutorialNotebook.clearProgress(defaults: defaults)
        if isTutorialNotebook {
            let previousContainer = modelContainer
            modelContainer = container
            loadActiveInstanceState()
            if let client = apiClient {
                await client.setForceOffline(true)
            }
            swapTutorialContainer(to: container, retaining: previousContainer)
        }
    }

    func exitTutorial() async {
        guard isTutorialNotebook else { return }
        let target = preTutorialContext ?? .none
        let savedForceOffline = preTutorialForceOffline ?? false
        let container: ModelContainer
        if isUITesting, let preserved = preTutorialInMemoryContainer {
            container = preserved
        } else {
            guard let opened = openStoreForNavigation(Self.storeFileName(for: target)) else { return }
            container = opened
        }
        let previousContainer = modelContainer
        simulatedNoticeTask?.cancel()
        simulatedTutorialNotice = nil
        preTutorialContext = nil
        preTutorialForceOffline = nil
        preTutorialInMemoryContainer = nil
        keychain = Self.keychain(for: target)
        activeContext = target
        modelContainer = container
        loadActiveInstanceState()
        if case .instance = target {
            isForceOffline = savedForceOffline
            await apiClient?.setForceOffline(savedForceOffline)
        } else if case .standalone = target {
            isForceOffline = savedForceOffline
        }
        swapTutorialContainer(to: container, retaining: previousContainer)
    }

    private func swapTutorialContainer(to container: ModelContainer, retaining previousContainer: ModelContainer) {
        retiredContainerReleaseTask?.cancel()
        if let onRequestContainerSwap {
            retiredTutorialContainer = previousContainer
            onRequestContainerSwap(container)
            retiredContainerReleaseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(750))
                guard !Task.isCancelled else { return }
                if self?.retiredTutorialContainer === previousContainer {
                    self?.retiredTutorialContainer = nil
                }
            }
        } else {
            retiredTutorialContainer = nil
        }
    }

    func currentAPIClientForceOfflineState() async -> Bool {
        guard let apiClient else { return isForceOffline }
        return await apiClient.isForceOffline
    }

    func switchToRestoredNotebook(_ summary: RestoredNotebookSummary) {
        guard let container = openStoreForNavigation(summary.storeFileName) else { return }
        keychain = Self.keychain(for: .restored(summary))
        if !restoredNotebooks.contains(where: { $0.id == summary.id }) {
            RestoredNotebookRegistry.add(summary)
            restoredNotebooks = RestoredNotebookRegistry.allNotebooks()
        }
        activeContext = .restored(summary)
        modelContainer = container
        persistActiveContext()
        loadActiveInstanceState()
        Task { @MainActor [onRequestContainerSwap] in
            onRequestContainerSwap?(container)
        }
    }

    func registerRestoredNotebook(_ summary: RestoredNotebookSummary, openImmediately: Bool) {
        RestoredNotebookRegistry.add(summary)
        restoredNotebooks = RestoredNotebookRegistry.allNotebooks()
        if openImmediately {
            switchToRestoredNotebook(summary)
        }
    }

    func refreshRestoredNotebookMetadata(_ updated: RestoredNotebookMetadata) {
        RestoredNotebookRegistry.add(updated.summary)
        restoredNotebooks = RestoredNotebookRegistry.allNotebooks()
        if activeContext.restoredNotebook?.id == updated.id {
            activeContext = .restored(updated.summary)
            activeRestoredMetadata = updated
        }
    }

    func removeRestoredNotebook(_ summary: RestoredNotebookSummary) {
        guard !NamespaceRegistry.shared.hasOtherWindow(forRestoredNotebookID: summary.id, than: self) else {
            storeOpenFailure = .storeInUse
            return
        }
        if activeContext.restoredNotebook?.id == summary.id {
            leaveActiveInstance()
            guard activeContext.restoredNotebook?.id != summary.id else { return }
        }
        RestoredNotebookRegistry.removeNotebookFiles(
            summary: summary,
            storeDirectory: CupcakeApp.applicationSupportDirectory
        )
        BenchChecklistStore.shared.clearContext(summary.attachmentContextKey)
        restoredNotebooks = RestoredNotebookRegistry.allNotebooks()
    }

    func lastVerifiedBackupDate(forStoreFileName storeFileName: String? = nil) -> Date? {
        let name = storeFileName ?? Self.storeFileName(for: activeContext)
        let timestamp = UserDefaults.standard.double(forKey: Self.lastVerifiedBackupPrefix + name)
        return timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil
    }

    func recordVerifiedBackupDate(_ date: Date = Date(), forStoreFileName storeFileName: String? = nil) {
        let name = storeFileName ?? Self.storeFileName(for: activeContext)
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: Self.lastVerifiedBackupPrefix + name)
    }

    private func resolveOrCreateInstance(baseURLString: String, userID: Int64, usernames: [String]) -> KnownInstance {
        if var existing = KnownInstance.account(in: knownInstances, baseURLString: baseURLString, userID: userID, usernames: usernames) {
            existing.userID = userID
            return existing
        }
        let label = URL(string: baseURLString)?.host ?? baseURLString
        return KnownInstance(label: label, baseURLString: baseURLString, userID: userID)
    }

    func hasStoredSignIn(for instance: KnownInstance) -> Bool {
        KeychainStore(account: instance.keychainAccount).load() != nil
    }

    func consumeSignInPrefill() -> SignInPrefill? {
        defer { signInPrefill = nil }
        return signInPrefill
    }

    private func revokeQuietly(_ token: String, baseURL: URL) {
        let service = AuthService(apiClient: APIClient(baseURL: baseURL, session: urlSession))
        Task { try? await service.revokeDeviceToken(token) }
    }

    private func completeSignIn(
        serverURLString: String,
        url: URL,
        deviceToken: DeviceTokenDTO,
        user: AuthUserDTO,
        typedUsername: String?
    ) throws {
        let userID = Int64(deviceToken.user)
        let usernames = [typedUsername, user.username].compactMap { $0 }
        let instance = resolveOrCreateInstance(baseURLString: serverURLString, userID: userID, usernames: usernames)
        let instanceKeychain = Self.keychain(for: .instance(instance))
        let replacedToken = instanceKeychain.load()
        let container: ModelContainer
        do {
            container = try openStore(instance.storeFileName)
            try instanceKeychain.save(deviceToken.token)
        } catch {
            revokeQuietly(deviceToken.token, baseURL: url)
            throw error
        }
        if let replacedToken, replacedToken != deviceToken.token {
            revokeQuietly(replacedToken, baseURL: url)
        }
        keychain = instanceKeychain
        configureClient(baseURL: url)
        pendingLocalImportSourceContainer = modelContainer
        commitActiveInstance(instance, container: container)
        currentUserID = userID
        isStaff = user.isStaff
        currentUsername = user.username
        currentEmail = user.email
        currentFirstName = user.firstName
        currentLastName = user.lastName
        saveActiveInstanceMetadata()
        recordSuccessfulSignIn(for: instance, username: user.username)
    }

    private func recordSuccessfulSignIn(for instance: KnownInstance, username: String?) {
        var updated = instance
        if let username {
            updated.lastUsername = username
        }
        updated.lastSignedInAt = Date()
        if let index = knownInstances.firstIndex(where: { $0.id == instance.id }) {
            knownInstances[index] = updated
        }
        if activeContext.knownInstance?.id == instance.id {
            activeContext = .instance(updated)
        }
        KnownInstanceRegistry.update(updated)
    }

    private func openStore(_ fileName: String) throws -> ModelContainer {
        do {
            let inMemory = isUITesting && fileName != TutorialNotebook.storeFileName
            return try CupcakeApp.makeCupcakeStore(storeFileName: fileName, inMemoryOnly: inMemory, storeDirectory: storeDirectory)
        } catch {
            throw AppSessionError.storeUnavailable(fileName)
        }
    }

    private func openStoreForNavigation(_ fileName: String) -> ModelContainer? {
        do {
            return try openStore(fileName)
        } catch {
            storeOpenFailure = .storeUnavailable(fileName)
            return nil
        }
    }

    func backupReplayService(for instance: KnownInstance) -> BackupReplayService? {
        guard let url = URL(string: instance.baseURLString) else { return nil }
        let token: String?
        if case .instance(let active) = activeContext, active.id == instance.id {
            token = deviceToken
        } else {
            token = KeychainStore(account: instance.keychainAccount).load()
        }
        return BackupReplayService(apiClient: APIClient(baseURL: url, session: urlSession), deviceToken: { token })
    }

    func activeBackupReplayService() -> BackupReplayService? {
        guard case .instance(let instance) = activeContext, isAuthenticated, !isForceOffline else { return nil }
        return backupReplayService(for: instance)
    }

    func switchToInstance(_ instance: KnownInstance) {
        guard hasStoredSignIn(for: instance) else {
            signInPrefill = SignInPrefill(serverURLString: instance.baseURLString, username: instance.lastUsername ?? "")
            return
        }
        guard let container = openStoreForNavigation(instance.storeFileName) else { return }
        keychain = Self.keychain(for: .instance(instance))
        if let url = URL(string: instance.baseURLString) {
            configureClient(baseURL: url)
        }
        commitActiveInstance(instance, container: container)
    }

    private func commitActiveInstance(_ instance: KnownInstance, container: ModelContainer) {
        if !knownInstances.contains(where: { $0.id == instance.id }) {
            knownInstances.append(instance)
            KnownInstanceRegistry.add(instance)
        }
        activeContext = .instance(instance)
        modelContainer = container
        persistActiveContext()
        loadActiveInstanceState()
        Task { @MainActor [onRequestContainerSwap] in
            onRequestContainerSwap?(container)
        }
    }

    func leaveActiveInstance() {
        guard let container = isUITesting ? modelContainer : openStoreForNavigation("CupcakeStore.store") else { return }
        activeContext = .none
        keychain = Self.keychain(for: .none)
        modelContainer = container
        persistActiveContext()
        loadActiveInstanceState()
        onRequestContainerSwap?(container)
    }

    func signOutActiveInstance() async {
        guard case .instance = activeContext else { return }
        await authManager?.signOut()
        deviceToken = nil
        unreadSystemNotificationCount = nil
        currentUserID = nil
        isStaff = false
        currentUsername = nil
        currentEmail = nil
        currentFirstName = nil
        currentLastName = nil
        saveActiveInstanceMetadata()
    }

    func removeInstance(_ instance: KnownInstance) {
        guard !NamespaceRegistry.shared.hasOtherWindow(for: instance.id, than: self) else {
            storeOpenFailure = .storeInUse
            return
        }
        if activeContext.knownInstance?.id == instance.id {
            leaveActiveInstance()
            guard activeContext.knownInstance?.id != instance.id else { return }
        }
        knownInstances.removeAll { $0.id == instance.id }
        KnownInstanceRegistry.remove(id: instance.id)
        let instanceKeychain = KeychainStore(account: instance.keychainAccount)
        if let token = instanceKeychain.load(), let url = URL(string: instance.baseURLString) {
            let service = AuthService(apiClient: APIClient(baseURL: url, session: urlSession))
            Task { try? await service.revokeDeviceToken(token) }
        }
        instanceKeychain.delete()
        let storeURL = CupcakeApp.applicationSupportDirectory.appendingPathComponent(instance.storeFileName)
        NotebookStoreUpdates.removeStoreFiles(at: storeURL)
        let contextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: instance.storeFileName)
        PendingAnnotationFileStorage.removeContext(contextKey)
        BenchChecklistStore.shared.clearContext(contextKey)
    }

    func hasUnsyncedOutboxEntries(for instance: KnownInstance) -> Bool {
        let container: ModelContainer
        if activeContext.knownInstance?.id == instance.id {
            container = modelContainer
        } else {
            guard let opened = try? openStore(instance.storeFileName) else { return true }
            container = opened
        }
        let context = ModelContext(container)
        guard let count = try? context.fetchCount(FetchDescriptor<OutboxEntry>()) else { return true }
        return count > 0
    }

    func signIn(serverURLString: String, username: String, password: String) async throws {
        guard let url = URL(string: serverURLString) else {
            throw AppSessionError.invalidServerURL
        }
        let result = try await signInManager(baseURL: url).signIn(username: username, password: password, deviceLabel: Self.deviceLabel)
        try completeSignIn(
            serverURLString: serverURLString,
            url: url,
            deviceToken: result.deviceToken,
            user: result.user,
            typedUsername: username
        )
    }

    private func signInManager(baseURL: URL) -> AuthManager {
        AuthManager(authService: AuthService(apiClient: APIClient(baseURL: baseURL, session: urlSession)), keychain: .emptyInMemory)
    }

    func refreshProfile() async {
        guard let currentUserID else { return }
        guard let profile = try? await makeSyncServices().userProfileSync.fetchProfile(userID: currentUserID) else { return }
        currentUsername = profile.username
        currentEmail = profile.email
        currentFirstName = profile.firstName
        currentLastName = profile.lastName
        isStaff = profile.isStaff
        saveActiveInstanceMetadata()
    }

    func updateProfile(firstName: String?, lastName: String?, email: String?, currentPassword: String?) async throws {
        let profile = try await makeSyncServices().userProfileSync.updateProfile(
            firstName: firstName,
            lastName: lastName,
            email: email,
            currentPassword: currentPassword
        )
        currentUsername = profile.username
        currentEmail = profile.email
        currentFirstName = profile.firstName
        currentLastName = profile.lastName
        saveActiveInstanceMetadata()
    }

    func changePassword(currentPassword: String, newPassword: String, confirmPassword: String) async throws {
        try await makeSyncServices().userProfileSync.changePassword(
            currentPassword: currentPassword,
            newPassword: newPassword,
            confirmPassword: confirmPassword
        )
    }

    func checkForLocalRecordsToImport() async {
        let container = pendingLocalImportSourceContainer ?? modelContainer
        let count = (try? await makeSyncServices(using: container).localNotebookImportSync.countLocalOnlyRecords()) ?? 0
        if count > 0 {
            pendingLocalImportCount = count
        } else {
            pendingLocalImportSourceContainer = nil
        }
    }

    func importLocalNotebook() async {
        isImportingLocalNotebook = true
        let container = pendingLocalImportSourceContainer ?? modelContainer
        defer {
            isImportingLocalNotebook = false
            pendingLocalImportCount = nil
            pendingLocalImportSourceContainer = nil
        }
        let sourceContextKey = pendingLocalImportSourceContainer != nil
            ? PendingAnnotationFileStorage.contextKey(forStoreFileName: Self.storeFileName(for: .standalone))
            : nil
        let sourceServices = makeSyncServices(using: container, attachmentContextKey: sourceContextKey)
        await sourceServices.localNotebookImportSync.importAll()
        if let sourceContextKey, sourceContextKey != activeAttachmentContextKey {
            let standaloneSessions = BenchChecklistStore.shared.sessions(for: sourceContextKey)
            for (sessionIDString, progress) in standaloneSessions {
                if let sessionUUID = UUID(uuidString: sessionIDString) {
                    BenchChecklistStore.shared.mergeProgress(
                        progress,
                        into: sessionUUID,
                        contextKey: activeAttachmentContextKey
                    )
                }
            }
        }
        await sourceServices.outboxSync.replayPending(onProgress: { [weak self] progress in
            self?.syncProgress = progress
        })
        syncProgress = nil
        try? await syncAll()
    }

    func dismissLocalImportPrompt() {
        pendingLocalImportCount = nil
    }

    func checkForOntologyPreloadPrompt() {
        guard !UserDefaults.standard.bool(forKey: Self.hasPromptedOntologyPreloadDefaultsKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.hasPromptedOntologyPreloadDefaultsKey)
        isShowingOntologyPreloadPrompt = true
    }

    func dismissOntologyPreloadPrompt() {
        isShowingOntologyPreloadPrompt = false
    }

    func handleDeepLink(_ url: URL) {
        if url.isFileURL && url.pathExtension.lowercased() == "cupcakebackup" {
            pendingRestoreFileURL = url
            return
        }
        guard let payload = CupcakeScanPayloadParser.parse(url.absoluteString) else { return }
        if activeBenchScanHandler != nil {
            switch payload {
            case .storedReagent, .storageObject, .instrument, .benchAction, .barcode:
                pendingBenchModeInterruption = PendingBenchModeInterruption(rawPayload: url.absoluteString, payload: payload)
                return
            case .sessionAnnotation:
                break
            }
        }
        switch payload {
        case .sessionAnnotation(let sessionServerID, let annotationServerID):
            let context = ModelContext(modelContainer)
            guard let session = try? context.fetch(
                FetchDescriptor<CachedSession>(predicate: #Predicate { $0.serverID == sessionServerID })
            ).first else { return }
            pendingDeepLink = DeepLinkTarget(sessionClientID: session.clientID, annotationServerID: annotationServerID)
        case .storedReagent(let serverID, let storageObjectServerID):
            pendingInventoryDeepLink = .storedReagent(serverID: serverID, storageObjectServerID: storageObjectServerID)
        case .storageObject(let serverID):
            pendingInventoryDeepLink = .storageObject(serverID: serverID)
        case .instrument(let serverID):
            pendingInventoryDeepLink = .instrument(serverID: serverID)
        case .benchAction, .barcode:
            break
        }
    }

    func routeInventoryDeepLink(_ target: InventoryDeepLinkTarget) {
        pendingInventoryDeepLink = target
    }

    func resolvePendingBenchModeInterruption(openResource: Bool) {
        guard let pending = pendingBenchModeInterruption else { return }
        pendingBenchModeInterruption = nil
        if openResource {
            dismissBenchModeRequested = true
            switch pending.payload {
            case .storedReagent(let serverID, let storageObjectServerID):
                pendingInventoryDeepLink = .storedReagent(serverID: serverID, storageObjectServerID: storageObjectServerID)
            case .storageObject(let serverID):
                pendingInventoryDeepLink = .storageObject(serverID: serverID)
            case .instrument(let serverID):
                pendingInventoryDeepLink = .instrument(serverID: serverID)
            case .benchAction, .barcode, .sessionAnnotation:
                break
            }
        } else {
            activeBenchScanHandler?(pending.rawPayload)
        }
    }

    func consumeDeepLink() -> DeepLinkTarget? {
        defer { pendingDeepLink = nil }
        return pendingDeepLink
    }

    func consumeInventoryDeepLink() -> InventoryDeepLinkTarget? {
        defer { pendingInventoryDeepLink = nil }
        return pendingInventoryDeepLink
    }

    func signInWithORCID(serverURLString: String) async throws {
        guard let url = URL(string: serverURLString) else {
            throw AppSessionError.invalidServerURL
        }
        let authManager = signInManager(baseURL: url)
        let loginURL = authManager.orcidLoginURL()
        let callbackURL = try await presentORCIDSession(url: loginURL)

        guard
            let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
            let authCode = components.queryItems?.first(where: { $0.name == "auth_code" })?.value
        else {
            let errorMessage = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "error" })?.value
            throw AppSessionError.orcidSignInFailed(errorMessage ?? "No auth code returned")
        }

        let result = try await authManager.completeORCIDSignIn(authCode: authCode, deviceLabel: Self.deviceLabel)
        try completeSignIn(
            serverURLString: serverURLString,
            url: url,
            deviceToken: result.deviceToken,
            user: result.user,
            typedUsername: nil
        )
    }

    private var activeORCIDSession: ASWebAuthenticationSession?
    private var activeORCIDContextProvider: ORCIDPresentationContextProvider?

    private func presentORCIDSession(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let contextProvider = ORCIDPresentationContextProvider()
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "cupcake") { [weak self] callbackURL, error in
                self?.activeORCIDSession = nil
                self?.activeORCIDContextProvider = nil
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: error ?? AppSessionError.orcidSignInFailed("Cancelled"))
                }
            }
            session.presentationContextProvider = contextProvider
            activeORCIDSession = session
            activeORCIDContextProvider = contextProvider
            let started = session.start()
            if !started {
                activeORCIDSession = nil
                activeORCIDContextProvider = nil
                continuation.resume(throwing: AppSessionError.orcidSignInFailed("ASWebAuthenticationSession.start() returned false"))
            }
        }
    }

    func signOut() async {
        await signOutActiveInstance()
        leaveActiveInstance()
    }

    func continueOffline() {
        guard let container = isUITesting ? modelContainer : openStoreForNavigation("CupcakeStore.store") else { return }
        activeContext = .standalone
        modelContainer = container
        keychain = Self.keychain(for: .standalone)
        persistActiveContext()
        loadActiveInstanceState()
        onRequestContainerSwap?(container)
    }

    func exitStandalone() {
        leaveActiveInstance()
    }

    func makeSyncServices() -> SyncServices {
        makeSyncServices(using: modelContainer)
    }

    func makeSyncServices(for instance: KnownInstance) -> SyncServices? {
        guard let url = URL(string: instance.baseURLString) else { return nil }
        let token: String?
        if case .instance(let active) = activeContext, active.id == instance.id {
            token = deviceToken
        } else {
            token = KeychainStore(account: instance.keychainAccount).load()
        }
        guard let token, let container = try? openStore(instance.storeFileName) else { return nil }
        return makeSyncServices(
            using: container,
            attachmentContextKey: PendingAnnotationFileStorage.contextKey(forStoreFileName: instance.storeFileName),
            client: APIClient(baseURL: url, session: urlSession),
            token: token
        )
    }

    private func makeSyncServices(
        using container: ModelContainer,
        attachmentContextKey explicitContextKey: String? = nil,
        client explicitClient: APIClient? = nil,
        token explicitToken: String? = nil
    ) -> SyncServices {
        let client = explicitClient ?? apiClient ?? APIClient(baseURL: Self.placeholderBaseURL, session: urlSession)
        let tokenSnapshot = explicitClient == nil ? deviceToken : explicitToken
        let protocolSync = ProtocolSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let sessionSync = SessionSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let stepReagentSync = StepReagentSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let attachmentContextKey = explicitContextKey ?? PendingAnnotationFileStorage.contextKey(forStoreFileName: activeStoreFileName)
        let stepAnnotationSync = StepAnnotationSyncService(
            modelContainer: container,
            apiClient: client,
            deviceToken: { tokenSnapshot },
            attachmentContextKey: attachmentContextKey
        )
        let inventorySync = InventorySyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let instrumentSync = InstrumentSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let projectSync = ProjectSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let instrumentJobSync = InstrumentJobSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let labGroupSync = LabGroupSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let metadataTableTemplateSync = MetadataTableTemplateSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let instrumentJobAnnotationSync = InstrumentJobAnnotationSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot }, instrumentJobSync: instrumentJobSync, instrumentSync: instrumentSync)
        let metadataColumnSync = MetadataColumnSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let metadataColumnTemplateSync = MetadataColumnTemplateSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let favouriteMetadataOptionSync = FavouriteMetadataOptionSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let annotationFolderSync = AnnotationFolderSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let sessionAnnotationSync = SessionAnnotationSyncService(
            modelContainer: container,
            apiClient: client,
            deviceToken: { tokenSnapshot },
            attachmentContextKey: attachmentContextKey
        )
        let timeKeeperSync = TimeKeeperSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let transcriptionTermSync = TranscriptionTermSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let instrumentJobNoteSync = InstrumentJobNoteSyncService(
            modelContainer: container,
            apiClient: client,
            deviceToken: { tokenSnapshot },
            attachmentContextKey: attachmentContextKey
        )
        let metadataTableSync = MetadataTableSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let outboxSync = OutboxService(
            modelContainer: container,
            protocolSync: protocolSync,
            sessionSync: sessionSync,
            stepReagentSync: stepReagentSync,
            stepAnnotationSync: stepAnnotationSync,
            sessionAnnotationSync: sessionAnnotationSync,
            inventorySync: inventorySync,
            instrumentSync: instrumentSync,
            projectSync: projectSync,
            instrumentJobSync: instrumentJobSync,
            timeKeeperSync: timeKeeperSync,
            favouriteMetadataOptionSync: favouriteMetadataOptionSync,
            metadataColumnSync: metadataColumnSync,
            metadataTableSync: metadataTableSync,
            transcriptionTermSync: transcriptionTermSync,
            instrumentJobNoteSync: instrumentJobNoteSync,
            onAttachLocalSDRFEvent: { event in
                await LocalSDRFAttachCoordinator.handleEvent(
                    event,
                    store: .shared,
                    metadataColumnSync: metadataColumnSync,
                    modelContainer: container
                )
            },
            holdsAttachLocalSDRF: ProcessInfo.processInfo.arguments.contains("--ui-testing-hold-sdrf-attach")
        )
        let localNotebookImportSync = LocalNotebookImportService(modelContainer: container, outboxSync: outboxSync)
        let maintenanceLogSync = MaintenanceLogSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let stepVariationSync = StepVariationSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let protocolRatingSync = ProtocolRatingSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let storedReagentAnnotationSync = StoredReagentAnnotationSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let reagentSubscriptionSync = ReagentSubscriptionSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let samplePoolSync = SamplePoolSyncService(modelContainer: container, apiClient: client, deviceToken: { tokenSnapshot })
        let ontologySearchSync = OnlineOntologySearchService(metadataColumnSync: metadataColumnSync)
        let userProfileSync = UserProfileSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let deviceTokenSync = DeviceTokenSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let asyncTaskSync = AsyncTaskSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let protocolsIOAccountSync = ProtocolsIOAccountSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let protocolsIOBrowseSync = ProtocolsIOBrowseSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let protocolsIOExportSync = ProtocolsIOExportSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let vocabularySync = VocabularySyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let metadataToolsSync = MetadataToolsSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        let instrumentManagementSync = InstrumentManagementSyncService(apiClient: client, deviceToken: { tokenSnapshot })
        return SyncServices(
            protocolSync: protocolSync,
            sessionSync: sessionSync,
            stepAnnotationSync: stepAnnotationSync,
            sessionAnnotationSync: sessionAnnotationSync,
            inventorySync: inventorySync,
            instrumentSync: instrumentSync,
            stepReagentSync: stepReagentSync,
            projectSync: projectSync,
            instrumentJobSync: instrumentJobSync,
            labGroupSync: labGroupSync,
            metadataTableTemplateSync: metadataTableTemplateSync,
            instrumentJobAnnotationSync: instrumentJobAnnotationSync,
            metadataColumnSync: metadataColumnSync,
            metadataColumnTemplateSync: metadataColumnTemplateSync,
            favouriteMetadataOptionSync: favouriteMetadataOptionSync,
            annotationFolderSync: annotationFolderSync,
            outboxSync: outboxSync,
            localNotebookImportSync: localNotebookImportSync,
            timeKeeperSync: timeKeeperSync,
            maintenanceLogSync: maintenanceLogSync,
            stepVariationSync: stepVariationSync,
            protocolRatingSync: protocolRatingSync,
            storedReagentAnnotationSync: storedReagentAnnotationSync,
            reagentSubscriptionSync: reagentSubscriptionSync,
            samplePoolSync: samplePoolSync,
            metadataTableSync: metadataTableSync,
            ontologySearchSync: ontologySearchSync,
            userProfileSync: userProfileSync,
            deviceTokenSync: deviceTokenSync,
            asyncTaskSync: asyncTaskSync,
            protocolsIOAccountSync: protocolsIOAccountSync,
            protocolsIOBrowseSync: protocolsIOBrowseSync,
            protocolsIOExportSync: protocolsIOExportSync,
            vocabularySync: vocabularySync,
            transcriptionTermSync: transcriptionTermSync,
            instrumentJobNoteSync: instrumentJobNoteSync,
            metadataToolsSync: metadataToolsSync,
            instrumentManagementSync: instrumentManagementSync
        )
    }

    private static let placeholderBaseURL = URL(string: "https://cupcake.invalid/api/v1/")!

    static func resetPersistedStateForUITesting() {
        UserDefaults.standard.removeObject(forKey: baseURLDefaultsKey)
        UserDefaults.standard.removeObject(forKey: standaloneDefaultsKey)
        UserDefaults.standard.removeObject(forKey: currentUserIDDefaultsKey)
        UserDefaults.standard.removeObject(forKey: isStaffDefaultsKey)
        UserDefaults.standard.removeObject(forKey: activeContextDefaultsKey)
        UserDefaults.standard.removeObject(forKey: hasPromptedOntologyPreloadDefaultsKey)
        UserDefaults.standard.removeObject(forKey: "ontologyBrowserEnabledOffline")
        UserDefaults.standard.removeObject(forKey: "ontologyBrowserEnabledOnline")
        TutorialNotebook.clearProgress()
        TutorialNotebook.removeSelectedForUITesting()
        KnownInstanceRegistry.removeAll()
        for restored in RestoredNotebookRegistry.allNotebooks() {
            RestoredNotebookRegistry.remove(id: restored.id)
        }
        KeychainStore().delete()
    }

    static func suppressOntologyPreloadPromptForUITesting() {
        UserDefaults.standard.set(true, forKey: hasPromptedOntologyPreloadDefaultsKey)
    }

    private static var deviceLabel: String {
        if let override = ProcessInfo.processInfo.environment["CUPCAKE_UI_TEST_DEVICE_LABEL"], !override.isEmpty {
            return override
        }
        #if os(iOS)
        return "Cupcake iOS (\(ProcessInfo.processInfo.hostName))"
        #else
        return "Cupcake Mac (\(ProcessInfo.processInfo.hostName))"
        #endif
    }
}

enum AppSessionError: LocalizedError {
    case invalidServerURL
    case storeUnavailable(String)
    case storeInUse
    case orcidSignInFailed(String)

    var errorDescription: String? {
        switch self {
        case .storeUnavailable(let fileName):
            "Cupcake couldn’t open the local notebook (\(fileName)). Your notebook has been kept on this device."
        case .storeInUse:
            "Close this notebook in your other Cupcake windows before forgetting it."
        case .invalidServerURL:
            "That server URL doesn't look valid."
        case .orcidSignInFailed(let reason):
            reason
        }
    }
}
