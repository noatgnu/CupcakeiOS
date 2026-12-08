import Foundation

public enum BenchBLEInstrumentCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case balance
    case pHMeter
    case thermometer
    case pipette
    case environmental
    case generic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balance: return "Balance"
        case .pHMeter: return "pH Meter"
        case .thermometer: return "Thermometer"
        case .pipette: return "Smart Pipette"
        case .environmental: return "Environmental Sensor"
        case .generic: return "BLE Lab Sensor"
        }
    }
}

public struct BenchBLEReading: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let deviceName: String
    public let category: BenchBLEInstrumentCategory
    public let label: String
    public let value: Double
    public let unit: String
    public let isStable: Bool
    public let rawPayload: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        deviceName: String,
        category: BenchBLEInstrumentCategory,
        label: String,
        value: Double,
        unit: String,
        isStable: Bool = true,
        rawPayload: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.deviceName = deviceName
        self.category = category
        self.label = label
        self.value = value
        self.unit = unit
        self.isStable = isStable
        self.rawPayload = rawPayload
    }

    public var formattedValue: String {
        let formattedNumber = BenchBLEGATTParser.formatNumber(value, unit: unit)
        if unit == "pH" {
            return "pH \(formattedNumber)"
        }
        if unit.isEmpty {
            return formattedNumber
        }
        return "\(formattedNumber) \(unit)"
    }
}

public enum BenchBLEGATTUUIDs {
    public static let healthThermometerService = "00001809-0000-1000-8000-00805F9B34FB"
    public static let temperatureMeasurementChar = "00002A1C-0000-1000-8000-00805F9B34FB"

    public static let environmentalSensingService = "0000181A-0000-1000-8000-00805F9B34FB"
    public static let essTemperatureChar = "00002A6E-0000-1000-8000-00805F9B34FB"
    public static let essHumidityChar = "00002A6F-0000-1000-8000-00805F9B34FB"
    public static let essPressureChar = "00002A6D-0000-1000-8000-00805F9B34FB"

    public static let weightScaleService = "0000181D-0000-1000-8000-00805F9B34FB"
    public static let weightMeasurementChar = "00002A9D-0000-1000-8000-00805F9B34FB"

    public static let nordicUARTService = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let nordicUARTRXChar = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let nordicUARTTXChar = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"

    public static let hm10SerialService = "0000FFE0-0000-1000-8000-00805F9B34FB"
    public static let hm10SerialChar = "0000FFE1-0000-1000-8000-00805F9B34FB"

    public static let microchipUARTService = "49535343-FE7D-4AE5-8FA9-9FAFD205E455"
    public static let microchipUARTTXChar = "49535343-1E4D-4BD9-BA61-23C647249616"
    public static let microchipUARTRXChar = "49535343-8841-43F4-A8D4-ECBE34729BB3"

    public static let knownServiceUUIDs: [String] = [
        healthThermometerService,
        environmentalSensingService,
        weightScaleService,
        nordicUARTService,
        hm10SerialService,
        microchipUARTService,
    ]

    public static let serialNotifyCharacteristics: Set<String> = [
        nordicUARTTXChar,
        hm10SerialChar,
        microchipUARTTXChar,
    ]

    public static let serialWriteCharacteristics: Set<String> = [
        nordicUARTRXChar,
        hm10SerialChar,
        microchipUARTRXChar,
    ]

    public static func normalizeUUID(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.count == 4 {
            return "0000\(upper)-0000-1000-8000-00805F9B34FB"
        }
        return upper
    }

    public static func profileDisplayName(forServiceUUIDs uuids: [String]) -> String? {
        let normalized = Set(uuids.map(normalizeUUID))
        if normalized.contains(weightScaleService) { return "BLE Weight Scale" }
        if normalized.contains(healthThermometerService) { return "BLE Thermometer" }
        if normalized.contains(environmentalSensingService) { return "Environmental Sensor" }
        if normalized.contains(nordicUARTService) { return "Nordic UART Instrument" }
        if normalized.contains(hm10SerialService) { return "BLE Serial Adapter" }
        if normalized.contains(microchipUARTService) { return "Transparent UART Instrument" }
        return nil
    }
}

public struct BenchBLELineAccumulator: Sendable {
    private var buffer: String = ""

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        guard let chunk = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii),
              !chunk.isEmpty else {
            return []
        }
        buffer.append(chunk)
        let hasLineBreak = buffer.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
        if !hasLineBreak {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 4,
               !BenchBLEGATTParser.parseSerialLine(trimmed, deviceName: "").isEmpty {
                buffer = ""
                return [trimmed]
            }
            if buffer.count > 512 {
                buffer = String(buffer.suffix(256))
            }
            return []
        }
        let normalized = buffer.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let parts = normalized.components(separatedBy: "\n")
        if normalized.hasSuffix("\n") {
            buffer = ""
            return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        } else {
            buffer = parts.last ?? ""
            return parts.dropLast().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
    }

    public mutating func reset() {
        buffer = ""
    }
}

public enum BenchBLEGATTParser {
    public static func parseCharacteristic(
        uuid: String,
        data: Data,
        deviceName: String,
        timestamp: Date = Date()
    ) -> [BenchBLEReading] {
        let normalized = BenchBLEGATTUUIDs.normalizeUUID(uuid)
        switch normalized {
        case BenchBLEGATTUUIDs.temperatureMeasurementChar:
            return parseHealthThermometer(data: data, deviceName: deviceName, timestamp: timestamp).map { [$0] } ?? []
        case BenchBLEGATTUUIDs.essTemperatureChar:
            return parseESSTemperature(data: data, deviceName: deviceName, timestamp: timestamp).map { [$0] } ?? []
        case BenchBLEGATTUUIDs.essHumidityChar:
            return parseESSHumidity(data: data, deviceName: deviceName, timestamp: timestamp).map { [$0] } ?? []
        case BenchBLEGATTUUIDs.essPressureChar:
            return parseESSPressure(data: data, deviceName: deviceName, timestamp: timestamp).map { [$0] } ?? []
        case BenchBLEGATTUUIDs.weightMeasurementChar:
            return parseWeightScale(data: data, deviceName: deviceName, timestamp: timestamp).map { [$0] } ?? []
        default:
            guard let line = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
                return []
            }
            return parseSerialLine(line, deviceName: deviceName, timestamp: timestamp)
        }
    }

    public static func parseHealthThermometer(
        data: Data,
        deviceName: String,
        timestamp: Date = Date()
    ) -> BenchBLEReading? {
        guard data.count >= 5 else { return nil }
        let bytes = [UInt8](data)
        let isFahrenheit = (bytes[0] & 0x01) != 0
        guard let temp = decodeIEEE11073Float(bytes[1], bytes[2], bytes[3], bytes[4]) else {
            return nil
        }
        return BenchBLEReading(
            timestamp: timestamp,
            deviceName: deviceName,
            category: .thermometer,
            label: "Temperature",
            value: temp,
            unit: isFahrenheit ? "°F" : "°C",
            isStable: true,
            rawPayload: data.map { String(format: "%02X", $0) }.joined(separator: " ")
        )
    }

    public static func parseESSTemperature(
        data: Data,
        deviceName: String,
        timestamp: Date = Date()
    ) -> BenchBLEReading? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        let raw = Int16(bitPattern: UInt16(bytes[0]) | (UInt16(bytes[1]) << 8))
        guard raw != Int16.min else { return nil }
        let celsius = Double(raw) * 0.01
        return BenchBLEReading(
            timestamp: timestamp,
            deviceName: deviceName,
            category: .environmental,
            label: "Temperature",
            value: celsius,
            unit: "°C",
            isStable: true,
            rawPayload: data.map { String(format: "%02X", $0) }.joined(separator: " ")
        )
    }

    public static func parseESSHumidity(
        data: Data,
        deviceName: String,
        timestamp: Date = Date()
    ) -> BenchBLEReading? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        let raw = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        guard raw != 0xFFFF else { return nil }
        let rh = Double(raw) * 0.01
        return BenchBLEReading(
            timestamp: timestamp,
            deviceName: deviceName,
            category: .environmental,
            label: "Humidity",
            value: rh,
            unit: "%RH",
            isStable: true,
            rawPayload: data.map { String(format: "%02X", $0) }.joined(separator: " ")
        )
    }

    public static func parseESSPressure(
        data: Data,
        deviceName: String,
        timestamp: Date = Date()
    ) -> BenchBLEReading? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        let raw = UInt32(bytes[0])
            | (UInt32(bytes[1]) << 8)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 24)
        let kpa = Double(raw) * 0.0001
        return BenchBLEReading(
            timestamp: timestamp,
            deviceName: deviceName,
            category: .environmental,
            label: "Pressure",
            value: kpa,
            unit: "kPa",
            isStable: true,
            rawPayload: data.map { String(format: "%02X", $0) }.joined(separator: " ")
        )
    }

    public static func parseWeightScale(
        data: Data,
        deviceName: String,
        timestamp: Date = Date()
    ) -> BenchBLEReading? {
        guard data.count >= 3 else { return nil }
        let bytes = [UInt8](data)
        let isImperial = (bytes[0] & 0x01) != 0
        let raw = UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)
        guard raw != 0xFFFF else { return nil }
        if isImperial {
            let lbs = Double(raw) * 0.01
            return BenchBLEReading(
                timestamp: timestamp,
                deviceName: deviceName,
                category: .balance,
                label: "Mass",
                value: lbs,
                unit: "lb",
                isStable: true,
                rawPayload: data.map { String(format: "%02X", $0) }.joined(separator: " ")
            )
        }
        let kg = Double(raw) * 0.005
        let useGrams = kg < 1.0
        return BenchBLEReading(
            timestamp: timestamp,
            deviceName: deviceName,
            category: .balance,
            label: "Mass",
            value: useGrams ? kg * 1000.0 : kg,
            unit: useGrams ? "g" : "kg",
            isStable: true,
            rawPayload: data.map { String(format: "%02X", $0) }.joined(separator: " ")
        )
    }

    public static func parseSerialLine(
        _ rawLine: String,
        deviceName: String,
        timestamp: Date = Date()
    ) -> [BenchBLEReading] {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let upper = trimmed.uppercased()
        let isUnstable = upper.hasPrefix("S D ")
            || upper.hasPrefix("US,")
            || upper.hasPrefix("US ")
            || upper.contains("UNSTABLE")
            || upper.contains("DYNAMIC")
        let isStable = !isUnstable

        let segments = trimmed
            .replacingOccurrences(of: ";", with: ",")
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var readings: [BenchBLEReading] = []
        for segment in segments {
            if let parsed = parseSingleSerialSegment(segment, fullRaw: trimmed, deviceName: deviceName, isStable: isStable, timestamp: timestamp) {
                readings.append(parsed)
            }
        }
        if readings.isEmpty,
           let parsed = parseSingleSerialSegment(trimmed, fullRaw: trimmed, deviceName: deviceName, isStable: isStable, timestamp: timestamp) {
            readings.append(parsed)
        }
        return readings
    }

    private static func parseSingleSerialSegment(
        _ segment: String,
        fullRaw: String,
        deviceName: String,
        isStable: Bool,
        timestamp: Date
    ) -> BenchBLEReading? {
        let phPrefixPattern = #"(?:^|\b)pH\s*[:=]?\s*([+-]?\d+(?:\.\d+)?)\b"#
        if let match = firstMatch(pattern: phPrefixPattern, in: segment, options: .caseInsensitive),
           let valStr = captureGroup(1, from: match, in: segment),
           let value = Double(valStr),
           value >= 0.0, value <= 14.5 {
            return BenchBLEReading(
                timestamp: timestamp,
                deviceName: deviceName,
                category: .pHMeter,
                label: "pH",
                value: value,
                unit: "pH",
                isStable: isStable,
                rawPayload: fullRaw
            )
        }

        let valueUnitPattern = #"([+-]?\s*\d+(?:\.\d+)?)\s*(µg|μg|ug|mg|kg|g|µL|μL|uL|mL|L|pH|mV|°C|°F|C|F|%RH|%|kPa|hPa|rpm|µS/cm|uS/cm|mS/cm)\b"#
        if let match = firstMatch(pattern: valueUnitPattern, in: segment, options: .caseInsensitive),
           let rawNum = captureGroup(1, from: match, in: segment),
           let rawUnit = captureGroup(2, from: match, in: segment) {
            let cleanedNum = rawNum.replacingOccurrences(of: " ", with: "")
            guard let value = Double(cleanedNum) else { return nil }
            let (canonicalUnit, category, label) = canonicalizeUnit(rawUnit, contextSegment: segment)
            return BenchBLEReading(
                timestamp: timestamp,
                deviceName: deviceName,
                category: category,
                label: label,
                value: value,
                unit: canonicalUnit,
                isStable: isStable,
                rawPayload: fullRaw
            )
        }

        return nil
    }

    private static func canonicalizeUnit(_ raw: String, contextSegment: String) -> (String, BenchBLEInstrumentCategory, String) {
        let lower = raw.lowercased()
        switch lower {
        case "µg", "μg", "ug": return ("µg", .balance, "Mass")
        case "mg": return ("mg", .balance, "Mass")
        case "g": return ("g", .balance, "Mass")
        case "kg": return ("kg", .balance, "Mass")
        case "µl", "μl", "ul": return ("µL", .pipette, "Volume")
        case "ml": return ("mL", .pipette, "Volume")
        case "l": return ("L", .pipette, "Volume")
        case "ph": return ("pH", .pHMeter, "pH")
        case "mv": return ("mV", .pHMeter, "Potential")
        case "°c", "c": return ("°C", .thermometer, "Temperature")
        case "°f", "f": return ("°F", .thermometer, "Temperature")
        case "%rh", "%":
            let isHumidity = contextSegment.lowercased().contains("rh") || contextSegment.lowercased().contains("hum")
            return (isHumidity ? "%RH" : "%", .environmental, isHumidity ? "Humidity" : "Level")
        case "kpa": return ("kPa", .environmental, "Pressure")
        case "hpa": return ("hPa", .environmental, "Pressure")
        case "rpm": return ("rpm", .generic, "Speed")
        case "µs/cm", "us/cm": return ("µS/cm", .pHMeter, "Conductivity")
        case "ms/cm": return ("mS/cm", .pHMeter, "Conductivity")
        default: return (raw, .generic, "Reading")
        }
    }

    private static func decodeIEEE11073Float(_ b0: UInt8, _ b1: UInt8, _ b2: UInt8, _ b3: UInt8) -> Double? {
        let rawMantissa = UInt32(b0) | (UInt32(b1) << 8) | (UInt32(b2) << 16)
        var mantissa = Int32(bitPattern: rawMantissa)
        if (mantissa & 0x0080_0000) != 0 {
            mantissa |= Int32(bitPattern: 0xFF00_0000)
        }
        if mantissa == 0x007F_FFFF || mantissa == 0x0080_0000 || mantissa == 0x007F_FFFE || mantissa == 0x0080_0002 {
            return nil
        }
        let exponent = Int8(bitPattern: b3)
        return Double(mantissa) * pow(10.0, Double(exponent))
    }

    public static func formatNumber(_ value: Double, unit: String) -> String {
        switch unit {
        case "g", "mg", "µg":
            if abs(value) < 10.0 {
                return String(format: "%.4f", value)
            }
            return String(format: "%.3f", value)
        case "pH":
            return String(format: "%.2f", value)
        case "°C", "°F", "%RH", "µL", "mL":
            return String(format: "%.1f", value)
        case "kg", "kPa":
            return String(format: "%.3f", value)
        default:
            return String(format: "%.2f", value)
        }
    }

    private static func firstMatch(pattern: String, in text: String, options: NSRegularExpression.Options = []) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func captureGroup(_ index: Int, from match: NSTextCheckingResult, in text: String) -> String? {
        guard index < match.numberOfRanges else { return nil }
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }
}

public enum BenchBLESessionFormatter {
    public static func formatSnapshotNote(readings: [BenchBLEReading]) -> String {
        guard let first = readings.first else { return "" }
        let joined = readings.map { reading in
            let stability = reading.isStable ? "" : " (unstable)"
            return "\(reading.formattedValue)\(stability)"
        }.joined(separator: ", ")
        return "[BLE · \(first.deviceName)] \(joined)"
    }

    public static func formatContinuousLogNote(deviceName: String, readings: [BenchBLEReading]) -> String {
        guard !readings.isEmpty else { return "" }
        let grouped = Dictionary(grouping: readings, by: { $0.label })
        let summaries = grouped.keys.sorted().compactMap { label -> String? in
            guard let list = grouped[label], let last = list.last else { return nil }
            let values = list.map(\.value)
            guard let minVal = values.min(), let maxVal = values.max() else { return nil }
            let minStr = BenchBLEGATTParser.formatNumber(minVal, unit: last.unit)
            let maxStr = BenchBLEGATTParser.formatNumber(maxVal, unit: last.unit)
            let lastStr = last.formattedValue
            return "\(label): \(lastStr) (min \(minStr), max \(maxStr), n=\(list.count))"
        }
        return "[BLE Stream · \(deviceName)] \(summaries.joined(separator: "; "))"
    }

    public static func exportCSV(readings: [BenchBLEReading]) -> String {
        guard let start = readings.first?.timestamp else {
            return "elapsed_s,timestamp_iso,device,label,value,unit,stable,raw\n"
        }
        let iso = ISO8601DateFormatter()
        var lines = ["elapsed_s,timestamp_iso,device,label,value,unit,stable,raw"]
        for reading in readings {
            let elapsed = String(format: "%.2f", reading.timestamp.timeIntervalSince(start))
            let ts = iso.string(from: reading.timestamp)
            let cols = [
                elapsed,
                ts,
                escapeCSV(reading.deviceName),
                escapeCSV(reading.label),
                String(reading.value),
                escapeCSV(reading.unit),
                reading.isStable ? "true" : "false",
                escapeCSV(reading.rawPayload),
            ]
            lines.append(cols.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func escapeCSV(_ value: String) -> String {
        let needsQuotes = value.unicodeScalars.contains { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }
        if needsQuotes {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
