import Foundation

public enum BenchTimerMilestone: String, CaseIterable, Hashable, Sendable {
    case oneMinute
    case tenSeconds
    case done

    public var earconKind: BenchEarconKind {
        switch self {
        case .oneMinute, .tenSeconds:
            return .timerWarning
        case .done:
            return .timerDone
        }
    }

    public func message(for stepLabel: String) -> String {
        switch self {
        case .oneMinute:
            return "1 minute remaining on \(stepLabel)."
        case .tenSeconds:
            return "10 seconds remaining on \(stepLabel)."
        case .done:
            return "Timer complete for \(stepLabel)."
        }
    }
}

public struct BenchRunningTimerSnapshot: Equatable, Sendable {
    public let id: String
    public let stepLabel: String
    public let runSignature: String
    public let totalDurationSeconds: Int
    public let remainingSeconds: Int

    public init(
        id: String,
        stepLabel: String,
        runSignature: String,
        totalDurationSeconds: Int,
        remainingSeconds: Int
    ) {
        self.id = id
        self.stepLabel = stepLabel
        self.runSignature = runSignature
        self.totalDurationSeconds = totalDurationSeconds
        self.remainingSeconds = remainingSeconds
    }
}

public struct BenchTimerMilestoneEvent: Equatable, Sendable {
    public let timerID: String
    public let stepLabel: String
    public let milestone: BenchTimerMilestone

    public var message: String {
        milestone.message(for: stepLabel)
    }

    public var earconKind: BenchEarconKind {
        milestone.earconKind
    }

    public init(timerID: String, stepLabel: String, milestone: BenchTimerMilestone) {
        self.timerID = timerID
        self.stepLabel = stepLabel
        self.milestone = milestone
    }
}

public struct BenchTimerMilestoneTracker: Sendable {
    private struct TrackedRun {
        var signature: String
        var fired: Set<BenchTimerMilestone>
    }

    private var runsByTimerID: [String: TrackedRun] = [:]

    public init() {}

    public mutating func evaluate(runningTimers: [BenchRunningTimerSnapshot]) -> [BenchTimerMilestoneEvent] {
        let activeIDs = Set(runningTimers.map(\.id))
        runsByTimerID = runsByTimerID.filter { activeIDs.contains($0.key) }

        var events: [BenchTimerMilestoneEvent] = []
        for timer in runningTimers {
            guard timer.totalDurationSeconds > 0 else { continue }
            var run = runsByTimerID[timer.id]
            if run == nil || run?.signature != timer.runSignature {
                var initialFired: Set<BenchTimerMilestone> = []
                let firstSeenSeconds = min(timer.totalDurationSeconds, timer.remainingSeconds)
                if firstSeenSeconds <= 60 {
                    initialFired.insert(.oneMinute)
                }
                if firstSeenSeconds <= 10 {
                    initialFired.insert(.tenSeconds)
                }
                if timer.remainingSeconds <= 0 {
                    initialFired.insert(.done)
                }
                run = TrackedRun(signature: timer.runSignature, fired: initialFired)
            }
            guard var current = run else { continue }

            if timer.remainingSeconds <= 0 {
                if !current.fired.contains(.done) {
                    current.fired.insert(.oneMinute)
                    current.fired.insert(.tenSeconds)
                    current.fired.insert(.done)
                    events.append(BenchTimerMilestoneEvent(
                        timerID: timer.id,
                        stepLabel: timer.stepLabel,
                        milestone: .done
                    ))
                }
            } else if timer.remainingSeconds <= 10 {
                if !current.fired.contains(.tenSeconds) {
                    current.fired.insert(.oneMinute)
                    current.fired.insert(.tenSeconds)
                    events.append(BenchTimerMilestoneEvent(
                        timerID: timer.id,
                        stepLabel: timer.stepLabel,
                        milestone: .tenSeconds
                    ))
                }
            } else if timer.remainingSeconds <= 60 {
                if !current.fired.contains(.oneMinute) {
                    current.fired.insert(.oneMinute)
                    events.append(BenchTimerMilestoneEvent(
                        timerID: timer.id,
                        stepLabel: timer.stepLabel,
                        milestone: .oneMinute
                    ))
                }
            }

            runsByTimerID[timer.id] = current
        }
        return events
    }

    public mutating func reset() {
        runsByTimerID.removeAll()
    }
}
