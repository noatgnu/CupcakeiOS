import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct HTMLText: View {
    let html: String
    var baseFontSize: CGFloat? = nil

    @AppStorage("stepDetailUseCustomFontSize") private var useCustomFontSize = false
    @AppStorage("stepDetailFontSize") private var customFontSize: Double = Double(HTMLText.defaultBodyPointSize)

    @State private var parsed: AttributedString?

    private var resolvedPointSize: CGFloat {
        if let baseFontSize, baseFontSize > 0 {
            return baseFontSize
        }
        return useCustomFontSize && customFontSize > 0 ? CGFloat(customFontSize) : Self.defaultBodyPointSize
    }

    private var cacheKey: String {
        "\(resolvedPointSize)|\(html)"
    }

    var body: some View {
        Group {
            if let resolved = parsed ?? Self.cachedAttributedString(forKey: cacheKey) {
                Text(resolved)
            } else {
                Text(Self.lightweightPlainText(from: html))
                    .font(.system(size: resolvedPointSize))
            }
        }
        .task(id: cacheKey) {
            guard html.contains("<"), Self.cachedAttributedString(forKey: cacheKey) == nil else { return }
            parsed = await Self.parseAndCache(html: html, pointSize: resolvedPointSize, cacheKey: cacheKey)
        }
    }

    private static let cache = NSCache<NSString, NSAttributedString>()

    private static func cachedAttributedString(forKey key: String) -> AttributedString? {
        guard let cached = cache.object(forKey: key as NSString) else { return nil }
        return AttributedString(cached)
    }

    @MainActor
    private static func parseAndCache(html: String, pointSize: CGFloat, cacheKey: String) async -> AttributedString? {
        let sanitized = stripNonBodyBlocks(from: html)
        guard let data = sanitized.data(using: .utf8) else { return nil }
        guard let nsAttributed = try? NSMutableAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { return nil }

        while nsAttributed.length > 0 {
            let lastChar = (nsAttributed.string as NSString).character(at: nsAttributed.length - 1)
            if lastChar == 10 || lastChar == 13 || lastChar == 32 {
                nsAttributed.deleteCharacters(in: NSRange(location: nsAttributed.length - 1, length: 1))
            } else {
                break
            }
        }

        let fullRange = NSRange(location: 0, length: nsAttributed.length)
        nsAttributed.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            nsAttributed.addAttribute(.font, value: Self.systemFont(matching: value as? PlatformFont, pointSize: pointSize), range: range)
        }
        nsAttributed.enumerateAttribute(.backgroundColor, in: fullRange) { bgValue, range, _ in
            if bgValue == nil {
                nsAttributed.removeAttribute(.foregroundColor, range: range)
                nsAttributed.addAttribute(.foregroundColor, value: Self.labelColor, range: range)
            }
        }
        cache.setObject(nsAttributed, forKey: cacheKey as NSString)
        return AttributedString(nsAttributed)
    }

    #if os(iOS)
    private typealias PlatformFont = UIFont
    #elseif os(macOS)
    private typealias PlatformFont = NSFont
    #endif

    #if os(iOS)
    static let defaultBodyPointSize: CGFloat = UIFont.preferredFont(forTextStyle: .body).pointSize
    private static let labelColor: UIColor = .label
    #elseif os(macOS)
    static let defaultBodyPointSize: CGFloat = NSFont.systemFontSize
    private static let labelColor: NSColor = .labelColor
    #endif

    private static func systemFont(matching originalFont: PlatformFont?, pointSize: CGFloat) -> PlatformFont {
        #if os(iOS)
        let traits = originalFont?.fontDescriptor.symbolicTraits ?? []
        let isBold = traits.contains(.traitBold)
        let isItalic = traits.contains(.traitItalic)
        var font = isBold ? UIFont.boldSystemFont(ofSize: pointSize) : UIFont.systemFont(ofSize: pointSize)
        if isItalic, let italicDescriptor = font.fontDescriptor.withSymbolicTraits(traits.union(.traitItalic)) {
            font = UIFont(descriptor: italicDescriptor, size: pointSize)
        }
        return font
        #elseif os(macOS)
        let traits = originalFont?.fontDescriptor.symbolicTraits ?? []
        let isBold = traits.contains(.bold)
        let isItalic = traits.contains(.italic)
        let manager = NSFontManager.shared
        var font = NSFont.systemFont(ofSize: pointSize)
        if isBold { font = manager.convert(font, toHaveTrait: .boldFontMask) }
        if isItalic { font = manager.convert(font, toHaveTrait: .italicFontMask) }
        return font
        #endif
    }

    private static let tagPattern = try! NSRegularExpression(pattern: "<[^>]+>", options: [])

    private static func stripNonBodyBlocks(from html: String) -> String {
        html
            .replacingOccurrences(of: "(?is)<head\\b[^>]*>.*?</head\\s*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style\\b[^>]*>.*?</style\\s*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<script\\b[^>]*>.*?</script\\s*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<!--.*?-->", with: "", options: .regularExpression)
    }

    static func lightweightPlainText(from html: String) -> String {
        guard html.contains("<") else { return html }
        let cleaned = stripNonBodyBlocks(from: html)
        let range = NSRange(cleaned.startIndex..., in: cleaned)
        let stripped = tagPattern.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: " ")
        return stripped
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func plainText(from html: String) -> String {
        guard html.contains("<") else { return html }
        let cleaned = html
            .replacingOccurrences(of: "(?is)<head\\b[^>]*>.*?</head\\s*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style\\b[^>]*>.*?</style\\s*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<script\\b[^>]*>.*?</script\\s*>", with: "", options: .regularExpression)
        guard let data = cleaned.data(using: .utf8),
              let nsAttributed = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
                documentAttributes: nil
              ) else { return cleaned }
        return nsAttributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
