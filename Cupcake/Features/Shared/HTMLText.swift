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
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    @State private var parsed: AttributedString?
    @State private var parsedKey: String?

    private var unscaledPointSize: CGFloat {
        if let baseFontSize, baseFontSize > 0 {
            return baseFontSize
        }
        return useCustomFontSize && customFontSize > 0 ? CGFloat(customFontSize) : Self.defaultBodyPointSize
    }

    private var resolvedPointSize: CGFloat {
        let unscaled = unscaledPointSize
        #if os(iOS)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFontMetrics(forTextStyle: .body).scaledValue(for: unscaled, compatibleWith: traits)
        #else
        return unscaled
        #endif
    }

    private var cacheKey: String {
        #if os(iOS)
        "\(Int(resolvedPointSize.rounded()))|\(dynamicTypeSize)|\(html)"
        #else
        "\(Int(resolvedPointSize.rounded()))|\(html)"
        #endif
    }

    var body: some View {
        Group {
            if let resolved = Self.cachedAttributedString(forKey: cacheKey) ?? (parsedKey == cacheKey ? parsed : nil) {
                Text(resolved)
            } else {
                Text(Self.lightweightPlainText(from: html))
                    .font(.system(size: resolvedPointSize))
            }
        }
        .task(id: cacheKey) {
            let key = cacheKey
            guard html.contains("<"), Self.cachedAttributedString(forKey: key) == nil else { return }
            #if os(iOS)
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
            let result = await Self.parseAndCache(html: html, unscaledPointSize: unscaledPointSize, traits: traits, cacheKey: key)
            #else
            let result = await Self.parseAndCache(html: html, unscaledPointSize: unscaledPointSize, cacheKey: key)
            #endif
            parsedKey = key
            parsed = result
        }
    }

    private static let cache = NSCache<NSString, NSAttributedString>()

    private static func cachedAttributedString(forKey key: String) -> AttributedString? {
        guard let cached = cache.object(forKey: key as NSString) else { return nil }
        return AttributedString(cached)
    }

    #if os(iOS)
    @MainActor
    private static func parseAndCache(html: String, unscaledPointSize: CGFloat, traits: UITraitCollection, cacheKey: String) async -> AttributedString? {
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
            nsAttributed.addAttribute(.font, value: Self.systemFont(matching: value as? PlatformFont, unscaledPointSize: unscaledPointSize, traits: traits), range: range)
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
    #else
    @MainActor
    private static func parseAndCache(html: String, unscaledPointSize: CGFloat, cacheKey: String) async -> AttributedString? {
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
            nsAttributed.addAttribute(.font, value: Self.systemFont(matching: value as? PlatformFont, pointSize: unscaledPointSize), range: range)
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
    #endif

    #if os(iOS)
    private typealias PlatformFont = UIFont
    #elseif os(macOS)
    private typealias PlatformFont = NSFont
    #endif

    #if os(iOS)
    static let defaultBodyPointSize: CGFloat = 17
    private static let labelColor: UIColor = .label
    #elseif os(macOS)
    static let defaultBodyPointSize: CGFloat = NSFont.systemFontSize
    private static let labelColor: NSColor = .labelColor
    #endif

    #if os(iOS)
    private static func systemFont(matching originalFont: PlatformFont?, unscaledPointSize: CGFloat, traits: UITraitCollection) -> PlatformFont {
        let symbolicTraits = originalFont?.fontDescriptor.symbolicTraits ?? []
        let isBold = symbolicTraits.contains(.traitBold)
        let isItalic = symbolicTraits.contains(.traitItalic)
        var base = isBold ? UIFont.boldSystemFont(ofSize: unscaledPointSize) : UIFont.systemFont(ofSize: unscaledPointSize)
        if isItalic, let italicDescriptor = base.fontDescriptor.withSymbolicTraits(symbolicTraits.union(.traitItalic)) {
            base = UIFont(descriptor: italicDescriptor, size: unscaledPointSize)
        }
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base, compatibleWith: traits)
    }
    #elseif os(macOS)
    private static func systemFont(matching originalFont: PlatformFont?, pointSize: CGFloat) -> PlatformFont {
        let traits = originalFont?.fontDescriptor.symbolicTraits ?? []
        let isBold = traits.contains(.bold)
        let isItalic = traits.contains(.italic)
        let manager = NSFontManager.shared
        var font = NSFont.systemFont(ofSize: pointSize)
        if isBold { font = manager.convert(font, toHaveTrait: .boldFontMask) }
        if isItalic { font = manager.convert(font, toHaveTrait: .italicFontMask) }
        return font
    }
    #endif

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
