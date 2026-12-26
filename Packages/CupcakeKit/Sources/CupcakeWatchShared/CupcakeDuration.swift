import Foundation

public struct CupcakeDurationParts: Equatable, Sendable {
    public var days: Int
    public var hours: Int
    public var minutes: Int
    public var seconds: Int

    public init(days: Int = 0, hours: Int = 0, minutes: Int = 0, seconds: Int = 0) {
        self.days = days
        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
    }

    public init(totalSeconds: Int) {
        var remaining = max(0, totalSeconds)
        days = remaining / 86_400
        remaining -= days * 86_400
        hours = remaining / 3_600
        remaining -= hours * 3_600
        minutes = remaining / 60
        seconds = remaining - minutes * 60
    }

    public var totalSeconds: Int {
        max(0, days) * 86_400 + max(0, hours) * 3_600 + max(0, minutes) * 60 + max(0, seconds)
    }
}

public enum CupcakeDuration {
    public static func compact(_ totalSeconds: Int) -> String {
        let parts = CupcakeDurationParts(totalSeconds: totalSeconds)
        var pieces: [String] = []
        if parts.days > 0 { pieces.append("\(parts.days)d") }
        if parts.hours > 0 { pieces.append("\(parts.hours)h") }
        if parts.minutes > 0 { pieces.append("\(parts.minutes)m") }
        if parts.seconds > 0 || pieces.isEmpty { pieces.append("\(parts.seconds)s") }
        return pieces.joined(separator: " ")
    }

    public static func spoken(_ totalSeconds: Int) -> String {
        let parts = CupcakeDurationParts(totalSeconds: totalSeconds)
        var pieces: [String] = []
        func add(_ value: Int, _ unit: String) {
            if value > 0 { pieces.append("\(value) \(unit)\(value == 1 ? "" : "s")") }
        }
        add(parts.days, "day")
        add(parts.hours, "hour")
        add(parts.minutes, "minute")
        add(parts.seconds, "second")
        return pieces.isEmpty ? "0 seconds" : pieces.joined(separator: " ")
    }

    public static func clock(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let hours = clamped / 3_600
        let minutes = (clamped % 3_600) / 60
        let seconds = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public static func speakable(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\w.])(\d+)([dhms])(?!\w)"#) else { return text }
        let units = ["d": "day", "h": "hour", "m": "minute", "s": "second"]
        var result = text
        let source = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            guard let value = Int(source.substring(with: match.range(at: 1))),
                  let unit = units[source.substring(with: match.range(at: 2))],
                  let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: "\(value) \(unit)\(value == 1 ? "" : "s")")
        }
        return result
    }
}
