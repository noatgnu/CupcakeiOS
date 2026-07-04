import Foundation

struct TutorialProgress: Codable, Equatable {
    var activeTutorialID: String?
    var stepIndexByTutorial: [String: Int]
    var completedTutorialIDs: [String]

    static let empty = TutorialProgress(
        activeTutorialID: nil,
        stepIndexByTutorial: [:],
        completedTutorialIDs: []
    )
}

enum TutorialProgressStore {
    private struct SavedEntry: Codable {
        let version: Int
        let stepID: String?
        let completed: Bool
    }

    private struct SavedProgress: Codable {
        let activeTutorialID: String?
        let entries: [String: SavedEntry]
        let notebookFileName: String?
    }

    static func load(
        tutorials: [TutorialDefinition],
        defaults: UserDefaults = .standard,
        bundle: Bundle = .main
    ) -> TutorialProgress {
        guard !tutorials.isEmpty, let data = defaults.data(forKey: TutorialNotebook.progressDefaultsKey) else {
            return .empty
        }
        let decoder = JSONDecoder()
        let saved: SavedProgress
        let current = try? decoder.decode(SavedProgress.self, from: data)
        if let current {
            saved = current
        } else if let legacy = try? decoder.decode(TutorialProgress.self, from: data) {
            let frozenOrder = TutorialCatalog.bundledURL(forID: "legacy-progress-v1", in: bundle)
                .flatMap { try? Data(contentsOf: $0) }
                .flatMap { try? decoder.decode([String: [String]].self, from: $0) } ?? [:]
            var entries: [String: SavedEntry] = [:]
            for (id, index) in legacy.stepIndexByTutorial {
                if let steps = frozenOrder[id], steps.indices.contains(index) {
                    entries[id] = SavedEntry(version: 1, stepID: steps[index], completed: false)
                }
            }
            for id in legacy.completedTutorialIDs where frozenOrder[id] != nil {
                entries[id] = SavedEntry(version: 1, stepID: nil, completed: true)
            }
            saved = SavedProgress(activeTutorialID: legacy.activeTutorialID, entries: entries, notebookFileName: nil)
        } else {
            return .empty
        }

        let selectedFileName = TutorialNotebook.selectedStoreFileName(defaults: defaults)
        let savedFileName = saved.notebookFileName ?? TutorialNotebook.storeFileName
        var progress = TutorialProgress.empty
        for tutorial in tutorials {
            guard let entry = saved.entries[tutorial.id], entry.version == tutorial.version else { continue }
            if entry.completed {
                progress.completedTutorialIDs.append(tutorial.id)
            } else if savedFileName == selectedFileName,
                      let index = tutorial.steps.firstIndex(where: { $0.id == entry.stepID }) {
                progress.stepIndexByTutorial[tutorial.id] = index
            } else {
                continue
            }
            if saved.activeTutorialID == tutorial.id {
                progress.activeTutorialID = tutorial.id
            }
        }
        if current == nil ||
            saved.entries.count != progress.stepIndexByTutorial.count + progress.completedTutorialIDs.count {
            save(progress, tutorials: tutorials, defaults: defaults)
        }
        return progress
    }

    static func save(
        _ progress: TutorialProgress,
        tutorials: [TutorialDefinition],
        defaults: UserDefaults = .standard
    ) {
        var entries: [String: SavedEntry] = [:]
        for tutorial in tutorials {
            if progress.completedTutorialIDs.contains(tutorial.id) {
                entries[tutorial.id] = SavedEntry(version: tutorial.version, stepID: nil, completed: true)
            } else if let index = progress.stepIndexByTutorial[tutorial.id], tutorial.steps.indices.contains(index) {
                entries[tutorial.id] = SavedEntry(
                    version: tutorial.version,
                    stepID: tutorial.steps[index].id,
                    completed: false
                )
            }
        }
        let saved = SavedProgress(
            activeTutorialID: progress.activeTutorialID,
            entries: entries,
            notebookFileName: TutorialNotebook.selectedStoreFileName(defaults: defaults)
        )
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: TutorialNotebook.progressDefaultsKey)
    }

    static func clear(defaults: UserDefaults = .standard) {
        TutorialNotebook.clearProgress(defaults: defaults)
    }
}
