import CupcakeTranscription
import Foundation
import Testing

@Suite("Bench OCR Parser, Consensus, WebVTT & Vision Integration", .serialized)
struct BenchOCRTests {
    private func fixtureURL(_ name: String) throws -> URL {
        let base = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let url = base.appendingPathComponent(name)
        #expect(FileManager.default.fileExists(atPath: url.path))
        return url
    }

    @Test("Parses numeric readings with units and repairs numeric-context OCR typos")
    func parsesReadingsAndRepairsTypos() {
        let balance = BenchOCRParser.parse(rawText: "O.2458 g", roiLabel: "Mass")
        #expect(balance.value == 0.2458)
        #expect(balance.formattedValue == "0.2458")
        #expect(balance.unit == "g")
        #expect(balance.displayString == "0.2458 g")

        let ph = BenchOCRParser.parse(rawText: "7,42 pH", roiLabel: "pH")
        #expect(ph.value == 7.42)
        #expect(ph.unit == "pH")
        #expect(ph.displayString == "7.42 pH")

        let temp = BenchOCRParser.parse(rawText: "37.O C", roiLabel: "Temp")
        #expect(temp.value == 37.0)
        #expect(temp.unit == "°C")
        #expect(temp.displayString == "37.0 °C")

        let co2 = BenchOCRParser.parse(rawText: "S.0 % CO2", roiLabel: "CO2")
        #expect(co2.value == 5.0)
        #expect(co2.unit == "% CO2")
        #expect(co2.displayString == "5.0 % CO2")

        let od = BenchOCRParser.parse(rawText: "OD600: 0.642", roiLabel: "OD600")
        #expect(od.value == 0.642)
        #expect(od.unit == "OD600")
        #expect(od.displayString == "OD600 0.642")

        let conc = BenchOCRParser.parse(rawText: "412.5 ng/uL", roiLabel: "Conc")
        #expect(conc.value == 412.5)
        #expect(conc.unit == "ng/µL")
        #expect(conc.displayString == "412.5 ng/µL")
    }

    @Test("Consensus filter rejects transient single-frame flicker")
    func consensusFilterRejectsFlicker() {
        let good1 = [
            BenchOCRParser.parse(rawText: "6.45 pH", roiLabel: "pH", confidence: 0.95),
            BenchOCRParser.parse(rawText: "24.9 °C", roiLabel: "Temp", confidence: 0.94),
        ]
        let flicker = [
            BenchOCRParser.parse(rawText: "8.88 pH", roiLabel: "pH", confidence: 0.99),
            BenchOCRParser.parse(rawText: "99.9 °C", roiLabel: "Temp", confidence: 0.99),
        ]
        let good2 = [
            BenchOCRParser.parse(rawText: "6.45 pH", roiLabel: "pH", confidence: 0.92),
            BenchOCRParser.parse(rawText: "24.9 °C", roiLabel: "Temp", confidence: 0.93),
        ]

        let resolved = BenchOCRConsensusFilter.resolve(burst: [good1, flicker, good2])
        #expect(resolved.count == 2)
        #expect(resolved[0].displayString == "6.45 pH")
        #expect(resolved[1].displayString == "24.9 °C")
    }

    @Test("Stream recorder merges steady readings in On-Change mode and exports CSV")
    func streamRecorderOnChangeAndCSV() {
        let start = Date(timeIntervalSince1970: 1_765_108_800)
        var recorder = BenchOCRStreamRecorder(
            configuration: BenchOCRStreamRecorder.Configuration(
                recordingMode: .standardVideo,
                emitMode: .onChangeOnly,
                intervalSeconds: 2.0,
                startDate: start,
                roiLabels: ["pH", "Temp"]
            )
        )
        let r1 = [
            BenchOCRParser.parse(rawText: "7.42 pH", roiLabel: "pH"),
            BenchOCRParser.parse(rawText: "24.8 °C", roiLabel: "Temp"),
        ]
        let r2 = [
            BenchOCRParser.parse(rawText: "7.10 pH", roiLabel: "pH"),
            BenchOCRParser.parse(rawText: "24.8 °C", roiLabel: "Temp"),
        ]
        recorder.appendSample(timestampSeconds: 0.0, readings: r1)
        recorder.appendSample(timestampSeconds: 2.0, readings: r1)
        recorder.appendSample(timestampSeconds: 4.0, readings: r2)

        #expect(recorder.cues.count == 2)
        #expect(recorder.cues[0].start == 0.0)
        #expect(recorder.cues[0].end == 4.0)
        #expect(recorder.cues[0].text == "pH: 7.42 | Temp: 24.8 °C")
        #expect(recorder.cues[1].start == 4.0)
        #expect(recorder.cues[1].end == 6.0)

        let vtt = recorder.buildWebVTT()
        #expect(BenchOCRStreamRecorder.isOCRVTT(vtt))
        let reparsed = WebVTTFormatter.parse(vtt)
        #expect(reparsed.count == 2)
        #expect(reparsed[0].text == "pH: 7.42 | Temp: 24.8 °C")

        let csv = BenchOCRStreamRecorder.exportCSV(fromVTT: vtt)
        let lines = csv.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[0] == "start_s,end_s,pH,Temp")
        #expect(lines[1] == "0.000,4.000,7.42,24.8 °C")
        #expect(lines[2] == "4.000,6.000,7.10,24.8 °C")
    }

    @Test("Vision OCR reads synthetic balance, pH/Temp, red LED incubator, and NanoDrop PNGs")
    func visionReadsStaticSyntheticFixtures() throws {
        let balanceData = try Data(contentsOf: fixtureURL("balance_static.png"))
        let balanceReadings = try BenchVisionOCREngine.recognize(
            imageData: balanceData,
            rois: BenchOCRInstrumentPreset.balance.defaultROIs
        )
        #expect(balanceReadings.count == 1)
        #expect(balanceReadings[0].value == 0.2458)
        #expect(balanceReadings[0].unit == "g")

        let proofJPEG = BenchVisionOCREngine.cropProofJPEG(
            from: balanceData,
            roi: BenchOCRInstrumentPreset.balance.defaultROIs[0]
        )
        #expect((proofJPEG?.count ?? 0) > 1000)

        let phData = try Data(contentsOf: fixtureURL("ph_temp_static.png"))
        let phReadings = try BenchVisionOCREngine.recognize(
            imageData: phData,
            rois: BenchOCRInstrumentPreset.phMeter.defaultROIs
        )
        #expect(phReadings.count == 2)
        #expect(phReadings[0].value == 7.42)
        #expect(phReadings[0].unit == "pH", "rawText=\(phReadings[0].rawText)")
        #expect(phReadings[1].value == 24.8)
        #expect(phReadings[1].unit == "°C")

        let ledData = try Data(contentsOf: fixtureURL("led_incubator_static.png"))
        let ledReadings = try BenchVisionOCREngine.recognize(
            imageData: ledData,
            rois: BenchOCRInstrumentPreset.incubator.defaultROIs
        )
        #expect(ledReadings.count == 2)
        #expect(ledReadings[0].value == 37.0)
        #expect(ledReadings[0].unit == "°C")
        #expect(ledReadings[1].value == 5.0)
        #expect(ledReadings[1].unit == "% CO2")

        let nanoData = try Data(contentsOf: fixtureURL("nanodrop_static.png"))
        let nanoReadings = try BenchVisionOCREngine.recognize(
            imageData: nanoData,
            rois: BenchOCRInstrumentPreset.spectrophotometer.defaultROIs
        )
        #expect(nanoReadings.count == 2)
        #expect(nanoReadings[0].value == 0.642)
        #expect(nanoReadings[0].unit == "OD600")
        #expect(nanoReadings[1].value == 412.5)
        #expect(nanoReadings[1].unit == "ng/µL")
    }

    @Test("Vision stream OCR tracks pH titration MP4 and filters 100ms flicker frame")
    func visionReadsTitrationStreamAndFiltersFlicker() async throws {
        let videoURL = try fixtureURL("titration_ph_20s.mp4")
        let result = try await BenchVisionOCREngine.recognizeVideo(
            at: videoURL,
            rois: BenchOCRInstrumentPreset.phMeter.defaultROIs,
            intervalSeconds: 2.0,
            emitMode: .onChangeOnly,
            consensusBurstFrames: 3,
            burstStepSeconds: 0.12
        )

        #expect(BenchOCRStreamRecorder.isOCRVTT(result.vtt))
        #expect(!result.vtt.contains("8.88"))
        #expect(!result.vtt.contains("99.9"))
        #expect(result.cues.count == 5)
        #expect(result.cues[0].text == "pH: 7.42 | Temp: 24.8 °C")
        #expect(result.cues[1].text == "pH: 7.10 | Temp: 24.8 °C")
        #expect(result.cues[2].text == "pH: 6.45 | Temp: 24.9 °C")
        #expect(result.cues[3].text == "pH: 5.80 | Temp: 24.9 °C")
        #expect(result.cues[4].text == "pH: 5.50 | Temp: 25.0 °C")
    }

    @Test("Vision stream OCR merges steady hold in balance MP4")
    func visionReadsBalanceStreamAndMergesSteadyHold() async throws {
        let videoURL = try fixtureURL("balance_mass_20s.mp4")
        let result = try await BenchVisionOCREngine.recognizeVideo(
            at: videoURL,
            rois: BenchOCRInstrumentPreset.balance.defaultROIs,
            intervalSeconds: 2.0,
            emitMode: .onChangeOnly
        )

        #expect(result.cues.count == 3)
        #expect(result.cues[0].text == "0.0000 g")
        #expect(result.cues[1].text == "0.6215 g")
        #expect(result.cues[2].text == "1.2540 g")
        #expect(result.cues[2].end >= 18.0)
    }

    @Test("Vision stream OCR reads red LED incubator temperature ramp MP4")
    func visionReadsIncubatorRampStream() async throws {
        let videoURL = try fixtureURL("incubator_ramp_15s.mp4")
        let result = try await BenchVisionOCREngine.recognizeVideo(
            at: videoURL,
            rois: BenchOCRInstrumentPreset.incubator.defaultROIs,
            intervalSeconds: 2.5,
            emitMode: .onChangeOnly
        )

        #expect(result.cues.count == 3)
        #expect(result.cues[0].text == "Temp: 22.0 °C | CO2: 5.0 % CO2")
        #expect(result.cues[1].text == "Temp: 29.5 °C | CO2: 5.0 % CO2")
        #expect(result.cues[2].text == "Temp: 37.0 °C | CO2: 5.0 % CO2")
    }

    @Test("Vision OCR reads 7-segment LCD and red 7-segment LED displays")
    func visionReadsSevenSegmentDisplays() throws {
        let roi = BenchOCRInstrumentPreset.balance.defaultROIs

        let lcdData = try Data(contentsOf: fixtureURL("sevenseg_balance_static.png"))
        let lcdReadings = try BenchVisionOCREngine.recognize(imageData: lcdData, rois: roi)
        #expect(lcdReadings.count == 1)
        #expect(lcdReadings[0].value == 0.2458, "rawText=\(lcdReadings[0].rawText)")
        #expect(lcdReadings[0].unit == "g", "rawText=\(lcdReadings[0].rawText)")

        let ledData = try Data(contentsOf: fixtureURL("sevenseg_waterbath_static.png"))
        let ledReadings = try BenchVisionOCREngine.recognize(imageData: ledData, rois: roi)
        #expect(ledReadings.count == 1)
        #expect(ledReadings[0].value == 37.5, "rawText=\(ledReadings[0].rawText)")
        #expect(ledReadings[0].unit == "°C", "rawText=\(ledReadings[0].rawText)")
    }

    @Test("Vision OCR handles mild, moderate, and heavy blurriness on standard and 7-segment displays")
    func visionHandlesMultipleBlurrinessLevels() throws {
        let roi = BenchOCRInstrumentPreset.balance.defaultROIs

        let crispData = try Data(contentsOf: fixtureURL("balance_static.png"))
        let crisp = try BenchVisionOCREngine.recognize(imageData: crispData, rois: roi)
        #expect(crisp[0].value == 0.2458)
        #expect(!crisp[0].isBlurry)

        let mildData = try Data(contentsOf: fixtureURL("balance_blur_mild.png"))
        let mild = try BenchVisionOCREngine.recognize(imageData: mildData, rois: roi)
        #expect(mild[0].value == 0.2458, "mild rawText=\(mild[0].rawText)")
        #expect(mild[0].unit == "g", "mild rawText=\(mild[0].rawText)")

        let moderateData = try Data(contentsOf: fixtureURL("balance_blur_moderate.png"))
        let moderate = try BenchVisionOCREngine.recognize(imageData: moderateData, rois: roi)
        #expect(moderate[0].value == 0.2458, "moderate rawText=\(moderate[0].rawText)")
        #expect(moderate[0].unit == "g", "moderate rawText=\(moderate[0].rawText)")

        let heavyData = try Data(contentsOf: fixtureURL("balance_blur_heavy.png"))
        let heavy = try BenchVisionOCREngine.recognize(imageData: heavyData, rois: roi)
        #expect(heavy[0].isBlurry, "heavy sharpness=\(heavy[0].sharpnessScore)")
        #expect(crisp[0].sharpnessScore > mild[0].sharpnessScore)
        #expect(mild[0].sharpnessScore > moderate[0].sharpnessScore)
        #expect(moderate[0].sharpnessScore > heavy[0].sharpnessScore)

        let segMildData = try Data(contentsOf: fixtureURL("sevenseg_blur_mild.png"))
        let segMild = try BenchVisionOCREngine.recognize(imageData: segMildData, rois: roi)
        #expect(segMild.count == 1)
        #expect(segMild[0].value == 0.2458, "sevenseg_blur_mild rawText=\(segMild[0].rawText)")

        let segModData = try Data(contentsOf: fixtureURL("sevenseg_blur_moderate.png"))
        let segMod = try BenchVisionOCREngine.recognize(imageData: segModData, rois: roi)
        #expect(segMod.count == 1)
        #expect(segMod[0].value == 37.5, "sevenseg_blur_moderate rawText=\(segMod[0].rawText)")
        #expect(segMod[0].unit == "°C", "sevenseg_blur_moderate rawText=\(segMod[0].rawText)")
    }

    @Test("Vision stream OCR tracks blurred 7-segment water bath MP4 and filters flicker")
    func visionReadsBlurredSevenSegmentStream() async throws {
        let videoURL = try fixtureURL("sevenseg_waterbath_15s.mp4")
        let result = try await BenchVisionOCREngine.recognizeVideo(
            at: videoURL,
            rois: BenchOCRInstrumentPreset.balance.defaultROIs,
            intervalSeconds: 2.5,
            emitMode: .onChangeOnly,
            consensusBurstFrames: 3,
            burstStepSeconds: 0.12
        )

        #expect(!result.vtt.contains("88.8"))
        let values = result.cues.compactMap { BenchOCRParser.parse(rawText: $0.text).value }
        #expect(values.contains(25.0), "cues=\(result.cues)")
        #expect(values.contains(31.5), "cues=\(result.cues)")
        #expect(values.contains(37.5), "cues=\(result.cues)")
    }
}
