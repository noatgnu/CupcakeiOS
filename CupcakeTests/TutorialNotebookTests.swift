import CryptoKit
import CupcakeAuth
import CupcakeModels
import CupcakeNetworking
import Foundation
import SQLite3
import SwiftData
import Testing

@testable import Cupcake

private final class RecordingURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var recordedURLs: [URL] = []

    static func reset() {
        lock.lock()
        recordedURLs = []
        lock.unlock()
    }

    static func requestCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return recordedURLs.count
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        if let url = request.url {
            Self.lock.lock()
            Self.recordedURLs.append(url)
            Self.lock.unlock()
        }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}

@MainActor
struct TutorialNotebookTests {
    private func makeIsolatedEnvironment() throws -> (root: URL, defaults: UserDefaults, suiteName: String) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake-tutorial-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "cupcake.tutorial.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (root, defaults, suiteName)
    }

    private func makeRecordingURLSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RecordingURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func hashDirectory(_ url: URL) throws -> String {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return "MISSING" }
        var hasher = SHA256()
        let keys: [URLResourceKey] = [.isRegularFileKey]
        let enumerator = files.enumerator(at: url, includingPropertiesForKeys: keys)
        var relativePaths: [String] = []
        while let fileURL = enumerator?.nextObject() as? URL {
            let values = try fileURL.resourceValues(forKeys: Set(keys))
            if values.isRegularFile == true {
                let rel = fileURL.path.replacingOccurrences(of: url.path, with: "")
                relativePaths.append(rel)
            }
        }
        for rel in relativePaths.sorted() {
            hasher.update(data: Data(rel.utf8))
            let fileURL = URL(fileURLWithPath: url.path + rel)
            hasher.update(data: try Data(contentsOf: fileURL))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private struct StoreReadError: Error {
        let message: String
    }

    private func hashStoreContents(storeURL: URL) throws -> String {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(storeURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw StoreReadError(message: String(cString: sqlite3_errmsg(db)))
        }
        func rows(_ sql: String, _ body: (OpaquePointer) -> Void) throws {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw StoreReadError(message: String(cString: sqlite3_errmsg(db)))
            }
            while sqlite3_step(statement) == SQLITE_ROW { body(statement) }
        }
        var tables: [String] = []
        try rows(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT IN ('Z_METADATA', 'Z_MODELCACHE') ORDER BY name"
        ) { tables.append(String(cString: sqlite3_column_text($0, 0))) }
        var hasher = SHA256()
        for table in tables {
            hasher.update(data: Data("table \(table)\n".utf8))
            try rows("SELECT * FROM \"\(table)\" ORDER BY 1") { statement in
                for column in 0..<sqlite3_column_count(statement) {
                    let count = Int(sqlite3_column_bytes(statement, column))
                    if sqlite3_column_type(statement, column) == SQLITE_NULL {
                        hasher.update(data: Data("NULL|".utf8))
                    } else if let bytes = sqlite3_column_blob(statement, column) {
                        hasher.update(data: Data(bytes: bytes, count: count))
                        hasher.update(data: Data("|".utf8))
                    } else {
                        hasher.update(data: Data("EMPTY|".utf8))
                    }
                }
                hasher.update(data: Data("\n".utf8))
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func bundledSeedURLOrFallback() throws -> URL {
        if let bundled = TutorialNotebook.bundledSeedURL() {
            return bundled
        }
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let fallback = repoRoot
            .appendingPathComponent("Cupcake", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("Tutorial", isDirectory: true)
            .appendingPathComponent("tutorial-seed-v1.cupcakebackup")
        #expect(FileManager.default.fileExists(atPath: fallback.path))
        return fallback
    }

    @Test func bundledSeedExistsInMainAppBundle() {
        #expect(TutorialNotebook.bundledSeedURL() != nil)
    }

    @Test func seedUpgradeSelectsAValidatedGenerationAndFailedUpgradeKeepsIt() throws {
        let env = try makeIsolatedEnvironment()
        var generatedNames: [String] = []
        defer {
            for name in generatedNames {
                PendingAnnotationFileStorage.removeContext(PendingAnnotationFileStorage.contextKey(forStoreFileName: name))
            }
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }
        let seedURL = try bundledSeedURLOrFallback()
        let firstRebuilt = try autoreleasepool {
            try TutorialNotebook.prepare(
                seedURL: seedURL, storeDirectory: env.root, bundle: .main, defaults: env.defaults, seedVersion: 1
            ).rebuilt
        }
        let initialName = TutorialNotebook.selectedStoreFileName(defaults: env.defaults)
        generatedNames.append(initialName)
        #expect(firstRebuilt)
        let tutorials = try TutorialCatalog.loadBundled()
        let activeTutorial = tutorials[0].id
        let completedTutorial = tutorials[1].id
        TutorialProgressStore.save(
            TutorialProgress(
                activeTutorialID: activeTutorial,
                stepIndexByTutorial: [activeTutorial: 2],
                completedTutorialIDs: [completedTutorial]
            ),
            tutorials: tutorials,
            defaults: env.defaults
        )
        let upgraded = try TutorialNotebook.prepare(
            seedURL: seedURL, storeDirectory: env.root, bundle: .main, defaults: env.defaults, seedVersion: 2
        )
        let upgradedName = TutorialNotebook.selectedStoreFileName(defaults: env.defaults)
        generatedNames.append(upgradedName)
        #expect(upgraded.rebuilt)
        #expect(upgradedName != initialName)
        let resumed = TutorialProgressStore.load(tutorials: tutorials, defaults: env.defaults)
        #expect(resumed.stepIndexByTutorial.isEmpty)
        #expect(resumed.completedTutorialIDs == [completedTutorial])
        #expect(!FileManager.default.fileExists(atPath: env.root.appendingPathComponent(initialName).path))
        #expect(FileManager.default.fileExists(atPath: env.root.appendingPathComponent(upgradedName).path))
        let progress = Data("saved progress".utf8)
        env.defaults.set(progress, forKey: TutorialNotebook.progressDefaultsKey)
        let badSeedURL = env.root.appendingPathComponent("invalid.cupcakebackup")
        try Data("invalid".utf8).write(to: badSeedURL)
        #expect(throws: (any Error).self) {
            try TutorialNotebook.prepare(
                seedURL: badSeedURL, storeDirectory: env.root, bundle: .main, defaults: env.defaults, seedVersion: 3
            )
        }
        #expect(TutorialNotebook.selectedStoreFileName(defaults: env.defaults) == upgradedName)
        #expect(env.defaults.data(forKey: TutorialNotebook.progressDefaultsKey) == progress)
        #expect(throws: TutorialNotebook.Failure.newerSeedInstalled) {
            try TutorialNotebook.prepare(
                seedURL: seedURL, storeDirectory: env.root, bundle: .main, defaults: env.defaults, seedVersion: 1
            )
        }
    }

    @Test func enteringCreatesTutorialStoreWithExpectedSeedCounts() async throws {
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }

        let standaloneContainer = try CupcakeApp.makeCupcakeStore(
            storeFileName: "CupcakeStore.store",
            inMemoryOnly: false,
            storeDirectory: env.root
        )
        let session = AppSession(
            modelContainer: standaloneContainer,
            activeContext: .standalone,
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults,
            urlSession: makeRecordingURLSession()
        )

        try await session.enterTutorial(seedURL: try bundledSeedURLOrFallback())
        #expect(session.isTutorialNotebook)
        #expect(!session.isAuthenticated)
        #expect(session.isForceOffline)
        #expect(!session.canExportBackup)
        #expect(!session.canReconcileBackup)
        #expect(await session.currentAPIClientForceOfflineState())

        let context = ModelContext(session.modelContainer)
        #expect(try context.fetchCount(FetchDescriptor<CachedProtocol>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<CachedStorageObject>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<CachedInstrument>()) == 5)
        #expect(try context.fetchCount(FetchDescriptor<CachedReagent>()) == 29)
        #expect(try context.fetchCount(FetchDescriptor<CachedStoredReagent>()) == 14)
        #expect(try context.fetchCount(FetchDescriptor<CachedReagentAction>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<CachedStepReagent>()) == 24)
        #expect(try context.fetchCount(FetchDescriptor<CachedSession>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<CachedStepAnnotation>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<CachedTimeKeeper>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<CachedProject>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<CachedInstrumentJob>()) == 1)
    }

    @Test func resetDiscardsTutorialChangesAndClearsProgress() async throws {
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }

        let standaloneContainer = try CupcakeApp.makeCupcakeStore(
            storeFileName: "CupcakeStore.store",
            inMemoryOnly: false,
            storeDirectory: env.root
        )
        let session = AppSession(
            modelContainer: standaloneContainer,
            activeContext: .standalone,
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults,
            urlSession: makeRecordingURLSession()
        )

        let seedURL = try bundledSeedURLOrFallback()
        try await session.enterTutorial(seedURL: seedURL)

        do {
            let tutorialContext = ModelContext(session.modelContainer)
            tutorialContext.insert(CachedProject(projectName: "Temporary Tutorial Project"))
            try tutorialContext.save()
            #expect(try tutorialContext.fetchCount(FetchDescriptor<CachedProject>()) == 2)
        }

        env.defaults.set("step-3", forKey: TutorialNotebook.progressDefaultsKey)
        try await session.resetTutorial(seedURL: seedURL)

        #expect(env.defaults.object(forKey: TutorialNotebook.progressDefaultsKey) == nil)
        let refreshedContext = ModelContext(session.modelContainer)
        let projects = try refreshedContext.fetch(FetchDescriptor<CachedProject>())
        #expect(projects.count == 1)
        #expect(projects.first?.projectName == "Rab10 Structural Studies")
    }

    @Test func userStoreAndAttachmentsRemainUntouchedAcrossTutorialChangesAndExit() async throws {
        let env = try makeIsolatedEnvironment()
        let userStoreFileName = "CupcakeStore-user-\(UUID().uuidString).store"
        let userContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: userStoreFileName)
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(userContextKey)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }

        let userInstance = KnownInstance(
            id: UUID(),
            label: "My Lab",
            baseURLString: "https://lab.example.org/api/v1/"
        )
        KnownInstanceRegistry.add(userInstance, defaults: env.defaults)
        let instanceStoreName = userInstance.storeFileName
        let instanceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: instanceStoreName)
        defer { PendingAnnotationFileStorage.removeContext(instanceContextKey) }

        let userPhotoID = UUID()
        let userPhotoBytes = Data([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4])
        _ = try PendingAnnotationFileStorage.persist(
            userPhotoBytes,
            clientID: userPhotoID,
            fileExtension: "png",
            contextKey: instanceContextKey
        )

        try autoreleasepool {
            let userContainer = try CupcakeApp.makeCupcakeStore(
                storeFileName: instanceStoreName,
                inMemoryOnly: false,
                storeDirectory: env.root
            )
            CachedSession.backfillProtocolClientIDsIfNeeded(in: userContainer)
            let ctx = ModelContext(userContainer)
            ctx.insert(CachedProject(projectName: "Real User Project"))
            ctx.insert(InstanceMetadata(baseURLString: userInstance.baseURLString, isForceOffline: false))
            try ctx.save()
        }
        try autoreleasepool {
            _ = try CupcakeApp.makeCupcakeStore(
                storeFileName: instanceStoreName,
                inMemoryOnly: false,
                storeDirectory: env.root
            )
        }

        let userStoreURL = env.root.appendingPathComponent(instanceStoreName)
        let userAttachmentsDir = PendingAnnotationFileStorage.directory(forContextKey: instanceContextKey)
        let storeHashBefore = try hashStoreContents(storeURL: userStoreURL)
        let attachmentsHashBefore = try hashDirectory(userAttachmentsDir)

        var session: AppSession? = AppSession(
            modelContainer: try CupcakeApp.makeCupcakeStore(
                storeFileName: instanceStoreName,
                inMemoryOnly: false,
                storeDirectory: env.root
            ),
            activeContext: .instance(userInstance),
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults,
            urlSession: makeRecordingURLSession()
        )
        env.defaults.set(userInstance.id.uuidString, forKey: "cupcake.activeContextIdentifier")

        let activeSession = try #require(session)
        try await activeSession.enterTutorial(seedURL: try bundledSeedURLOrFallback())
        #expect(AppSession.resolveInitialContext(defaults: env.defaults) == .instance(userInstance))

        do {
            let tutorialCtx = ModelContext(activeSession.modelContainer)
            tutorialCtx.insert(CachedSession(name: "Tutorial Experiment", enabled: true, isRunning: false, status: "draft"))
            try tutorialCtx.save()
        }
        _ = try PendingAnnotationFileStorage.persist(
            Data([0xff, 0xd8, 9, 8, 7]),
            clientID: UUID(),
            fileExtension: "jpg",
            contextKey: activeSession.activeAttachmentContextKey
        )

        let storeHashDuringTutorial = try hashStoreContents(storeURL: userStoreURL)
        let attachmentsHashDuringTutorial = try hashDirectory(userAttachmentsDir)
        #expect(storeHashBefore == storeHashDuringTutorial)
        #expect(attachmentsHashBefore == attachmentsHashDuringTutorial)

        await activeSession.exitTutorial()
        #expect(activeSession.activeContext == .instance(userInstance))
        #expect(!activeSession.isForceOffline)
        #expect(await activeSession.currentAPIClientForceOfflineState() == false)

        do {
            let userCtx = ModelContext(activeSession.modelContainer)
            let userProjects = try userCtx.fetch(FetchDescriptor<CachedProject>())
            #expect(userProjects.count == 1)
            #expect(userProjects.first?.projectName == "Real User Project")
            #expect(try userCtx.fetchCount(FetchDescriptor<CachedSession>()) == 0)
        }
        session = nil

        let storeHashAfter = try hashStoreContents(storeURL: userStoreURL)
        let attachmentsHashAfter = try hashDirectory(userAttachmentsDir)
        #expect(storeHashBefore == storeHashAfter)
        #expect(attachmentsHashBefore == attachmentsHashAfter)
    }

    @Test func syncIsNoOpAndMakesZeroNetworkRequestsInTutorialContext() async throws {
        RecordingURLProtocol.reset()
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }

        let standaloneContainer = try CupcakeApp.makeCupcakeStore(
            storeFileName: "CupcakeStore.store",
            inMemoryOnly: false,
            storeDirectory: env.root
        )
        let session = AppSession(
            modelContainer: standaloneContainer,
            activeContext: .standalone,
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults,
            urlSession: makeRecordingURLSession()
        )

        try await session.enterTutorial(seedURL: try bundledSeedURLOrFallback())
        try await session.syncAll()
        await session.replayOutbox()

        var transcriptionCount = 0
        for await _ in await session.transcriptionEvents() {
            transcriptionCount += 1
        }
        var timeKeeperCount = 0
        for await _ in await session.timeKeeperEvents() {
            timeKeeperCount += 1
        }
        var asyncTaskCount = 0
        for await _ in await session.asyncTaskEvents() {
            asyncTaskCount += 1
        }

        #expect(transcriptionCount == 0)
        #expect(timeKeeperCount == 0)
        #expect(asyncTaskCount == 0)
        #expect(RecordingURLProtocol.requestCount() == 0)

        let ephemeralKeychain = KeychainStore.emptyInMemory
        try ephemeralKeychain.save("should-not-persist")
        #expect(ephemeralKeychain.load() == nil)
    }

    @Test func exitingRestoresPreviousForceOfflineStateWhenTrue() async throws {
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }

        let instance = KnownInstance(
            id: UUID(),
            label: "Offline Lab",
            baseURLString: "https://offline.example.org/api/v1/"
        )
        KnownInstanceRegistry.add(instance, defaults: env.defaults)
        let container = try CupcakeApp.makeCupcakeStore(
            storeFileName: instance.storeFileName,
            inMemoryOnly: false,
            storeDirectory: env.root
        )
        let session = AppSession(
            modelContainer: container,
            activeContext: .instance(instance),
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults,
            urlSession: makeRecordingURLSession()
        )

        await session.setForceOffline(true)
        #expect(session.isForceOffline)
        #expect(await session.currentAPIClientForceOfflineState())

        try await session.enterTutorial(seedURL: try bundledSeedURLOrFallback())
        #expect(session.isTutorialNotebook)
        #expect(session.isForceOffline)

        await session.exitTutorial()
        #expect(session.activeContext == .instance(instance))
        #expect(session.isForceOffline)
        #expect(await session.currentAPIClientForceOfflineState())
    }

    @Test func reenteringTheTutorialRemovesGenerationsLeftByResets() async throws {
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }
        let standaloneContainer = try CupcakeApp.makeCupcakeStore(
            storeFileName: "CupcakeStore.store",
            inMemoryOnly: false,
            storeDirectory: env.root
        )
        let session = AppSession(
            modelContainer: standaloneContainer,
            activeContext: .standalone,
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults,
            urlSession: makeRecordingURLSession()
        )
        func tutorialStores() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: env.root.path)
                .filter { $0.hasPrefix("CupcakeStore-tutorial") && $0.hasSuffix(".store") }
        }

        let seedURL = try bundledSeedURLOrFallback()
        try await session.enterTutorial(seedURL: seedURL)
        try await session.resetTutorial(seedURL: seedURL)
        try await session.resetTutorial(seedURL: seedURL)
        #expect(try tutorialStores().count == 3)
        await session.exitTutorial()

        try await session.enterTutorial(seedURL: seedURL)
        let remaining = try tutorialStores()
        #expect(remaining == [TutorialNotebook.selectedStoreFileName(defaults: env.defaults)])
        #expect(FileManager.default.fileExists(atPath: env.root.appendingPathComponent("CupcakeStore.store").path))
        let projects = try ModelContext(session.modelContainer).fetch(FetchDescriptor<CachedProject>())
        #expect(projects.map(\.projectName) == ["Rab10 Structural Studies"])
        PendingAnnotationFileStorage.removeContext(
            PendingAnnotationFileStorage.contextKey(forStoreFileName: remaining.first ?? "")
        )
    }
}
