import CoreGraphics
import Foundation

public struct BenchSevenSegmentGeometry: Equatable, Sendable {
    public var digitsBeforeDecimalPoint: Int?
    public var hasDegreeSign: Bool

    public init(digitsBeforeDecimalPoint: Int?, hasDegreeSign: Bool) {
        self.digitsBeforeDecimalPoint = digitsBeforeDecimalPoint
        self.hasDegreeSign = hasDegreeSign
    }

    enum Shape: Equatable {
        case tall
        case bottomOnly
        case topOnly
        case other
    }

    public static func analyze(_ cgImage: CGImage) -> BenchSevenSegmentGeometry {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 8, height > 8 else { return BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: nil, hasDegreeSign: false) }
        var gray = [UInt8](repeating: 255, count: width * height)
        guard let ctx = CGContext(
            data: &gray,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: nil, hasDegreeSign: false)
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return analyze(ink: gray.map { $0 < 128 }, width: width, height: height)
    }

    static func analyze(ink: [Bool], width: Int, height: Int) -> BenchSevenSegmentGeometry {
        var columnTop = [Int](repeating: Int.max, count: width)
        var columnBottom = [Int](repeating: -1, count: width)
        var inkTop = Int.max
        var inkBottom = -1
        for y in 0..<height {
            for x in 0..<width where ink[y * width + x] {
                columnTop[x] = min(columnTop[x], y)
                columnBottom[x] = max(columnBottom[x], y)
                inkTop = min(inkTop, y)
                inkBottom = max(inkBottom, y)
            }
        }
        let extent = inkBottom - inkTop
        guard extent > 8 else { return BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: nil, hasDegreeSign: false) }

        var shapes: [Shape] = []
        var x = 0
        while x < width {
            guard columnBottom[x] >= 0 else {
                x += 1
                continue
            }
            var top = Int.max
            var bottom = -1
            let start = x
            while x < width, columnBottom[x] >= 0 {
                top = min(top, columnTop[x])
                bottom = max(bottom, columnBottom[x])
                x += 1
            }
            guard x - start >= 2 else { continue }
            let relativeTop = Double(top - inkTop) / Double(extent)
            let relativeBottom = Double(bottom - inkTop) / Double(extent)
            shapes.append(classify(relativeTop: relativeTop, relativeBottom: relativeBottom))
        }
        return summarize(shapes)
    }

    static func classify(relativeTop: Double, relativeBottom: Double) -> Shape {
        if relativeBottom - relativeTop >= 0.55 { return .tall }
        if relativeTop >= 0.7 { return .bottomOnly }
        if relativeBottom <= 0.5, relativeBottom - relativeTop <= 0.3 { return .topOnly }
        return .other
    }

    static func summarize(_ shapes: [Shape]) -> BenchSevenSegmentGeometry {
        guard let firstTall = shapes.firstIndex(of: .tall) else {
            return BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: nil, hasDegreeSign: false)
        }
        var talls = 0
        var digitsBeforeDecimalPoint: Int?
        var hasDegreeSign = false
        for shape in shapes[firstTall...] {
            switch shape {
            case .tall:
                talls += 1
            case .bottomOnly where digitsBeforeDecimalPoint == nil && !hasDegreeSign:
                digitsBeforeDecimalPoint = talls
            case .topOnly where talls > 0:
                hasDegreeSign = true
            default:
                break
            }
        }
        return BenchSevenSegmentGeometry(digitsBeforeDecimalPoint: digitsBeforeDecimalPoint, hasDegreeSign: hasDegreeSign)
    }

    public func repair(rawText: String) -> String {
        var text = rawText
        if let digitsBeforeDecimalPoint,
           let range = text.range(of: #"\d+(?:[.,]\d+)?"#, options: .regularExpression) {
            let number = String(text[range])
            if !number.contains("."), !number.contains(","), digitsBeforeDecimalPoint > 0, digitsBeforeDecimalPoint < number.count {
                let index = number.index(number.startIndex, offsetBy: digitsBeforeDecimalPoint)
                text.replaceSubrange(range, with: number[..<index] + "." + number[index...])
            }
        }
        if hasDegreeSign, !text.contains("°"), !text.contains("º") {
            if let percent = text.range(of: #"\s*%"#, options: .regularExpression) {
                text.replaceSubrange(percent, with: " °")
            } else if text.range(of: #"\d\s*[A-Za-z]"#, options: .regularExpression) == nil {
                text += " °"
            }
        }
        return text
    }
}
