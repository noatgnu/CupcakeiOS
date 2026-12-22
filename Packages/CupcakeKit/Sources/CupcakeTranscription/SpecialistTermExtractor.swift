import Foundation

public enum SpecialistTermExtractor {
    public static let maxTermWords = 4

    private static let unitWords: Set<String> = [
        "ml", "µl", "μl", "ul", "nl", "mg", "µg", "μg", "ug", "ng", "kg", "mm", "µm", "μm", "um", "nm", "pm",
        "mol", "mmol", "µmol", "nmol", "rpm", "rcf", "kda", "min", "mins", "sec", "secs", "hr", "hrs",
        "ph", "°c", "kv", "mv", "ma", "khz", "mhz", "ghz", "l", "g", "m", "h", "s", "x",
    ]

    private static let tokenSeparators = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: ",;:!?\"“”‘’'`/|=+*<>&…"))

    private static let edgeTrimCharacters = CharacterSet(charactersIn: ".,;:-–—_~")

    private static let htmlTagPattern = try! NSRegularExpression(pattern: "<[^>]+>", options: [])
    private static let templateTokenPattern = try! NSRegularExpression(pattern: "\\{\\{[^}]*\\}\\}", options: [])
    private static let bracketedSuffixPattern = try! NSRegularExpression(pattern: "\\s+[\\(\\[][^\\)\\]]*[\\)\\]]", options: [])

    static let commonWords: Set<String> = {
        guard let url = Bundle.module.url(forResource: "common-english-words", withExtension: "txt"),
              let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return Set(contents.split(whereSeparator: \.isNewline).map(String.init))
    }()

    public static func plainText(fromHTML html: String) -> String {
        var text = html
        if text.contains("<") {
            let range = NSRange(text.startIndex..., in: text)
            text = htmlTagPattern.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        if text.contains("{{") {
            let range = NSRange(text.startIndex..., in: text)
            text = templateTokenPattern.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        return text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }

    public static func terms(in text: String) -> [String] {
        let tokens = plainText(fromHTML: text)
            .components(separatedBy: tokenSeparators)
            .map(trimmedToken)
            .filter { !$0.isEmpty }
        var result: [String] = []
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            let followedByUnit = index + 2 < tokens.count && unitWords.contains(tokens[index + 2].lowercased())
            if index + 1 < tokens.count, !followedByUnit, let phrase = numberedPhrase(token, tokens[index + 1]) {
                result.append(phrase)
                index += 2
                continue
            }
            if isSpecialist(token) {
                result.append(token)
            }
            index += 1
        }
        return result
    }

    public static func cleanedReagentName(_ name: String) -> String {
        let range = NSRange(name.startIndex..., in: name)
        let stripped = bracketedSuffixPattern.stringByReplacingMatches(in: name, options: [], range: range, withTemplate: "")
        let words = stripped.split(whereSeparator: \.isWhitespace).map(String.init)
        return words.enumerated().map { index, word in
            guard index > 0, isTitleCaseCommonWord(word) else { return word }
            return word.lowercased()
        }
        .joined(separator: " ")
    }

    private static func isTitleCaseCommonWord(_ word: String) -> Bool {
        guard let first = word.first, first.isUppercase, word.allSatisfy(\.isLetter),
              !word.dropFirst().contains(where: \.isUppercase) else {
            return false
        }
        return isCommonWord(word.lowercased())
    }

    public static func wordCount(_ term: String) -> Int {
        term.split(whereSeparator: \.isWhitespace).count
    }

    public static func isSpecialist(_ token: String) -> Bool {
        let letterCount = token.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letterCount >= 2, token.count >= 3 else { return false }
        return isSpecialistPart(token)
    }

    public static func isCommonWord(_ lowercased: String) -> Bool {
        let words = commonWords
        if words.contains(lowercased) { return true }
        let stems: [(String, String)] = [("s", ""), ("es", ""), ("ed", ""), ("ed", "e"), ("d", ""), ("ing", ""), ("ing", "e")]
        for (suffix, replacement) in stems where lowercased.hasSuffix(suffix) && lowercased.count - suffix.count >= 3 {
            if words.contains(String(lowercased.dropLast(suffix.count)) + replacement) { return true }
        }
        return false
    }

    private static func isSpecialistPart(_ token: String) -> Bool {
        let lowercased = token.lowercased()
        if unitWords.contains(lowercased) { return false }
        let letters = token.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard letters.count >= 2 else { return false }
        if token.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) }) { return true }
        if token.contains("-") {
            return token.split(separator: "-").contains { isSpecialistPart(String($0)) }
        }
        if token.dropFirst().contains(where: \.isUppercase) { return true }
        let wordScalars = CharacterSet.letters.union(CharacterSet(charactersIn: "()[]"))
        guard token.unicodeScalars.allSatisfy({ wordScalars.contains($0) }) else { return false }
        return !isCommonWord(lowercased)
    }

    private static func numberedPhrase(_ first: String, _ second: String) -> String? {
        guard let initial = first.first, initial.isUppercase,
              first.allSatisfy(\.isLetter), first.count >= 3,
              let secondInitial = second.first, secondInitial.isNumber,
              second.count <= 6 else {
            return nil
        }
        let secondHasLetter = second.contains(where: \.isLetter)
        guard secondHasLetter || isSpecialist(first) else { return nil }
        return "\(first) \(second)"
    }

    private static func trimmedToken(_ raw: String) -> String {
        var token = raw.trimmingCharacters(in: edgeTrimCharacters)
        var changed = true
        while changed, !token.isEmpty {
            changed = false
            if let last = token.last, last == ")" || last == "]", unbalanced(token, closing: true) {
                token.removeLast()
                changed = true
            }
            if let first = token.first, first == "(" || first == "[", unbalanced(token, closing: false) {
                token.removeFirst()
                changed = true
            }
            if token.count >= 2, let first = token.first, let last = token.last,
               (first == "(" && last == ")") || (first == "[" && last == "]"),
               !token.dropFirst().dropLast().contains(where: { "()[]".contains($0) }) {
                token = String(token.dropFirst().dropLast())
                changed = true
            }
            let trimmed = token.trimmingCharacters(in: edgeTrimCharacters)
            if trimmed != token {
                token = trimmed
                changed = true
            }
        }
        return token
    }

    private static func unbalanced(_ token: String, closing: Bool) -> Bool {
        let opens = token.filter { $0 == "(" || $0 == "[" }.count
        let closes = token.filter { $0 == ")" || $0 == "]" }.count
        return closing ? closes > opens : opens > closes
    }
}
