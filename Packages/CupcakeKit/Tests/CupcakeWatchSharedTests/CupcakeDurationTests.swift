import Testing
@testable import CupcakeWatchShared

@Suite("CupcakeDuration")
struct CupcakeDurationTests {
    @Test("Compact labels match the web client's duration format")
    func compactMatchesWeb() {
        #expect(CupcakeDuration.compact(0) == "0s")
        #expect(CupcakeDuration.compact(45) == "45s")
        #expect(CupcakeDuration.compact(1_200) == "20m")
        #expect(CupcakeDuration.compact(14_400) == "4h")
        #expect(CupcakeDuration.compact(5_415) == "1h 30m 15s")
        #expect(CupcakeDuration.compact(100_800) == "1d 4h")
        #expect(CupcakeDuration.compact(86_401) == "1d 1s")
    }

    @Test("Running timers show hours once they reach an hour")
    func clockShowsHours() {
        #expect(CupcakeDuration.clock(0) == "00:00")
        #expect(CupcakeDuration.clock(599) == "09:59")
        #expect(CupcakeDuration.clock(3_599) == "59:59")
        #expect(CupcakeDuration.clock(14_400) == "4:00:00")
        #expect(CupcakeDuration.clock(100_815) == "28:00:15")
        #expect(CupcakeDuration.clock(-5) == "00:00")
    }

    @Test("Spoken labels use whole words")
    func spokenWords() {
        #expect(CupcakeDuration.spoken(14_400) == "4 hours")
        #expect(CupcakeDuration.spoken(3_661) == "1 hour 1 minute 1 second")
        #expect(CupcakeDuration.spoken(0) == "0 seconds")
    }

    @Test("Short durations inside spoken text become words")
    func speakable() {
        #expect(CupcakeDuration.speakable("Timer started (4h).") == "Timer started (4 hours).")
        #expect(CupcakeDuration.speakable("Start step timer (1h 30m 1s)") == "Start step timer (1 hour 30 minutes 1 second)")
        #expect(CupcakeDuration.speakable("You said 1d 4h") == "You said 1 day 4 hours")
        #expect(CupcakeDuration.speakable("Spin at 5000 rpm in 10 mM Tris, 2.5h, 5ms") == "Spin at 5000 rpm in 10 mM Tris, 2.5h, 5ms")
    }

    @Test("Day, hour, minute and second fields resolve to seconds and back")
    func partsRoundTrip() {
        let parts = CupcakeDurationParts(days: 1, hours: 2, minutes: 3, seconds: 4)
        #expect(parts.totalSeconds == 93_784)
        #expect(CupcakeDurationParts(totalSeconds: 93_784) == parts)
        #expect(CupcakeDurationParts(minutes: 90).totalSeconds == 5_400)
        #expect(CupcakeDurationParts(totalSeconds: 5_400) == CupcakeDurationParts(hours: 1, minutes: 30))
    }
}
