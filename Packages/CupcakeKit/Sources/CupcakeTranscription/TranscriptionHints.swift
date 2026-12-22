import Foundation

public enum TranscriptionHints {
    public static let appleContextualStringLimit = 100

    public static func deduplicated(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for term in terms {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    public static func appleContextualStrings(_ vocabulary: [String]) -> [String] {
        Array(deduplicated(vocabulary).prefix(appleContextualStringLimit))
    }
}
