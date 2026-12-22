import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct TutorialEngineTests {
    private func makeInMemoryContainer() throws -> ModelContainer {
        try CupcakeApp.makeCupcakeStore(inMemoryOnly: true)
    }

    private func makeIsolatedEnvironment() throws -> (root: URL, defaults: UserDefaults, suiteName: String) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake-tutorial-engine-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suiteName = "cupcake.tutorial.engine.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (root, defaults, suiteName)
    }

    @Test func parsesAllBundledTutorialJSONFiles() throws {
        let tutorials = try TutorialCatalog.loadBundled()
        #expect(tutorials.map(\.id) == [
            "find-your-way-around",
            "back-up-your-notebook",
            "run-a-session",
            "active-timers",
            "lab-annotations",
            "rich-media-notes",
            "author-a-protocol",
            "template-reagents",
            "edit-a-protocol",
            "use-a-reagent",
            "manage-inventory",
            "scan-a-reagent",
            "bench-mode",
            "bench-mode-commands",
            "accessible-bench",
            "explore-instruments",
            "project-and-job",
            "describe-job-samples",
        ])
        #expect(tutorials.map { $0.steps.count } == [6, 4, 8, 5, 5, 5, 5, 6, 5, 5, 6, 5, 5, 6, 5, 4, 5, 4])
        #expect(tutorials[9].steps[0].resolvedAnchor == "tab.inventory")
        #expect(tutorials[9].steps[0].resolvedBody == "Open the Inventory tab to browse your lab's storage locations.")
    }

    @Test func groupsBundledTutorialsByTopicInCatalogOrder() throws {
        let tutorials = try TutorialCatalog.loadBundled()
        let groups = TutorialTopicGroup.grouping(tutorials)
        #expect(groups.map(\.topic) == ["Getting started", "Sessions", "Protocols", "Stock", "Bench Mode", "Lab"])
        #expect(groups.flatMap(\.tutorials).map(\.id) == tutorials.map(\.id))
        #expect(groups[3].tutorials.map(\.id) == ["use-a-reagent", "manage-inventory", "scan-a-reagent"])
    }

    @Test func searchMatchesTitleSummaryTopicAndStepTitlesForEveryTerm() throws {
        let tutorials = try TutorialCatalog.loadBundled()
        let ids = { (query: String) in tutorials.filter { $0.matches(search: query) }.map(\.id) }
        #expect(ids("").count == tutorials.count)
        #expect(ids("   ").count == tutorials.count)
        #expect(ids("bench mode") == ["bench-mode", "bench-mode-commands", "accessible-bench"])
        #expect(ids("MOLARITY") == ["lab-annotations"])
        #expect(ids("stock kanamycin") == ["use-a-reagent"])
        #expect(ids("instruments").contains("explore-instruments"))
        #expect(ids("nothing-matches-this").isEmpty)
    }

    @Test func groupingKeepsSplitTopicsTogetherAndFallsBackToOther() throws {
        let step = try #require(TutorialCatalog.loadBundled().first?.steps.first)
        let make = { (id: String, topic: String?) in
            TutorialDefinition(id: id, version: 1, title: id, summary: "", estimatedMinutes: 1, steps: [step], topic: topic)
        }
        let groups = TutorialTopicGroup.grouping([make("a", "Lab"), make("b", nil), make("c", "Lab")])
        #expect(groups.map(\.topic) == ["Lab", "Other"])
        #expect(groups[0].tutorials.map(\.id) == ["a", "c"])
    }

    @Test func legacyProgressUsesFrozenStepOrderAndCompletionVersions() throws {
        let env = try makeIsolatedEnvironment()
        defer {
            env.defaults.removePersistentDomain(forName: env.suiteName)
            try? FileManager.default.removeItem(at: env.root)
        }
        let legacyOrder = ["run-a-session", "use-a-reagent", "project-and-job"]
        let bundled = try TutorialCatalog.loadBundled().sorted {
            (legacyOrder.firstIndex(of: $0.id) ?? legacyOrder.count) < (legacyOrder.firstIndex(of: $1.id) ?? legacyOrder.count)
        }
        let original = try #require(bundled.first)
        let reordered = TutorialDefinition(
            id: original.id,
            version: original.version,
            title: original.title,
            summary: original.summary,
            estimatedMinutes: original.estimatedMinutes,
            steps: Array(original.steps.reversed())
        )
        let legacy = TutorialProgress(
            activeTutorialID: original.id,
            stepIndexByTutorial: [original.id: 1],
            completedTutorialIDs: [bundled[1].id, bundled[2].id]
        )
        env.defaults.set(try JSONEncoder().encode(legacy), forKey: TutorialNotebook.progressDefaultsKey)
        let migrated = TutorialProgressStore.load(
            tutorials: [reordered] + bundled.dropFirst(),
            defaults: env.defaults
        )
        #expect(migrated.stepIndexByTutorial[original.id] == original.steps.count - 2)
        #expect(migrated.completedTutorialIDs == legacy.completedTutorialIDs)

        let edited = bundled[1]
        let revised = TutorialDefinition(
            id: edited.id,
            version: edited.version + 1,
            title: edited.title,
            summary: edited.summary,
            estimatedMinutes: edited.estimatedMinutes,
            steps: edited.steps
        )
        let resumed = TutorialProgressStore.load(tutorials: [reordered, revised, bundled[2]], defaults: env.defaults)
        #expect(resumed.stepIndexByTutorial == migrated.stepIndexByTutorial)
        #expect(resumed.completedTutorialIDs == [bundled[2].id])
    }

    @Test func rejectsUnknownCompletionKind() {
        let json = """
        {
          "id": "bad-tutorial",
          "version": 1,
          "title": "Bad",
          "summary": "Invalid completion",
          "estimatedMinutes": 1,
          "steps": [
            {
              "id": "step-1",
              "title": "Step 1",
              "body": "Body",
              "completion": { "kind": "futureMagicKind" }
            }
          ]
        }
        """
        #expect(throws: TutorialDecodeError.unknownCompletionKind("futureMagicKind")) {
            _ = try TutorialCatalog.decode(Data(json.utf8))
        }
    }

    @Test func evaluatesAllFiveCompletionKindsAgainstInMemoryStore() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        #expect(TutorialCompletionEvaluator.isComplete(
            .screenVisible(screen: "protocolList"),
            visibleScreens: ["protocolList"],
            baselineCount: nil,
            in: container
        ))
        #expect(!TutorialCompletionEvaluator.isComplete(
            .screenVisible(screen: "protocolList"),
            visibleScreens: ["jobList"],
            baselineCount: nil,
            in: container
        ))

        let protoID = UUID(uuidString: "11111111-0000-4000-8000-000000000001")!
        let existsCondition = TutorialCompletion.recordExists(
            entity: "sessions",
            whereConditions: ["protocolIds": .contains(protoID.uuidString.lowercased())]
        )
        #expect(!TutorialCompletionEvaluator.isComplete(existsCondition, visibleScreens: [], baselineCount: nil, in: container))

        let session1 = CachedSession(name: "Seeded", enabled: true, isRunning: false, status: "active", protocolClientIDs: [protoID])
        context.insert(session1)
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(existsCondition, visibleScreens: [], baselineCount: nil, in: container))

        let countCondition = TutorialCompletion.recordCount(
            entity: "sessions",
            whereConditions: ["protocolIds": .contains(protoID.uuidString.lowercased())],
            delta: 1
        )
        #expect(!TutorialCompletionEvaluator.isComplete(countCondition, visibleScreens: [], baselineCount: 1, in: container))

        let session2 = CachedSession(name: "Created", enabled: true, isRunning: false, status: "draft", protocolClientIDs: [protoID])
        context.insert(session2)
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(countCondition, visibleScreens: [], baselineCount: 1, in: container))

        let fieldCondition = TutorialCompletion.fieldEquals(
            entity: "sessions",
            id: session2.clientID.uuidString.lowercased(),
            field: "status",
            value: .string("draft")
        )
        #expect(TutorialCompletionEvaluator.isComplete(fieldCondition, visibleScreens: [], baselineCount: nil, in: container))
        #expect(!TutorialCompletionEvaluator.isComplete(
            .fieldEquals(entity: "sessions", id: session2.clientID.uuidString.lowercased(), field: "status", value: .string("active")),
            visibleScreens: [],
            baselineCount: nil,
            in: container
        ))

        let proto = CachedProtocol(protocolTitle: "Rab10", enabled: true, isLocallyAuthored: true)
        let section = CachedProtocolSection(sectionDescription: "Phosphorylation", order: 0, protocolModel: proto)
        let step = CachedProtocolStep(stepDescription: "<p>Plain step</p>", order: 0, section: section)
        let reagent = CachedReagent(name: "His-MST3 protein", unit: "mg")
        let stepReagent = CachedStepReagent(
            stepClientID: step.clientID,
            reagentClientID: reagent.clientID,
            quantity: 4,
            scalable: true,
            scalableFactor: 1
        )
        context.insert(proto)
        context.insert(section)
        context.insert(step)
        context.insert(reagent)
        context.insert(stepReagent)
        try context.save()

        let scaleCondition = TutorialCompletion.fieldEquals(
            entity: "step_reagents",
            id: stepReagent.clientID.uuidString.lowercased(),
            field: "scalableFactor",
            value: .number(2)
        )
        #expect(!TutorialCompletionEvaluator.isComplete(scaleCondition, visibleScreens: [], baselineCount: nil, in: container))
        stepReagent.scalableFactor = 2
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(scaleCondition, visibleScreens: [], baselineCount: nil, in: container))

        let tokenCondition = TutorialCompletion.fieldEquals(
            entity: "steps",
            id: step.clientID.uuidString.lowercased(),
            field: "hasReagentToken",
            value: .bool(true)
        )
        #expect(!TutorialCompletionEvaluator.isComplete(tokenCondition, visibleScreens: [], baselineCount: nil, in: container))
        step.stepDescription = "<p>Add %\(stepReagent.clientID.uuidString.lowercased()).scaled_quantity% mg</p>"
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(tokenCondition, visibleScreens: [], baselineCount: nil, in: container))

        #expect(TutorialCompletionEvaluator.isComplete(
            .recordExists(entity: "protocols", whereConditions: ["isLocallyAuthored": .equals(.bool(true))]),
            visibleScreens: [],
            baselineCount: nil,
            in: container
        ))
        #expect(TutorialCompletionEvaluator.isComplete(
            .recordExists(entity: "sections", whereConditions: ["protocolId": .equals(.string(proto.clientID.uuidString.lowercased()))]),
            visibleScreens: [],
            baselineCount: nil,
            in: container
        ))
        let timedStepCondition = TutorialCompletion.recordExists(
            entity: "steps",
            whereConditions: ["durationSeconds": .notNull(true)]
        )
        #expect(!TutorialCompletionEvaluator.isComplete(timedStepCondition, visibleScreens: [], baselineCount: nil, in: container))
        step.stepDuration = 900
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(timedStepCondition, visibleScreens: [], baselineCount: nil, in: container))

        let shelfReagent = CachedStoredReagent(
            reagentClientID: reagent.clientID,
            reagentName: "Imidazole",
            reagentUnit: "g",
            storageObjectServerID: 900000001,
            quantity: 250,
            currentQuantity: 250
        )
        context.insert(shelfReagent)
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(
            .recordExists(entity: "stored_reagents", whereConditions: ["storageLocationServerId": .equals(.string("900000001"))]),
            visibleScreens: [],
            baselineCount: nil,
            in: container
        ))

        let variationNote = CachedStepAnnotation(
            sessionClientID: session1.clientID,
            stepClientID: step.clientID,
            annotationText: "Variation: Incubated at 30 C",
            annotationType: "text"
        )
        let benchValuesNote = CachedSessionAnnotation(
            sessionClientID: session1.clientID,
            annotationText: "Bench Values",
            annotationType: "text"
        )
        context.insert(variationNote)
        context.insert(benchValuesNote)
        try context.save()
        #expect(TutorialCompletionEvaluator.isComplete(
            .recordExists(entity: "annotations", whereConditions: ["isVariation": .equals(.bool(true))]),
            visibleScreens: [],
            baselineCount: nil,
            in: container
        ))
        #expect(TutorialCompletionEvaluator.isComplete(
            .recordExists(
                entity: "session_annotations",
                whereConditions: [
                    "sessionId": .equals(.string(session1.clientID.uuidString.lowercased())),
                    "annotationType": .equals(.string("text")),
                ]
            ),
            visibleScreens: [],
            baselineCount: nil,
            in: container
        ))

        #expect(!TutorialCompletionEvaluator.isComplete(.manual, visibleScreens: ["protocolList"], baselineCount: nil, in: container))
    }

    @Test func finishDialogBackToNotebookAndKeepExploringBehavePerD6() async throws {
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }

        let instance = KnownInstance(
            id: UUID(),
            label: "Lab Server",
            baseURLString: "https://lab.example.org/api/v1/"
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
            defaults: env.defaults
        )
        await session.setForceOffline(false)

        let miniTutorial = TutorialDefinition(
            id: "mini-1",
            version: 1,
            title: "Mini One",
            summary: "Test tutorial",
            estimatedMinutes: 1,
            steps: [
                TutorialStep(
                    id: "only-step",
                    title: "Step 1",
                    body: "Tap next.",
                    anchor: nil,
                    anchorOverrides: nil,
                    bodyOverrides: nil,
                    completion: .manual
                )
            ]
        )
        let engine = TutorialEngine(tutorials: [miniTutorial], defaults: env.defaults)
        try await engine.startOrResume(tutorialID: "mini-1", appSession: session)
        #expect(session.isTutorialNotebook)
        #expect(session.isForceOffline)

        engine.completeManualStep()
        #expect(engine.completedDialogTutorial?.id == "mini-1")
        #expect(engine.isCompleted("mini-1"))

        engine.finishKeepExploring()
        #expect(engine.completedDialogTutorial == nil)
        #expect(engine.isExploringAfterCompletion)
        #expect(session.isTutorialNotebook)

        try await engine.startOrResume(tutorialID: "mini-1", appSession: session)
        engine.completeManualStep()
        #expect(engine.completedDialogTutorial?.id == "mini-1")

        await engine.finishBackToNotebook(appSession: session)
        #expect(engine.completedDialogTutorial == nil)
        #expect(session.activeContext == .instance(instance))
        #expect(!session.isForceOffline)
        #expect(await session.currentAPIClientForceOfflineState() == false)
    }

    @Test func savingARecordInTheTutorialStoreAdvancesARecordStep() async throws {
        let env = try makeIsolatedEnvironment()
        defer {
            try? FileManager.default.removeItem(at: env.root)
            env.defaults.removePersistentDomain(forName: env.suiteName)
            PendingAnnotationFileStorage.removeContext(TutorialNotebook.attachmentContextKey)
        }
        let container = try CupcakeApp.makeCupcakeStore(inMemoryOnly: false, storeDirectory: env.root)
        let session = AppSession(
            modelContainer: container,
            activeContext: .standalone,
            isUITesting: false,
            storeDirectory: env.root,
            defaults: env.defaults
        )
        let tutorial = TutorialDefinition(
            id: "save-driven",
            version: 1,
            title: "Save driven",
            summary: "Test tutorial",
            estimatedMinutes: 1,
            steps: [
                TutorialStep(
                    id: "add-project",
                    title: "Add a project",
                    body: "Create a project.",
                    anchor: nil,
                    anchorOverrides: nil,
                    bodyOverrides: nil,
                    completion: .recordCount(entity: "projects", whereConditions: [:], delta: 1)
                ),
                TutorialStep(
                    id: "done",
                    title: "Done",
                    body: "Tap next.",
                    anchor: nil,
                    anchorOverrides: nil,
                    bodyOverrides: nil,
                    completion: .manual
                )
            ]
        )
        let engine = TutorialEngine(tutorials: [tutorial], defaults: env.defaults)
        try await engine.startOrResume(tutorialID: "save-driven", appSession: session, seedURL: TutorialNotebook.bundledSeedURL())
        #expect(engine.currentStepIndex == 0)

        let context = session.modelContainer.mainContext
        context.insert(CachedProject(clientID: UUID(), projectName: "Saved in tutorial"))
        try context.save()

        for _ in 0..<50 where engine.currentStepIndex == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(engine.currentStepIndex == 1)
    }
}
