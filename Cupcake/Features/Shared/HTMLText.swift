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
    @AppStorage(ReadingComfortKeys.protocolLineSpacing) private var lineSpacingRaw = ProtocolLineSpacing.normal.rawValue
    @AppStorage(ReadingComfortKeys.useAtkinsonHyperlegible) private var useAtkinsonFont = false
    @Environment(\.legibilityWeight) private var legibilityWeight
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    @State private var parsed: AttributedString?
    @State private var parsedKey: String?

    private var lineSpacing: ProtocolLineSpacing {
        ProtocolLineSpacing(rawValue: lineSpacingRaw) ?? .normal
    }

    private var forceBold: Bool {
        legibilityWeight == .bold
    }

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
        let textStyle: UIFont.TextStyle = unscaled >= 19 ? .title3 : .body
        return UIFontMetrics(forTextStyle: textStyle).scaledValue(for: unscaled, compatibleWith: traits)
        #else
        return unscaled
        #endif
    }

    private var cacheKey: String {
        #if os(iOS)
        "\(Int(resolvedPointSize.rounded()))|\(dynamicTypeSize)|\(useAtkinsonFont ? 1 : 0)|\(lineSpacing.rawValue)|\(forceBold ? 1 : 0)|\(html)"
        #else
        "\(Int(resolvedPointSize.rounded()))|\(useAtkinsonFont ? 1 : 0)|\(lineSpacing.rawValue)|\(forceBold ? 1 : 0)|\(html)"
        #endif
    }

    private var fallbackSwiftUIFont: Font {
        if useAtkinsonFont {
            let psName = AtkinsonHyperlegibleFonts.postScriptName(isBold: forceBold, isItalic: false)
            return .custom(psName, fixedSize: resolvedPointSize)
        }
        return forceBold ? .system(size: resolvedPointSize, weight: .bold) : .system(size: resolvedPointSize)
    }

    var body: some View {
        Group {
            if let resolved = Self.cachedAttributedString(forKey: cacheKey) ?? (parsedKey == cacheKey ? parsed : nil) {
                Text(resolved)
                    .lineSpacing(lineSpacing.swiftUILineSpacing)
            } else {
                Text(Self.lightweightPlainText(from: html))
                    .font(fallbackSwiftUIFont)
                    .lineSpacing(lineSpacing.swiftUILineSpacing)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .task(id: cacheKey) {
            let key = cacheKey
            guard html.contains("<"), Self.cachedAttributedString(forKey: key) == nil else { return }
            #if os(iOS)
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
            let result = await Self.parseAndCache(
                html: html,
                unscaledPointSize: unscaledPointSize,
                traits: traits,
                useAtkinsonFont: useAtkinsonFont,
                lineSpacing: lineSpacing,
                forceBold: forceBold,
                cacheKey: key
            )
            #else
            let result = await Self.parseAndCache(
                html: html,
                unscaledPointSize: unscaledPointSize,
                useAtkinsonFont: useAtkinsonFont,
                lineSpacing: lineSpacing,
                forceBold: forceBold,
                cacheKey: key
            )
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
    static func buildNSAttributedString(
        html: String,
        unscaledPointSize: CGFloat,
        traits: UITraitCollection = UITraitCollection(preferredContentSizeCategory: .large),
        useAtkinsonFont: Bool = false,
        lineSpacing: ProtocolLineSpacing = .normal,
        forceBold: Bool = false
    ) -> NSAttributedString? {
        if useAtkinsonFont {
            AtkinsonHyperlegibleFonts.registerIfNeeded()
        }
        let sanitized = stripNonBodyBlocks(from: html)
        guard let data = sanitized.data(using: .utf8) else { return nil }
        guard let nsAttributed = try? NSMutableAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { return nil }

        trimTrailingWhitespace(nsAttributed)

        let fullRange = NSRange(location: 0, length: nsAttributed.length)
        nsAttributed.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            let font = Self.resolvedFont(
                matching: value as? PlatformFont,
                unscaledPointSize: unscaledPointSize,
                traits: traits,
                useAtkinsonFont: useAtkinsonFont,
                forceBold: forceBold
            )
            nsAttributed.addAttribute(.font, value: font, range: range)
        }
        nsAttributed.enumerateAttribute(.backgroundColor, in: fullRange) { bgValue, range, _ in
            if bgValue == nil {
                nsAttributed.removeAttribute(.foregroundColor, range: range)
                nsAttributed.addAttribute(.foregroundColor, value: Self.labelColor, range: range)
            }
        }
        applyLineSpacing(lineSpacing, to: nsAttributed, fullRange: fullRange)
        return nsAttributed
    }

    @MainActor
    private static func parseAndCache(
        html: String,
        unscaledPointSize: CGFloat,
        traits: UITraitCollection,
        useAtkinsonFont: Bool,
        lineSpacing: ProtocolLineSpacing,
        forceBold: Bool,
        cacheKey: String
    ) async -> AttributedString? {
        guard let nsAttributed = buildNSAttributedString(
            html: html,
            unscaledPointSize: unscaledPointSize,
            traits: traits,
            useAtkinsonFont: useAtkinsonFont,
            lineSpacing: lineSpacing,
            forceBold: forceBold
        ) else { return nil }
        cache.setObject(nsAttributed, forKey: cacheKey as NSString)
        return AttributedString(nsAttributed)
    }
    #else
    @MainActor
    static func buildNSAttributedString(
        html: String,
        unscaledPointSize: CGFloat,
        useAtkinsonFont: Bool = false,
        lineSpacing: ProtocolLineSpacing = .normal,
        forceBold: Bool = false
    ) -> NSAttributedString? {
        if useAtkinsonFont {
            AtkinsonHyperlegibleFonts.registerIfNeeded()
        }
        let sanitized = stripNonBodyBlocks(from: html)
        guard let data = sanitized.data(using: .utf8) else { return nil }
        guard let nsAttributed = try? NSMutableAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { return nil }

        trimTrailingWhitespace(nsAttributed)

        let fullRange = NSRange(location: 0, length: nsAttributed.length)
        nsAttributed.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            let font = Self.resolvedFont(
                matching: value as? PlatformFont,
                pointSize: unscaledPointSize,
                useAtkinsonFont: useAtkinsonFont,
                forceBold: forceBold
            )
            nsAttributed.addAttribute(.font, value: font, range: range)
        }
        nsAttributed.enumerateAttribute(.backgroundColor, in: fullRange) { bgValue, range, _ in
            if bgValue == nil {
                nsAttributed.removeAttribute(.foregroundColor, range: range)
                nsAttributed.addAttribute(.foregroundColor, value: Self.labelColor, range: range)
            }
        }
        applyLineSpacing(lineSpacing, to: nsAttributed, fullRange: fullRange)
        return nsAttributed
    }

    @MainActor
    private static func parseAndCache(
        html: String,
        unscaledPointSize: CGFloat,
        useAtkinsonFont: Bool,
        lineSpacing: ProtocolLineSpacing,
        forceBold: Bool,
        cacheKey: String
    ) async -> AttributedString? {
        guard let nsAttributed = buildNSAttributedString(
            html: html,
            unscaledPointSize: unscaledPointSize,
            useAtkinsonFont: useAtkinsonFont,
            lineSpacing: lineSpacing,
            forceBold: forceBold
        ) else { return nil }
        cache.setObject(nsAttributed, forKey: cacheKey as NSString)
        return AttributedString(nsAttributed)
    }
    #endif

    private static func trimTrailingWhitespace(_ nsAttributed: NSMutableAttributedString) {
        while nsAttributed.length > 0 {
            let lastChar = (nsAttributed.string as NSString).character(at: nsAttributed.length - 1)
            if lastChar == 10 || lastChar == 13 || lastChar == 32 {
                nsAttributed.deleteCharacters(in: NSRange(location: nsAttributed.length - 1, length: 1))
            } else {
                break
            }
        }
    }

    private static func applyLineSpacing(_ lineSpacing: ProtocolLineSpacing, to nsAttributed: NSMutableAttributedString, fullRange: NSRange) {
        guard fullRange.length > 0, lineSpacing != .normal else { return }
        nsAttributed.enumerateAttribute(.paragraphStyle, in: fullRange) { value, range, _ in
            let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            style.lineHeightMultiple = lineSpacing.lineHeightMultiple
            nsAttributed.addAttribute(.paragraphStyle, value: style, range: range)
        }
    }

    #if os(iOS)
    typealias PlatformFont = UIFont
    static let defaultBodyPointSize: CGFloat = 17
    private static let labelColor: UIColor = .label

    private static func resolvedFont(
        matching originalFont: PlatformFont?,
        unscaledPointSize: CGFloat,
        traits: UITraitCollection,
        useAtkinsonFont: Bool,
        forceBold: Bool
    ) -> PlatformFont {
        let symbolicTraits = originalFont?.fontDescriptor.symbolicTraits ?? []
        let isBold = forceBold || symbolicTraits.contains(.traitBold)
        let isItalic = symbolicTraits.contains(.traitItalic)
        var base: UIFont
        if useAtkinsonFont,
           let custom = UIFont(name: AtkinsonHyperlegibleFonts.postScriptName(isBold: isBold, isItalic: isItalic), size: unscaledPointSize) {
            base = custom
        } else {
            base = isBold ? UIFont.boldSystemFont(ofSize: unscaledPointSize) : UIFont.systemFont(ofSize: unscaledPointSize)
            if isItalic, let italicDescriptor = base.fontDescriptor.withSymbolicTraits(symbolicTraits.union(.traitItalic)) {
                base = UIFont(descriptor: italicDescriptor, size: unscaledPointSize)
            }
        }
        let textStyle: UIFont.TextStyle = unscaledPointSize >= 19 ? .title3 : .body
        return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: base, compatibleWith: traits)
    }
    #elseif os(macOS)
    typealias PlatformFont = NSFont
    static let defaultBodyPointSize: CGFloat = NSFont.systemFontSize
    private static let labelColor: NSColor = .labelColor

    private static func resolvedFont(
        matching originalFont: PlatformFont?,
        pointSize: CGFloat,
        useAtkinsonFont: Bool,
        forceBold: Bool
    ) -> PlatformFont {
        let traits = originalFont?.fontDescriptor.symbolicTraits ?? []
        let isBold = forceBold || traits.contains(.bold)
        let isItalic = traits.contains(.italic)
        if useAtkinsonFont,
           let custom = NSFont(name: AtkinsonHyperlegibleFonts.postScriptName(isBold: isBold, isItalic: isItalic), size: pointSize) {
            return custom
        }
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
