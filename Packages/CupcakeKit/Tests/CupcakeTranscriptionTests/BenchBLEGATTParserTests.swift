import Foundation
import Testing
@testable import CupcakeTranscription

@Suite("BenchBLEGATTParser")
struct BenchBLEGATTParserTests {
    @Test("Decodes Health Thermometer IEEE-11073 FLOAT in Celsius and Fahrenheit")
    func parsesHealthThermometer() throws {
        let celsiusBytes = Data([0x00, 0x72, 0x01, 0x00, 0xFF])
        let celsius = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.temperatureMeasurementChar,
                data: celsiusBytes,
                deviceName: "LabTemp Pro"
            ).first
        )
        #expect(celsius.unit == "°C")
        #expect(abs(celsius.value - 37.0) < 0.01)
        #expect(celsius.category == .thermometer)
        #expect(celsius.formattedValue == "37.0 °C")

        let fahrenheitBytes = Data([0x01, 0xDA, 0x03, 0x00, 0xFF])
        let fahrenheit = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: "2A1C",
                data: fahrenheitBytes,
                deviceName: "LabTemp Pro"
            ).first
        )
        #expect(fahrenheit.unit == "°F")
        #expect(abs(fahrenheit.value - 98.6) < 0.01)
    }

    @Test("Decodes Environmental Sensing temperature, humidity, and pressure")
    func parsesEnvironmentalSensing() throws {
        let tempData = Data([0x96, 0x09])
        let temp = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.essTemperatureChar,
                data: tempData,
                deviceName: "Incubator Sensor"
            ).first
        )
        #expect(abs(temp.value - 24.54) < 0.001)
        #expect(temp.unit == "°C")

        let humData = Data([0xDC, 0x13])
        let hum = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.essHumidityChar,
                data: humData,
                deviceName: "Incubator Sensor"
            ).first
        )
        #expect(abs(hum.value - 50.84) < 0.001)
        #expect(hum.unit == "%RH")

        let pressData = Data([0x78, 0x70, 0x0F, 0x00])
        let press = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.essPressureChar,
                data: pressData,
                deviceName: "Incubator Sensor"
            ).first
        )
        #expect(abs(press.value - 101.1832) < 0.001)
        #expect(press.unit == "kPa")
    }

    @Test("Decodes Weight Scale SI and Imperial packets")
    func parsesWeightScale() throws {
        let siGramsData = Data([0x00, 0x64, 0x00])
        let siGrams = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.weightMeasurementChar,
                data: siGramsData,
                deviceName: "BLE Scale"
            ).first
        )
        #expect(siGrams.unit == "g")
        #expect(abs(siGrams.value - 500.0) < 0.001)

        let siKgData = Data([0x00, 0x90, 0x01])
        let siKg = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.weightMeasurementChar,
                data: siKgData,
                deviceName: "BLE Scale"
            ).first
        )
        #expect(siKg.unit == "kg")
        #expect(abs(siKg.value - 2.0) < 0.001)

        let lbData = Data([0x01, 0xF4, 0x01])
        let lb = try #require(
            BenchBLEGATTParser.parseCharacteristic(
                uuid: BenchBLEGATTUUIDs.weightMeasurementChar,
                data: lbData,
                deviceName: "BLE Scale"
            ).first
        )
        #expect(lb.unit == "lb")
        #expect(abs(lb.value - 5.0) < 0.001)
    }

    @Test("Parses Mettler Toledo MT-SICS, Ohaus, pH probe, and smart pipette serial lines")
    func parsesSerialInstruments() throws {
        let stableBalance = try #require(
            BenchBLEGATTParser.parseSerialLine("S S     12.3456 g", deviceName: "Mettler XPR").first
        )
        #expect(stableBalance.category == .balance)
        #expect(abs(stableBalance.value - 12.3456) < 0.0001)
        #expect(stableBalance.unit == "g")
        #expect(stableBalance.isStable == true)

        let unstableBalance = try #require(
            BenchBLEGATTParser.parseSerialLine("S D     12.3450 g", deviceName: "Mettler XPR").first
        )
        #expect(unstableBalance.isStable == false)

        let ohaus = try #require(
            BenchBLEGATTParser.parseSerialLine("ST,+0012.34 g", deviceName: "Ohaus Scout").first
        )
        #expect(ohaus.isStable == true)
        #expect(abs(ohaus.value - 12.34) < 0.001)

        let phProbe = BenchBLEGATTParser.parseSerialLine("pH 7.42, 23.4 C", deviceName: "Hanna HALO2")
        #expect(phProbe.count == 2)
        #expect(phProbe[0].category == .pHMeter)
        #expect(phProbe[0].formattedValue == "pH 7.42")
        #expect(phProbe[1].category == .thermometer)
        #expect(phProbe[1].formattedValue == "23.4 °C")

        let pipette = try #require(
            BenchBLEGATTParser.parseSerialLine("VOL 250.0 uL", deviceName: "SmartPipette").first
        )
        #expect(pipette.category == .pipette)
        #expect(pipette.unit == "µL")
        #expect(pipette.formattedValue == "250.0 µL")
    }

    @Test("Reassembles fragmented BLE UART packets across 20-byte chunks")
    func reassemblesFragmentedSerialLines() {
        var accumulator = BenchBLELineAccumulator()
        let chunk1 = Data("S S     ".utf8)
        let chunk2 = Data("0.2450 g\r\nS S ".utf8)
        let chunk3 = Data("    0.2500 g\r\n".utf8)

        #expect(accumulator.append(chunk1).isEmpty)
        let firstBatch = accumulator.append(chunk2)
        #expect(firstBatch == ["S S     0.2450 g"])
        let secondBatch = accumulator.append(chunk3)
        #expect(secondBatch == ["S S     0.2500 g"])
    }

    @Test("Formats snapshot notes, continuous stream summaries, and CSV exports")
    func formatsSessionNotesAndCSV() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(2.5)
        let r1 = BenchBLEReading(
            timestamp: t0,
            deviceName: "Hanna HALO2",
            category: .pHMeter,
            label: "pH",
            value: 7.40,
            unit: "pH",
            isStable: true,
            rawPayload: "pH 7.40"
        )
        let r2 = BenchBLEReading(
            timestamp: t1,
            deviceName: "Hanna HALO2",
            category: .pHMeter,
            label: "pH",
            value: 7.44,
            unit: "pH",
            isStable: false,
            rawPayload: "US pH 7.44"
        )

        let snap = BenchBLESessionFormatter.formatSnapshotNote(readings: [r1, r2])
        #expect(snap == "[BLE · Hanna HALO2] pH 7.40, pH 7.44 (unstable)")

        let stream = BenchBLESessionFormatter.formatContinuousLogNote(deviceName: "Hanna HALO2", readings: [r1, r2])
        #expect(stream == "[BLE Stream · Hanna HALO2] pH: pH 7.44 (min 7.40, max 7.44, n=2)")

        let csv = BenchBLESessionFormatter.exportCSV(readings: [r1, r2])
        #expect(csv.hasPrefix("elapsed_s,timestamp_iso,device,label,value,unit,stable,raw\n"))
        #expect(csv.contains("0.00,"))
        #expect(csv.contains("2.50,"))
        #expect(csv.contains(",Hanna HALO2,pH,7.44,pH,false,US pH 7.44"))
    }
}
