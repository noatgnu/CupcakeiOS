import XCTest
@testable import Cupcake

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
final class ReadingComfortTests: XCTestCase {
    func testAtkinsonHyperlegibleSurvivesHTMLRoundTripWithBoldItalicAndColors() throws {
        AtkinsonHyperlegibleFonts.registerIfNeeded(in: Bundle(for: AppSession.self))

        let html = """
        <p>Add <b>50</b> <i>µL</i> of <span style="background-color:#cff4fc;color:#055160;font-weight:600;">&nbsp;Tris-HCl&nbsp;</span>.</p>
        """
        let attributed = try XCTUnwrap(
            HTMLText.buildNSAttributedString(
                html: html,
                unscaledPointSize: 18,
                useAtkinsonFont: true,
                lineSpacing: .relaxed
            )
        )

        let fullRange = NSRange(location: 0, length: attributed.length)
        var observedFonts: [String] = []
        attributed.enumerateAttribute(.font, in: fullRange) { value, _, _ in
            if let font = value as? HTMLText.PlatformFont {
                observedFonts.append(font.fontName)
            }
        }
        XCTAssertFalse(observedFonts.isEmpty)
        XCTAssertTrue(
            observedFonts.allSatisfy { $0.hasPrefix("AtkinsonHyperlegible") },
            "Expected every run to use Atkinson Hyperlegible, got \(observedFonts)"
        )
        XCTAssertTrue(observedFonts.contains(AtkinsonHyperlegibleFonts.regularPostScriptName))
        XCTAssertTrue(observedFonts.contains(AtkinsonHyperlegibleFonts.boldPostScriptName))
        XCTAssertTrue(observedFonts.contains(AtkinsonHyperlegibleFonts.italicPostScriptName))

        var observedMultiples: [CGFloat] = []
        attributed.enumerateAttribute(.paragraphStyle, in: fullRange) { value, _, _ in
            if let style = value as? NSParagraphStyle {
                observedMultiples.append(style.lineHeightMultiple)
            }
        }
        XCTAssertTrue(observedMultiples.contains { abs($0 - ProtocolLineSpacing.relaxed.lineHeightMultiple) < 0.01 })

        let plainText = attributed.string as NSString
        let addRange = plainText.range(of: "Add")
        XCTAssertNotEqual(addRange.location, NSNotFound)
        let fg = attributed.attribute(.foregroundColor, at: addRange.location, effectiveRange: nil)
        #if os(iOS)
        XCTAssertEqual(fg as? UIColor, UIColor.label)
        #elseif os(macOS)
        XCTAssertEqual(fg as? NSColor, NSColor.labelColor)
        #endif
    }

    func testIncreaseContrastTokensReachAtLeastSevenToOne() {
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastPrimaryLightForeground,
                ReadingComfortColors.highContrastPrimaryLightFill
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastPrimaryDarkForeground,
                ReadingComfortColors.highContrastPrimaryDarkFill
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastAlertLightForeground,
                ReadingComfortColors.highContrastAlertLightFill
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastAlertDarkForeground,
                ReadingComfortColors.highContrastAlertDarkFill
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastSuccessLightForeground,
                ReadingComfortColors.highContrastSuccessLightFill
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastSuccessDarkForeground,
                ReadingComfortColors.highContrastSuccessDarkFill
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastTextLight,
                ReadingComfortColors.highContrastSurfaceLight
            ),
            7.0
        )
        XCTAssertGreaterThanOrEqual(
            RGBColorComponents.contrastRatio(
                ReadingComfortColors.highContrastTextDark,
                ReadingComfortColors.highContrastSurfaceDark
            ),
            7.0
        )
    }

    func testProtocolLineSpacingMultiplesAreMonotonic() {
        XCTAssertEqual(ProtocolLineSpacing.normal.lineHeightMultiple, 1.0)
        XCTAssertGreaterThan(ProtocolLineSpacing.relaxed.lineHeightMultiple, ProtocolLineSpacing.normal.lineHeightMultiple)
        XCTAssertGreaterThan(ProtocolLineSpacing.wide.lineHeightMultiple, ProtocolLineSpacing.relaxed.lineHeightMultiple)
    }
}
