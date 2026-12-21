import CupcakeTranscription
import Foundation
import Testing

@testable import Cupcake

@MainActor
struct BenchAccessibilityFeedbackTests {
    @Test func skipsSpeechSynthesizerWhenVoiceOverIsRunning() {
        var spoken: [String] = []
        var announcements: [String] = []
        let feedback = BenchAudioFeedback(
            isScreenReaderActive: { true },
            announcementPoster: { announcements.append($0) },
            speechExecutor: { spoken.append($0) },
            hapticExecutor: { _ in },
            audioEarconExecutor: { _ in }
        )

        feedback.speak("Step 2 of 5", verbosity: .fullReadback)

        #expect(spoken.isEmpty)
        #expect(announcements.isEmpty)
    }

    @Test func silencedFeedbackPlaysNothingButKeepsVisualCue() {
        var spoken: [String] = []
        var haptics: [BenchEarconKind] = []
        var earcons: [BenchEarconKind] = []
        let feedback = BenchAudioFeedback(
            isScreenReaderActive: { false },
            announcementPoster: { _ in },
            speechExecutor: { spoken.append($0) },
            hapticExecutor: { haptics.append($0) },
            audioEarconExecutor: { earcons.append($0) },
            isSilenced: true
        )

        feedback.playEarcon(.captured, verbosity: .fullReadback)
        feedback.speak("Step 2 of 5", verbosity: .fullReadback)

        #expect(spoken.isEmpty)
        #expect(haptics.isEmpty)
        #expect(earcons.isEmpty)
        #expect(feedback.isSpeaking == false)
        #expect(feedback.lastCue?.kind == .captured)
    }

    @Test func postsAnnouncementOnlyWhenRequestedUnderVoiceOver() {
        var spoken: [String] = []
        var announcements: [String] = []
        let feedback = BenchAudioFeedback(
            isScreenReaderActive: { true },
            announcementPoster: { announcements.append($0) },
            speechExecutor: { spoken.append($0) },
            hapticExecutor: { _ in },
            audioEarconExecutor: { _ in }
        )

        feedback.speak("Add 50 microliters of buffer.", verbosity: .quiet, announceWhenScreenReaderActive: true)

        #expect(spoken.isEmpty)
        #expect(announcements == ["Add 50 microliters of buffer."])
    }

    @Test func speaksNormallyWhenVoiceOverIsOffAndVerbosityIsFullReadback() {
        var spoken: [String] = []
        let feedback = BenchAudioFeedback(
            isScreenReaderActive: { false },
            announcementPoster: { _ in },
            speechExecutor: { spoken.append($0) },
            hapticExecutor: { _ in },
            audioEarconExecutor: { _ in }
        )

        feedback.speak("Timer started.", verbosity: .earconsOnly)
        feedback.speak("Timer started.", verbosity: .fullReadback)

        #expect(spoken == ["Timer started."])
    }

    @Test func playsHapticAndRaisesCueEvenWhenQuiet() {
        var haptics: [BenchEarconKind] = []
        var audioEarcons: [BenchEarconKind] = []
        let feedback = BenchAudioFeedback(
            isScreenReaderActive: { false },
            announcementPoster: { _ in },
            speechExecutor: { _ in },
            hapticExecutor: { haptics.append($0) },
            audioEarconExecutor: { audioEarcons.append($0) }
        )

        feedback.playEarcon(.timerDone, verbosity: .quiet)
        #expect(haptics == [.timerDone])
        #expect(audioEarcons.isEmpty)
        #expect(feedback.lastCue?.kind == .timerDone)

        feedback.playEarcon(.error, verbosity: .earconsOnly)
        #expect(haptics == [.timerDone, .error])
        #expect(audioEarcons == [.error])
        #expect(feedback.lastCue?.kind == .error)
    }

    @Test func navigationEarconsSkipTheCueAndHapticsCanBeTurnedOff() {
        var haptics: [BenchEarconKind] = []
        let feedback = BenchAudioFeedback(
            isScreenReaderActive: { false },
            announcementPoster: { _ in },
            speechExecutor: { _ in },
            hapticExecutor: { haptics.append($0) },
            audioEarconExecutor: { _ in }
        )

        feedback.playEarcon(.captured, verbosity: .fullReadback, showsVisualCue: false)
        #expect(feedback.lastCue == nil)
        #expect(haptics == [.captured])

        feedback.hapticsEnabled = false
        feedback.playEarcon(.error, verbosity: .fullReadback)
        #expect(haptics == [.captured])
        #expect(feedback.lastCue?.kind == .error)
    }

    @Test func visualCueKeepsItsOwnMessageAndClearsWhenStatusMovesOn() {
        #expect(BenchVisualCue.raised(by: BenchEarconCue(kind: .confirmNeeded), status: "Confirm?") == nil)
        #expect(BenchVisualCue.raised(by: BenchEarconCue(kind: .listening), status: "Listening") == nil)

        let captured = BenchVisualCue.raised(by: BenchEarconCue(kind: .captured), status: "Photo saved.")
        #expect(captured?.message == "Photo saved.")
        #expect(captured?.survives(statusChangeTo: "Photo saved.") == true)
        #expect(captured?.survives(statusChangeTo: "Step 3 of 5") == false)
        #expect(captured?.isDismissible == false)

        let done = BenchVisualCue.raised(by: BenchEarconCue(kind: .timerDone), status: "Timer complete for Step 2.")
        #expect(done?.survives(statusChangeTo: "Step 3 of 5") == true)
        #expect(done?.isDismissible == true)

        let warning = BenchVisualCue.raised(by: BenchEarconCue(kind: .timerWarning), status: "1 minute remaining on Step 2.")
        #expect(warning?.survives(statusChangeTo: "Step 3 of 5") == false)
    }

    @Test func timerMilestoneTrackerFiresOneMinuteTenSecondsAndDoneOnce() {
        var tracker = BenchTimerMilestoneTracker()
        func snap(_ remaining: Int, total: Int = 120, sig: String = "t1#120") -> [BenchRunningTimerSnapshot] {
            [BenchRunningTimerSnapshot(id: "tk1", stepLabel: "Step 1", runSignature: sig, totalDurationSeconds: total, remainingSeconds: remaining)]
        }

        #expect(tracker.evaluate(runningTimers: snap(90)).isEmpty)

        let m60 = tracker.evaluate(runningTimers: snap(60))
        #expect(m60.map(\.milestone) == [.oneMinute])
        #expect(m60.first?.earconKind == .timerWarning)
        #expect(tracker.evaluate(runningTimers: snap(59)).isEmpty)

        let m10 = tracker.evaluate(runningTimers: snap(10))
        #expect(m10.map(\.milestone) == [.tenSeconds])
        #expect(tracker.evaluate(runningTimers: snap(5)).isEmpty)

        let done = tracker.evaluate(runningTimers: snap(0))
        #expect(done.map(\.milestone) == [.done])
        #expect(done.first?.earconKind == .timerDone)
        #expect(tracker.evaluate(runningTimers: snap(0)).isEmpty)

        #expect(tracker.evaluate(runningTimers: snap(120, total: 120, sig: "t2#120")).isEmpty)
        let rerun = tracker.evaluate(runningTimers: snap(60, total: 120, sig: "t2#120"))
        #expect(rerun.map(\.milestone) == [.oneMinute])
    }

    @Test func timerMilestoneTrackerStaysQuietForThresholdsPassedBeforeItWasSeen() {
        var tracker = BenchTimerMilestoneTracker()
        let expired = [BenchRunningTimerSnapshot(id: "tk4", stepLabel: "Step 4", runSignature: "e1#300", totalDurationSeconds: 300, remainingSeconds: 0)]
        #expect(tracker.evaluate(runningTimers: expired).isEmpty)
        #expect(tracker.evaluate(runningTimers: expired).isEmpty)

        var reopened = BenchTimerMilestoneTracker()
        #expect(reopened.evaluate(runningTimers: expired).isEmpty)

        var midway = BenchTimerMilestoneTracker()
        let at45 = [BenchRunningTimerSnapshot(id: "tk5", stepLabel: "Step 5", runSignature: "m1#300", totalDurationSeconds: 300, remainingSeconds: 45)]
        #expect(midway.evaluate(runningTimers: at45).isEmpty)
        let at10 = [BenchRunningTimerSnapshot(id: "tk5", stepLabel: "Step 5", runSignature: "m1#300", totalDurationSeconds: 300, remainingSeconds: 10)]
        #expect(midway.evaluate(runningTimers: at10).map(\.milestone) == [.tenSeconds])
    }

    @Test func timerMilestoneTrackerSkipsAlreadyPassedThresholdsForShortTimers() {
        var tracker = BenchTimerMilestoneTracker()
        let shortRun = [BenchRunningTimerSnapshot(id: "tk2", stepLabel: "Step 2", runSignature: "s1#30", totalDurationSeconds: 30, remainingSeconds: 30)]
        #expect(tracker.evaluate(runningTimers: shortRun).isEmpty)

        let atTen = [BenchRunningTimerSnapshot(id: "tk2", stepLabel: "Step 2", runSignature: "s1#30", totalDurationSeconds: 30, remainingSeconds: 10)]
        #expect(tracker.evaluate(runningTimers: atTen).map(\.milestone) == [.tenSeconds])

        let veryShort = [BenchRunningTimerSnapshot(id: "tk3", stepLabel: "Step 3", runSignature: "s2#5", totalDurationSeconds: 5, remainingSeconds: 5)]
        #expect(tracker.evaluate(runningTimers: veryShort).isEmpty)

        let veryShortDone = [BenchRunningTimerSnapshot(id: "tk3", stepLabel: "Step 3", runSignature: "s2#5", totalDurationSeconds: 5, remainingSeconds: 0)]
        #expect(tracker.evaluate(runningTimers: veryShortDone).map(\.milestone) == [.done])
    }
}
