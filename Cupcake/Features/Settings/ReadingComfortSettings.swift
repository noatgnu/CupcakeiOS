import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum ReadingComfortKeys {
    static let protocolLineSpacing = "readingComfort.protocolLineSpacing"
    static let useAtkinsonHyperlegible = "readingComfort.useAtkinsonHyperlegible"
}

enum ProtocolLineSpacing: String, CaseIterable, Identifiable {
    case normal
    case relaxed
    case wide

    var id: String { rawValue }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .relaxed: "Relaxed"
        case .wide: "Wide"
        }
    }

    var lineHeightMultiple: CGFloat {
        switch self {
        case .normal: 1.0
        case .relaxed: 1.35
        case .wide: 1.7
        }
    }

    var swiftUILineSpacing: CGFloat {
        switch self {
        case .normal: 0
        case .relaxed: 5
        case .wide: 10
        }
    }
}

enum AtkinsonHyperlegibleFonts {
    static let regularPostScriptName = "AtkinsonHyperlegible-Regular"
    static let boldPostScriptName = "AtkinsonHyperlegible-Bold"
    static let italicPostScriptName = "AtkinsonHyperlegible-Italic"
    static let boldItalicPostScriptName = "AtkinsonHyperlegible-BoldItalic"

    private static let resourceNames = [
        regularPostScriptName,
        boldPostScriptName,
        italicPostScriptName,
        boldItalicPostScriptName
    ]

    nonisolated(unsafe) private static var didRegister = false

    static func registerIfNeeded(in bundle: Bundle = .main) {
        guard !didRegister else { return }
        didRegister = true
        for name in resourceNames {
            if let url = bundle.url(forResource: name, withExtension: "ttf")
                ?? bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
                ?? bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Resources/Fonts") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    static func postScriptName(isBold: Bool, isItalic: Bool) -> String {
        switch (isBold, isItalic) {
        case (true, true): boldItalicPostScriptName
        case (true, false): boldPostScriptName
        case (false, true): italicPostScriptName
        case (false, false): regularPostScriptName
        }
    }
}

struct RGBColorComponents: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }

    var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }

    static func contrastRatio(_ first: RGBColorComponents, _ second: RGBColorComponents) -> Double {
        let l1 = max(first.relativeLuminance, second.relativeLuminance)
        let l2 = min(first.relativeLuminance, second.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }
}

enum ReadingComfortColors {
    static let highContrastPrimaryLightFill = RGBColorComponents(red: 0.0, green: 0.231, blue: 0.557)
    static let highContrastPrimaryLightForeground = RGBColorComponents(red: 1.0, green: 1.0, blue: 1.0)
    static let highContrastPrimaryDarkFill = RGBColorComponents(red: 0.486, green: 0.761, blue: 1.0)
    static let highContrastPrimaryDarkForeground = RGBColorComponents(red: 0.0, green: 0.0, blue: 0.0)

    static let highContrastAlertLightFill = RGBColorComponents(red: 0.620, green: 0.043, blue: 0.059)
    static let highContrastAlertLightForeground = RGBColorComponents(red: 1.0, green: 1.0, blue: 1.0)
    static let highContrastAlertDarkFill = RGBColorComponents(red: 1.0, green: 0.478, blue: 0.451)
    static let highContrastAlertDarkForeground = RGBColorComponents(red: 0.0, green: 0.0, blue: 0.0)

    static let highContrastSuccessLightFill = RGBColorComponents(red: 0.055, green: 0.341, blue: 0.114)
    static let highContrastSuccessLightForeground = RGBColorComponents(red: 1.0, green: 1.0, blue: 1.0)
    static let highContrastSuccessDarkFill = RGBColorComponents(red: 0.431, green: 0.906, blue: 0.529)
    static let highContrastSuccessDarkForeground = RGBColorComponents(red: 0.0, green: 0.0, blue: 0.0)

    static let highContrastSurfaceLight = RGBColorComponents(red: 1.0, green: 1.0, blue: 1.0)
    static let highContrastSurfaceDark = RGBColorComponents(red: 0.0, green: 0.0, blue: 0.0)
    static let highContrastTextLight = RGBColorComponents(red: 0.0, green: 0.0, blue: 0.0)
    static let highContrastTextDark = RGBColorComponents(red: 1.0, green: 1.0, blue: 1.0)

    static func primaryFill(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return .accentColor }
        return (colorScheme == .dark ? highContrastPrimaryDarkFill : highContrastPrimaryLightFill).swiftUIColor
    }

    static func primaryForeground(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return .white }
        return (colorScheme == .dark ? highContrastPrimaryDarkForeground : highContrastPrimaryLightForeground).swiftUIColor
    }

    static func alertFill(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return .red }
        return (colorScheme == .dark ? highContrastAlertDarkFill : highContrastAlertLightFill).swiftUIColor
    }

    static func alertForeground(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return .white }
        return (colorScheme == .dark ? highContrastAlertDarkForeground : highContrastAlertLightForeground).swiftUIColor
    }

    static func successFill(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return .green }
        return (colorScheme == .dark ? highContrastSuccessDarkFill : highContrastSuccessLightFill).swiftUIColor
    }

    static func successForeground(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return .white }
        return (colorScheme == .dark ? highContrastSuccessDarkForeground : highContrastSuccessLightForeground).swiftUIColor
    }

    static func cardSurface(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        if increasedContrast {
            return (colorScheme == .dark ? highContrastSurfaceDark : highContrastSurfaceLight).swiftUIColor
        }
        #if os(iOS)
        return Color(uiColor: .systemBackground)
        #else
        return Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static func cardBorder(for colorScheme: ColorScheme, increasedContrast: Bool) -> Color {
        if increasedContrast {
            return (colorScheme == .dark ? highContrastTextDark : highContrastTextLight).swiftUIColor
        }
        return Color.secondary.opacity(0.35)
    }
}
