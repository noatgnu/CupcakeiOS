import Foundation

public enum SpokenTermNormalizer {
    private static let maxWindow = 6

    private static let units: [String: Int] = [
        "zero": 0, "oh": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
        "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]

    private static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]

    private static let tokenPattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+", options: [])

    private struct Piece {
        let range: Range<String.Index>
        let key: String
    }

    public static func normalize(_ text: String, terms: [String], spokenForms: [String: String] = [:]) -> String {
        let lookup = buildLookup(terms: terms, spokenForms: spokenForms)
        guard !lookup.isEmpty, !text.isEmpty else { return text }
        let pieces = self.pieces(in: text)
        guard !pieces.isEmpty else { return text }

        var replacements: [(Range<String.Index>, String)] = []
        var index = 0
        while index < pieces.count {
            var matched: (end: Int, canonical: String)?
            var key = ""
            var end = index
            while end < pieces.count, end - index < maxWindow {
                if end > index, !joinable(text[pieces[end - 1].range.upperBound..<pieces[end].range.lowerBound]) { break }
                key += pieces[end].key
                if let canonical = lookup[key] {
                    matched = (end, canonical)
                }
                end += 1
            }
            if let matched {
                let range = pieces[index].range.lowerBound..<pieces[matched.end].range.upperBound
                if text[range] != matched.canonical {
                    replacements.append((range, matched.canonical))
                }
                index = matched.end + 1
            } else {
                index += 1
            }
        }

        var result = text
        for (range, canonical) in replacements.reversed() {
            result.replaceSubrange(range, with: canonical)
        }
        return result
    }

    public static func key(for phrase: String) -> String {
        pieces(in: phrase).map(\.key).joined()
    }

    static func isEligible(_ term: String) -> Bool {
        if term.contains(where: \.isNumber) { return true }
        if term.contains("-") { return true }
        return term.dropFirst().contains(where: \.isUppercase)
    }

    private static func buildLookup(terms: [String], spokenForms: [String: String]) -> [String: String] {
        var lookup: [String: String] = [:]
        for term in terms {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isEligible(trimmed) else { continue }
            let termKey = key(for: trimmed)
            guard termKey.count >= 3, lookup[termKey] == nil else { continue }
            lookup[termKey] = trimmed
        }
        for (spoken, canonical) in spokenForms {
            let spokenKey = key(for: spoken)
            let trimmed = canonical.trimmingCharacters(in: .whitespacesAndNewlines)
            guard spokenKey.count >= 3, !trimmed.isEmpty else { continue }
            lookup[spokenKey] = trimmed
        }
        return lookup
    }

    private static func pieces(in text: String) -> [Piece] {
        let nsRange = NSRange(text.startIndex..., in: text)
        let tokens: [(Range<String.Index>, String)] = tokenPattern.matches(in: text, options: [], range: nsRange).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            return (range, text[range].lowercased())
        }
        var pieces: [Piece] = []
        var index = 0
        while index < tokens.count {
            let (range, word) = tokens[index]
            if let tensValue = tens[word] {
                if index + 1 < tokens.count, let unit = units[tokens[index + 1].1], unit > 0, unit < 10,
                   joinable(text[range.upperBound..<tokens[index + 1].0.lowerBound]) {
                    pieces.append(Piece(range: range.lowerBound..<tokens[index + 1].0.upperBound, key: String(tensValue + unit)))
                    index += 2
                    continue
                }
                pieces.append(Piece(range: range, key: String(tensValue)))
            } else if let unit = units[word] {
                pieces.append(Piece(range: range, key: String(unit)))
            } else {
                pieces.append(Piece(range: range, key: word))
            }
            index += 1
        }
        return pieces
    }

    private static func joinable(_ gap: Substring) -> Bool {
        gap.allSatisfy { $0 == " " || $0 == "-" || $0 == "\u{2011}" }
    }
}
