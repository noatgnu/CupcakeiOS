import Foundation
import Testing

@testable import CupcakeTranscription

@Suite("BenchSevenSegmentGeometry")
struct BenchSevenSegmentGeometryTests {
    private func canvas(width: Int, height: Int, boxes: [(x: Range<Int>, y: Range<Int>)]) -> [Bool] {
        var ink = [Bool](repeating: false, count: width * height)
        for box in boxes {
            for y in box.y {
                for x in box.x {
                    ink[y * width + x] = true
                }
            }
        }
        return ink
    }

    @Test("finds the decimal point and degree sign on a seven-segment reading")
    func findsDecimalPointAndDegreeSign() {
        let ink = canvas(width: 200, height: 60, boxes: [
            (10..<30, 5..<55),
            (40..<60, 5..<55),
            (66..<72, 48..<55),
            (80..<100, 5..<55),
            (120..<128, 15..<24),
            (134..<150, 15..<40),
        ])
        let geometry = BenchSevenSegmentGeometry.analyze(ink: ink, width: 200, height: 60)
        #expect(geometry == BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: 2, hasDegreeSign: true))
    }

    @Test("a printed percent sign is not mistaken for a degree sign")
    func percentIsNotADegreeSign() {
        let ink = canvas(width: 200, height: 60, boxes: [
            (10..<30, 5..<55),
            (36..<42, 48..<55),
            (50..<70, 5..<55),
            (80..<100, 5..<55),
        ])
        let geometry = BenchSevenSegmentGeometry.analyze(ink: ink, width: 200, height: 60)
        #expect(geometry == BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: 1, hasDegreeSign: false))
    }

    @Test("a minus sign before the digits is ignored")
    func minusSignIgnored() {
        let ink = canvas(width: 200, height: 60, boxes: [
            (2..<8, 27..<31),
            (10..<30, 5..<55),
            (40..<60, 5..<55),
        ])
        let geometry = BenchSevenSegmentGeometry.analyze(ink: ink, width: 200, height: 60)
        #expect(geometry == BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: nil, hasDegreeSign: false))
    }

    @Test("repairs a dropped decimal point and a degree sign read as percent")
    func repairsText() {
        let geometry = BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: 2, hasDegreeSign: true)
        #expect(geometry.repair(rawText: "315%") == "31.5 °")
        #expect(geometry.repair(rawText: "375") == "37.5 °")
        #expect(geometry.repair(rawText: "37.5°") == "37.5°")
        #expect(BenchOCRParser.parse(rawText: geometry.repair(rawText: "315%")).value == 31.5)
    }

    @Test("leaves readings alone when the image shows no decimal point or degree sign")
    func leavesReadingsAlone() {
        let none = BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: nil, hasDegreeSign: false)
        #expect(none.repair(rawText: "5.0 % CO2") == "5.0 % CO2")
        #expect(none.repair(rawText: "1200 rpm") == "1200 rpm")
        let dotOnly = BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: 1, hasDegreeSign: false)
        #expect(dotOnly.repair(rawText: "0.2458 g") == "0.2458 g")
        #expect(dotOnly.repair(rawText: "742 pH") == "7.42 pH")
    }

    @Test("a degree sign without a scale letter is recorded as degrees, not guessed")
    func degreeWithoutScaleIsNotGuessed() {
        #expect(BenchOCRParser.parse(rawText: "37.5°").unit == "°")
        #expect(BenchOCRParser.parse(rawText: "37.5°%").unit == "°")
        #expect(BenchOCRParser.parse(rawText: "38.5 °с").unit == "°C")
        #expect(BenchOCRParser.parse(rawText: "98.6 °F").unit == "°F")
        #expect(BenchOCRParser.parse(rawText: "5.0 %").unit == "%")
    }
}
