import CoreData
import Foundation
import SwiftData
import SwiftUI

enum TutorialEngineError: Error, LocalizedError, Equatable {
    case tutorialNotFound(String)
    case tutorialOpenInAnotherWindow

    var errorDescription: String? {
        switch self {
        case .tutorialNotFound(let id):
            "Tutorial could not be found: \(id)"
        case .tutorialOpenInAnotherWindow:
            "The tutorial notebook is already open in another window. Close or exit it there first."
        }
    }
}

@Observable
@MainActor
final class TutorialEngine {
    private(set) var tutorials: [TutorialDefinition]
    private(set) var activeTutorialID: String?
    private(set) var currentStepIndex: Int = 0
    private(set) var completedTutorialIDs: Set<String> = []
    private(set) var stepIndexByTutorial: [String: Int] = [:]
    private(set) var anchorFrames: [String: CGRect] = [:]
    private(set) var completedDialogTutorial: TutorialDefinition?
    private(set) var isExploringAfterCompletion: Bool = false

    @ObservationIgnored private weak var appSession: AppSession?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var visibleScreenCounts: [String: Int] = [:]
    @ObservationIgnored private var stepBaselineCount: Int?
    @ObservationIgnored private var saveObserver: NSObjectProtocol?
    @ObservationIgnored private var checklistObserver: NSObjectProtocol?

    var visibleScreens: Set<String> {
        Set(visibleScreenCounts.filter { $0.value > 0 }.keys)
    }

    var activeTutorial: TutorialDefinition? {
        guard let activeTutorialID else { return nil }
        return tutorials.first { $0.id == activeTutorialID }
    }

    var currentStep: TutorialStep? {
        guard let tutorial = activeTutorial,
              currentStepIndex >= 0,
              currentStepIndex < tutorial.steps.count else {
            return nil
        }
        return tutorial.steps[currentStepIndex]
    }

    var nextUncompletedTutorial: TutorialDefinition? {
        tutorials.first { !completedTutorialIDs.contains($0.id) }
    }

    var isShowingOverlay: Bool {
        activeTutorial != nil && currentStep != nil && completedDialogTutorial == nil && !isExploringAfterCompletion
    }

    init(
        tutorials: [TutorialDefinition]? = nil,
        defaults: UserDefaults = .standard,
        bundle: Bundle = .main
    ) {
        self.defaults = defaults
        self.tutorials = tutorials ?? ((try? TutorialCatalog.loadBundled(in: bundle)) ?? [])
        let saved = TutorialProgressStore.load(tutorials: self.tutorials, defaults: defaults, bundle: bundle)
        self.completedTutorialIDs = Set(saved.completedTutorialIDs)
        self.stepIndexByTutorial = saved.stepIndexByTutorial
    }

    func attach(appSession: AppSession) {
        self.appSession = appSession
    }

    func isCompleted(_ tutorialID: String) -> Bool {
        completedTutorialIDs.contains(tutorialID)
    }

    func savedStepIndex(for tutorialID: String) -> Int? {
        guard let idx = stepIndexByTutorial[tutorialID], idx > 0 else { return nil }
        return idx
    }

    func startOrResume(
        tutorialID: String,
        appSession: AppSession,
        seedURL: URL? = nil,
        bundle: Bundle = .main
    ) async throws {
        guard let tutorial = tutorials.first(where: { $0.id == tutorialID }) else {
            throw TutorialEngineError.tutorialNotFound(tutorialID)
        }
        if NamespaceRegistry.shared.hasOtherWindowInTutorial(than: appSession) {
            throw TutorialEngineError.tutorialOpenInAnotherWindow
        }
        self.appSession = appSession
        if !appSession.isTutorialNotebook {
            try await appSession.enterTutorial(seedURL: seedURL, bundle: bundle)
            let saved = TutorialProgressStore.load(tutorials: tutorials, defaults: defaults, bundle: bundle)
            completedTutorialIDs = Set(saved.completedTutorialIDs)
            stepIndexByTutorial = saved.stepIndexByTutorial
        }
        let startIndex: Int
        if completedTutorialIDs.contains(tutorialID) {
            startIndex = 0
        } else {
            let saved = stepIndexByTutorial[tutorialID] ?? 0
            startIndex = min(max(saved, 0), max(0, tutorial.steps.count - 1))
        }
        activeTutorialID = tutorialID
        currentStepIndex = startIndex
        stepIndexByTutorial[tutorialID] = startIndex
        completedDialogTutorial = nil
        isExploringAfterCompletion = false
        persistProgress()
        captureBaselineForCurrentStep()
        startObservingStoreSaves()
        evaluateNow()
    }

    func setScreenVisible(_ screen: String, isVisible: Bool) {
        let current = visibleScreenCounts[screen] ?? 0
        if isVisible {
            visibleScreenCounts[screen] = current + 1
        } else {
            let next = max(0, current - 1)
            if next == 0 {
                visibleScreenCounts.removeValue(forKey: screen)
            } else {
                visibleScreenCounts[screen] = next
            }
        }
        evaluateNow()
    }

    func updateAnchors(_ frames: [String: CGRect]) {
        if anchorFrames != frames {
            anchorFrames = frames
        }
    }

    func evaluateNow() {
        guard let appSession,
              appSession.isTutorialNotebook,
              let step = currentStep,
              completedDialogTutorial == nil,
              !isExploringAfterCompletion else {
            return
        }
        if TutorialCompletionEvaluator.isComplete(
            step.completion,
            visibleScreens: visibleScreens,
            baselineCount: stepBaselineCount,
            in: appSession.modelContainer,
            checklistContextKey: appSession.activeAttachmentContextKey
        ) {
            advanceStep()
        }
    }

    func completeManualStep() {
        guard let step = currentStep, step.completion == .manual else { return }
        advanceStep()
    }

    func skipStep() {
        guard currentStep != nil else { return }
        advanceStep()
    }

    func goBack() {
        guard let tutorial = activeTutorial, currentStepIndex > 0 else { return }
        currentStepIndex -= 1
        stepIndexByTutorial[tutorial.id] = currentStepIndex
        persistProgress()
        captureBaselineForCurrentStep()
    }

    func finishBackToNotebook(appSession: AppSession) async {
        completedDialogTutorial = nil
        activeTutorialID = nil
        isExploringAfterCompletion = false
        stopObservingStoreSaves()
        visibleScreenCounts.removeAll()
        anchorFrames.removeAll()
        persistProgress()
        await appSession.exitTutorial()
    }

    func finishKeepExploring() {
        completedDialogTutorial = nil
        activeTutorialID = nil
        isExploringAfterCompletion = true
        stopObservingStoreSaves()
        persistProgress()
    }

    func finishStartNextTutorial(
        appSession: AppSession,
        seedURL: URL? = nil,
        bundle: Bundle = .main
    ) async throws {
        guard let next = nextUncompletedTutorial else {
            finishKeepExploring()
            return
        }
        try await startOrResume(tutorialID: next.id, appSession: appSession, seedURL: seedURL, bundle: bundle)
    }

    func exitPartWay(appSession: AppSession) async {
        completedDialogTutorial = nil
        isExploringAfterCompletion = false
        stopObservingStoreSaves()
        visibleScreenCounts.removeAll()
        anchorFrames.removeAll()
        persistProgress()
        activeTutorialID = nil
        await appSession.exitTutorial()
    }

    func resetAll(
        appSession: AppSession,
        seedURL: URL? = nil,
        bundle: Bundle = .main
    ) async throws {
        if NamespaceRegistry.shared.hasOtherWindowInTutorial(than: appSession) {
            throw TutorialEngineError.tutorialOpenInAnotherWindow
        }
        let resumeID = appSession.isTutorialNotebook ? activeTutorialID : nil
        try await appSession.resetTutorial(seedURL: seedURL, bundle: bundle)
        BenchChecklistStore.shared.clearContext(TutorialNotebook.attachmentContextKey)
        TutorialProgressStore.clear(defaults: defaults)
        completedTutorialIDs = []
        stepIndexByTutorial = [:]
        completedDialogTutorial = nil
        isExploringAfterCompletion = false
        if let resumeID, tutorials.contains(where: { $0.id == resumeID }) {
            activeTutorialID = resumeID
            currentStepIndex = 0
            stepIndexByTutorial[resumeID] = 0
            persistProgress()
            captureBaselineForCurrentStep()
            startObservingStoreSaves()
            evaluateNow()
        } else {
            activeTutorialID = nil
            currentStepIndex = 0
            stopObservingStoreSaves()
        }
    }

    private func advanceStep() {
        guard let tutorial = activeTutorial else { return }
        if currentStepIndex + 1 < tutorial.steps.count {
            currentStepIndex += 1
            stepIndexByTutorial[tutorial.id] = currentStepIndex
            persistProgress()
            captureBaselineForCurrentStep()
            evaluateNow()
        } else {
            completedTutorialIDs.insert(tutorial.id)
            stepIndexByTutorial.removeValue(forKey: tutorial.id)
            completedDialogTutorial = tutorial
            stopObservingStoreSaves()
            persistProgress()
        }
    }

    private func captureBaselineForCurrentStep() {
        guard let appSession, let step = currentStep else {
            stepBaselineCount = nil
            return
        }
        switch step.completion {
        case .recordCount(let entity, let whereConditions, _):
            stepBaselineCount = TutorialCompletionEvaluator.countMatching(
                entity: entity,
                whereConditions: whereConditions,
                in: appSession.modelContainer,
                checklistContextKey: appSession.activeAttachmentContextKey
            )
        default:
            stepBaselineCount = nil
        }
    }

    private func startObservingStoreSaves() {
        stopObservingStoreSaves()
        saveObserver = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateNow()
            }
        }
        checklistObserver = NotificationCenter.default.addObserver(
            forName: .benchChecklistDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateNow()
            }
        }
    }

    private func stopObservingStoreSaves() {
        if let saveObserver {
            NotificationCenter.default.removeObserver(saveObserver)
            self.saveObserver = nil
        }
        if let checklistObserver {
            NotificationCenter.default.removeObserver(checklistObserver)
            self.checklistObserver = nil
        }
    }

    private func persistProgress() {
        TutorialProgressStore.save(
            TutorialProgress(
                activeTutorialID: activeTutorialID,
                stepIndexByTutorial: stepIndexByTutorial,
                completedTutorialIDs: completedTutorialIDs.sorted()
            ),
            tutorials: tutorials,
            defaults: defaults
        )
    }
}
