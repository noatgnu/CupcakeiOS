import Foundation
import Observation

enum BenchChecklistKeys {
    static let progressData = "bench.sessionChecklistProgressData"
}

extension Notification.Name {
    static let benchChecklistDidChange = Notification.Name("bench.checklistDidChange")
}

struct BenchSessionChecklistProgress: Codable, Equatable, Sendable {
    var completedStepIDs: Set<String>
    var completedReagentIDs: Set<String>

    init(completedStepIDs: Set<String> = [], completedReagentIDs: Set<String> = []) {
        self.completedStepIDs = completedStepIDs
        self.completedReagentIDs = completedReagentIDs
    }

    var isEmpty: Bool {
        completedStepIDs.isEmpty && completedReagentIDs.isEmpty
    }
}

@MainActor
@Observable
final class BenchChecklistStore {
    static let shared = BenchChecklistStore()
    static let defaultContextKey = "standalone"

    private let defaults: UserDefaults
    private let storageKey: String
    private(set) var contexts: [String: [String: BenchSessionChecklistProgress]]

    init(defaults: UserDefaults = .standard, storageKey: String = BenchChecklistKeys.progressData) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.contexts = Self.load(from: defaults, key: storageKey)
    }

    func sessions(for contextKey: String = defaultContextKey) -> [String: BenchSessionChecklistProgress] {
        contexts[normalizedContext(contextKey)] ?? [:]
    }

    func progress(for sessionClientID: UUID, contextKey: String = defaultContextKey) -> BenchSessionChecklistProgress {
        sessions(for: contextKey)[normalized(sessionClientID)] ?? BenchSessionChecklistProgress()
    }

    func isStepCompleted(sessionClientID: UUID, stepClientID: UUID, contextKey: String = defaultContextKey) -> Bool {
        progress(for: sessionClientID, contextKey: contextKey).completedStepIDs.contains(normalized(stepClientID))
    }

    func setStepCompleted(_ completed: Bool, sessionClientID: UUID, stepClientID: UUID, contextKey: String = defaultContextKey) {
        let context = normalizedContext(contextKey)
        let sessionKey = normalized(sessionClientID)
        let stepKey = normalized(stepClientID)
        var current = contexts[context]?[sessionKey] ?? BenchSessionChecklistProgress()
        if completed {
            current.completedStepIDs.insert(stepKey)
        } else {
            current.completedStepIDs.remove(stepKey)
        }
        store(current, for: sessionKey, contextKey: context)
    }

    @discardableResult
    func toggleStep(sessionClientID: UUID, stepClientID: UUID, contextKey: String = defaultContextKey) -> Bool {
        let next = !isStepCompleted(sessionClientID: sessionClientID, stepClientID: stepClientID, contextKey: contextKey)
        setStepCompleted(next, sessionClientID: sessionClientID, stepClientID: stepClientID, contextKey: contextKey)
        return next
    }

    func isReagentCompleted(sessionClientID: UUID, stepReagentClientID: UUID, contextKey: String = defaultContextKey) -> Bool {
        progress(for: sessionClientID, contextKey: contextKey).completedReagentIDs.contains(normalized(stepReagentClientID))
    }

    func setReagentCompleted(_ completed: Bool, sessionClientID: UUID, stepReagentClientID: UUID, contextKey: String = defaultContextKey) {
        let context = normalizedContext(contextKey)
        let sessionKey = normalized(sessionClientID)
        let reagentKey = normalized(stepReagentClientID)
        var current = contexts[context]?[sessionKey] ?? BenchSessionChecklistProgress()
        if completed {
            current.completedReagentIDs.insert(reagentKey)
        } else {
            current.completedReagentIDs.remove(reagentKey)
        }
        store(current, for: sessionKey, contextKey: context)
    }

    @discardableResult
    func toggleReagent(sessionClientID: UUID, stepReagentClientID: UUID, contextKey: String = defaultContextKey) -> Bool {
        let next = !isReagentCompleted(sessionClientID: sessionClientID, stepReagentClientID: stepReagentClientID, contextKey: contextKey)
        setReagentCompleted(next, sessionClientID: sessionClientID, stepReagentClientID: stepReagentClientID, contextKey: contextKey)
        return next
    }

    func setProgress(_ progress: BenchSessionChecklistProgress, for sessionClientID: UUID, contextKey: String = defaultContextKey) {
        let normalizedProgress = BenchSessionChecklistProgress(
            completedStepIDs: Set(progress.completedStepIDs.map { $0.lowercased() }),
            completedReagentIDs: Set(progress.completedReagentIDs.map { $0.lowercased() })
        )
        store(normalizedProgress, for: normalized(sessionClientID), contextKey: normalizedContext(contextKey))
    }

    func mergeProgress(_ incoming: BenchSessionChecklistProgress, into sessionClientID: UUID, contextKey: String = defaultContextKey) {
        guard !incoming.isEmpty else { return }
        var current = progress(for: sessionClientID, contextKey: contextKey)
        current.completedStepIDs.formUnion(incoming.completedStepIDs.map { $0.lowercased() })
        current.completedReagentIDs.formUnion(incoming.completedReagentIDs.map { $0.lowercased() })
        store(current, for: normalized(sessionClientID), contextKey: normalizedContext(contextKey))
    }

    func completedStepCount(sessionClientID: UUID, stepClientIDs: [UUID], contextKey: String = defaultContextKey) -> Int {
        let completed = progress(for: sessionClientID, contextKey: contextKey).completedStepIDs
        return stepClientIDs.filter { completed.contains(normalized($0)) }.count
    }

    func completedReagentCount(sessionClientID: UUID, reagentClientIDs: [UUID], contextKey: String = defaultContextKey) -> Int {
        let completed = progress(for: sessionClientID, contextKey: contextKey).completedReagentIDs
        return reagentClientIDs.filter { completed.contains(normalized($0)) }.count
    }

    func hasAnyCheckedItems(sessionClientID: UUID, contextKey: String = defaultContextKey) -> Bool {
        !progress(for: sessionClientID, contextKey: contextKey).isEmpty
    }

    func clearSession(sessionClientID: UUID, contextKey: String = defaultContextKey) {
        let context = normalizedContext(contextKey)
        guard var contextSessions = contexts[context] else { return }
        contextSessions.removeValue(forKey: normalized(sessionClientID))
        if contextSessions.isEmpty {
            contexts.removeValue(forKey: context)
        } else {
            contexts[context] = contextSessions
        }
        persist()
    }

    func clearContext(_ contextKey: String) {
        let context = normalizedContext(contextKey)
        guard contexts.removeValue(forKey: context) != nil else { return }
        persist()
    }

    func clearAll() {
        contexts = [:]
        defaults.removeObject(forKey: storageKey)
        NotificationCenter.default.post(name: .benchChecklistDidChange, object: self)
    }

    func reload() {
        contexts = Self.load(from: defaults, key: storageKey)
    }

    private func normalized(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }

    private func normalizedContext(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultContextKey : trimmed
    }

    private func store(_ progress: BenchSessionChecklistProgress, for sessionKey: String, contextKey: String) {
        var contextSessions = contexts[contextKey] ?? [:]
        if progress.isEmpty {
            contextSessions.removeValue(forKey: sessionKey)
        } else {
            contextSessions[sessionKey] = progress
        }
        if contextSessions.isEmpty {
            contexts.removeValue(forKey: contextKey)
        } else {
            contexts[contextKey] = contextSessions
        }
        persist()
    }

    private func persist() {
        if contexts.isEmpty {
            defaults.removeObject(forKey: storageKey)
            NotificationCenter.default.post(name: .benchChecklistDidChange, object: self)
            return
        }
        if let data = try? JSONEncoder().encode(contexts) {
            defaults.set(data, forKey: storageKey)
        }
        NotificationCenter.default.post(name: .benchChecklistDidChange, object: self)
    }

    private static func load(from defaults: UserDefaults, key: String) -> [String: [String: BenchSessionChecklistProgress]] {
        guard let data = defaults.data(forKey: key) else {
            return [:]
        }
        if let scoped = try? JSONDecoder().decode([String: [String: BenchSessionChecklistProgress]].self, from: data) {
            return scoped
        }
        if let legacy = try? JSONDecoder().decode([String: BenchSessionChecklistProgress].self, from: data),
           !legacy.isEmpty {
            return [defaultContextKey: legacy]
        }
        return [:]
    }
}
