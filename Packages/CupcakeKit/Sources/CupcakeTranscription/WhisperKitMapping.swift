import Foundation

public enum WhisperKitMapping {
    public static func whisperLanguageCode(from localeIdentifier: String) -> String {
        Locale(identifier: localeIdentifier).language.languageCode?.identifier ?? "en"
    }

    public static func scriptNormalized(_ text: String, languageCode: String) -> String {
        guard Locale(identifier: languageCode).language.script?.identifier == "Hans" || languageCode.lowercased().hasPrefix("zh-cn") else { return text }
        return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }

    public static func makeSegment(text: String, start: Float, end: Float) -> TranscriptionSegment {
        TranscriptionSegment(text: stripSpecialTokens(from: text), timestamp: TimeInterval(start), duration: TimeInterval(end - start))
    }

    public static let maxPromptTokens = 224

    public static func glossaryPrompt(vocabulary: [String]) -> String? {
        guard !vocabulary.isEmpty else { return nil }
        return "Glossary: " + vocabulary.joined(separator: ", ")
    }

    public static func budgetedGlossaryTokens(
        vocabulary: [String],
        maxTokens: Int = maxPromptTokens,
        encode: (String) -> [Int]
    ) -> [Int] {
        var accepted: [String] = []
        var tokens: [Int] = []
        for term in TranscriptionHints.deduplicated(vocabulary) {
            guard let prompt = glossaryPrompt(vocabulary: accepted + [term]) else { continue }
            let candidate = encode(prompt)
            guard candidate.count <= maxTokens else { continue }
            accepted.append(term)
            tokens = candidate
        }
        return tokens
    }

    private static let specialTokenPattern = try! NSRegularExpression(pattern: "<\\|[^|]*\\|>", options: [])

    public static func stripSpecialTokens(from text: String) -> String {
        guard text.contains("<|") else { return text }
        let range = NSRange(text.startIndex..., in: text)
        let stripped = specialTokenPattern.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
