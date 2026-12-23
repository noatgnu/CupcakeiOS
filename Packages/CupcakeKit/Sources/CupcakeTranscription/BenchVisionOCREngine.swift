import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct BenchCameraDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let isExternal: Bool

    public init(id: String, name: String, isExternal: Bool) {
        self.id = id
        self.name = name
        self.isExternal = isExternal
    }
}

public struct BenchOCRVideoResult: Equatable, Sendable {
    public let vtt: String
    public let cues: [WebVTTCue]
    public let durationSeconds: Double
    public let samplesProcessed: Int

    public init(vtt: String, cues: [WebVTTCue], durationSeconds: Double, samplesProcessed: Int) {
        self.vtt = vtt
        self.cues = cues
        self.durationSeconds = durationSeconds
        self.samplesProcessed = samplesProcessed
    }
}

public enum BenchVisionOCRError: Error, LocalizedError, Sendable {
    case invalidImageData
    case videoHasNoDuration
    case writerUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Could not decode image data for OCR."
        case .videoHasNoDuration:
            return "The selected video has zero duration."
        case .writerUnavailable(let detail):
            return "Could not initialize time-lapse video writer: \(detail)"
        }
    }
}

public enum BenchVisionOCREngine {
    public static func availableCameras() -> [BenchCameraDevice] {
        var deviceTypes: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        if #available(iOS 17.0, macOS 14.0, *) {
            deviceTypes.append(.continuityCamera)
        }
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .unspecified
        )
        return session.devices.map { device in
            let external = device.deviceType == .external || device.deviceType == .continuityCamera
            return BenchCameraDevice(
                id: device.uniqueID,
                name: device.localizedName,
                isExternal: external
            )
        }
    }

    public static func recognize(
        imageData: Data,
        rois: [BenchOCRROI]
    ) throws -> [BenchOCRReading] {
        guard let cgImage = decodeCGImage(from: imageData) else {
            throw BenchVisionOCRError.invalidImageData
        }
        return try recognize(cgImage: cgImage, rois: rois)
    }

    public static func recognize(
        cgImage: CGImage,
        rois: [BenchOCRROI]
    ) throws -> [BenchOCRReading] {
        let activeROIs = rois.isEmpty
            ? [BenchOCRROI(label: "Display", x: 0, y: 0, width: 1, height: 1)]
            : rois.map { $0.clamped() }

        var results: [BenchOCRReading] = []
        results.reserveCapacity(activeROIs.count)

        for roi in activeROIs {
            let cropped = cropImage(cgImage, roi: roi) ?? cgImage
            let sharpness = estimateSharpness(cropped)
            let isBlurry = sharpness < blurSharpnessThreshold
            let prepared = upscaleIfSmall(cropped)

            let enhanced = enhanceForInstrumentOCR(prepared, bridgeSegments: false)
            let geometry = BenchSevenSegmentGeometry.analyze(enhanced)
            let enhancedRes = try recognizeSingleCrop(enhanced)
            let enhancedReading = BenchOCRParser.parse(
                rawText: enhancedRes.0,
                roiLabel: roi.label,
                confidence: enhancedRes.1,
                sharpnessScore: sharpness,
                isBlurry: isBlurry
            )

            var best = enhancedReading

            if best.value == nil || best.unit == nil || !best.formattedValue.contains(".") || best.confidence < 0.85 {
                let bridged = enhanceForInstrumentOCR(prepared, bridgeSegments: true)
                let bridgedRes = try recognizeSingleCrop(bridged)
                let bridgedReading = BenchOCRParser.parse(
                    rawText: bridgedRes.0,
                    roiLabel: roi.label,
                    confidence: bridgedRes.1,
                    sharpnessScore: sharpness,
                    isBlurry: isBlurry
                )
                best = chooseBetterReading(candidateA: bridgedReading, candidateB: best)
            }

            if best.value == nil || best.unit == nil || !best.formattedValue.contains(".") || best.confidence < 0.70 {
                let rawRes = try recognizeSingleCrop(prepared)
                let rawReading = BenchOCRParser.parse(
                    rawText: rawRes.0,
                    roiLabel: roi.label,
                    confidence: rawRes.1,
                    sharpnessScore: sharpness,
                    isBlurry: isBlurry
                )
                best = chooseBetterReading(candidateA: best, candidateB: rawReading)
            }

            let repairedText = geometry.repair(rawText: best.rawText)
            if repairedText != best.rawText {
                best = BenchOCRParser.parse(
                    rawText: repairedText,
                    roiLabel: roi.label,
                    confidence: best.confidence,
                    sharpnessScore: sharpness,
                    isBlurry: isBlurry
                )
            }

            results.append(best)
        }
        return results
    }

    public static let blurSharpnessThreshold: Float = 80.0

    public static func estimateSharpness(_ cgImage: CGImage) -> Float {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 4, height > 4 else { return 0 }

        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return 0
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let count = width * height
        var signal = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let base = i * 4
            let r = Double(rgba[base])
            let g = Double(rgba[base + 1])
            let b = Double(rgba[base + 2])
            signal[i] = max(r, max(g, b))
        }

        var sum = 0.0
        var sumSq = 0.0
        var n = 0
        let borderX = max(2, width / 16)
        let borderY = max(2, height / 16)
        for y in borderY..<(height - borderY) {
            let row = y * width
            for x in borderX..<(width - borderX) {
                let idx = row + x
                let lap = -4.0 * signal[idx]
                    + signal[idx - 1]
                    + signal[idx + 1]
                    + signal[idx - width]
                    + signal[idx + width]
                sum += lap
                sumSq += lap * lap
                n += 1
            }
        }
        guard n > 0 else { return 0 }
        let mean = sum / Double(n)
        let variance = max(0.0, (sumSq / Double(n)) - (mean * mean))
        return Float(variance)
    }

    private static func chooseBetterReading(candidateA: BenchOCRReading, candidateB: BenchOCRReading) -> BenchOCRReading {
        let scoreA = readingQualityScore(candidateA)
        let scoreB = readingQualityScore(candidateB)
        if scoreA > scoreB { return candidateA }
        if scoreB > scoreA { return candidateB }
        return candidateA.confidence >= candidateB.confidence ? candidateA : candidateB
    }

    private static func readingQualityScore(_ reading: BenchOCRReading) -> Int {
        var score = 0
        if reading.value != nil { score += 4 }
        if reading.unit != nil { score += 3 }
        if reading.formattedValue.contains(".") { score += 3 }
        score += min(3, reading.formattedValue.count / 2)
        return score
    }

    public static func enhanceForInstrumentOCR(_ cgImage: CGImage, bridgeSegments: Bool = false) -> CGImage {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 4, height > 4 else { return cgImage }

        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return cgImage
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let pixelCount = width * height
        var luma = [UInt8](repeating: 0, count: pixelCount)
        var maxChan = [UInt8](repeating: 0, count: pixelCount)
        var lumaMin = 255
        var lumaMax = 0
        var maxMin = 255
        var maxMax = 0

        for i in 0..<pixelCount {
            let base = i * 4
            let r = Int(rgba[base])
            let g = Int(rgba[base + 1])
            let b = Int(rgba[base + 2])
            let y = (r * 77 + g * 150 + b * 29) >> 8
            let m = max(r, max(g, b))
            luma[i] = UInt8(y)
            maxChan[i] = UInt8(m)
            if y < lumaMin { lumaMin = y }
            if y > lumaMax { lumaMax = y }
            if m < maxMin { maxMin = m }
            if m > maxMax { maxMax = m }
        }

        let signal = (maxMax - maxMin) > (lumaMax - lumaMin) + 20 ? maxChan : luma

        var histogram = [Int](repeating: 0, count: 256)
        for v in signal {
            histogram[Int(v)] += 1
        }

        let threshold = otsuThreshold(histogram: histogram, total: pixelCount)
        var darkCount = 0
        for bin in 0..<threshold {
            darkCount += histogram[bin]
        }
        let isDarkBackground = darkCount > pixelCount / 2

        var darkSum = 0.0
        var darkWeight = 0
        var lightSum = 0.0
        var lightWeight = 0
        for bin in 0..<256 {
            let count = histogram[bin]
            if bin < threshold {
                darkSum += Double(bin * count)
                darkWeight += count
            } else {
                lightSum += Double(bin * count)
                lightWeight += count
            }
        }
        let darkMean = darkWeight > 0 ? darkSum / Double(darkWeight) : 0.0
        let lightMean = lightWeight > 0 ? lightSum / Double(lightWeight) : 255.0
        let spread = max(12.0, lightMean - darkMean)
        let center = isDarkBackground ? (darkMean + spread * 0.56) : (darkMean + spread * 0.44)
        let halfBand = max(8.0, spread * 0.15)

        var gray = [UInt8](repeating: 255, count: pixelCount)
        for i in 0..<pixelCount {
            let v = Double(signal[i])
            let normalized = min(1.0, max(0.0, (v - (center - halfBand)) / (2.0 * halfBand)))
            let mapped = isDarkBackground ? (1.0 - normalized) : normalized
            gray[i] = UInt8((mapped * 255.0).rounded())
        }

        if bridgeSegments {
            gray = morphFilter(gray, width: width, height: height, radius: 1, takeMin: true)
        }

        let pad = 20
        let outW = width + pad * 2
        let outH = height + pad * 2
        let outRowBytes = outW * 4
        var outRGBA = [UInt8](repeating: 255, count: outH * outRowBytes)

        let inset = min(6, min(width, height) / 24)
        for y in inset..<(height - inset) {
            let srcRow = y * width
            let dstRow = (y + pad) * outRowBytes
            for x in inset..<(width - inset) {
                let gVal = gray[srcRow + x]
                let base = dstRow + (x + pad) * 4
                outRGBA[base] = gVal
                outRGBA[base + 1] = gVal
                outRGBA[base + 2] = gVal
                outRGBA[base + 3] = 255
            }
        }

        guard let outCtx = CGContext(
            data: &outRGBA,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outRowBytes,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let result = outCtx.makeImage() else {
            return cgImage
        }
        return result
    }

    private static func morphFilter(
        _ input: [UInt8],
        width: Int,
        height: Int,
        radius: Int,
        takeMin: Bool
    ) -> [UInt8] {
        var temp = [UInt8](repeating: 255, count: width * height)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let x0 = max(0, x - radius)
                let x1 = min(width - 1, x + radius)
                var best = input[row + x]
                for nx in x0...x1 {
                    let v = input[row + nx]
                    if takeMin ? (v < best) : (v > best) { best = v }
                }
                temp[row + x] = best
            }
        }
        var output = [UInt8](repeating: 255, count: width * height)
        for y in 0..<height {
            let y0 = max(0, y - radius)
            let y1 = min(height - 1, y + radius)
            let row = y * width
            for x in 0..<width {
                var best = temp[row + x]
                for ny in y0...y1 {
                    let v = temp[ny * width + x]
                    if takeMin ? (v < best) : (v > best) { best = v }
                }
                output[row + x] = best
            }
        }
        return output
    }

    private static func otsuThreshold(histogram: [Int], total: Int) -> Int {
        guard total > 0 else { return 128 }
        var sum = 0.0
        for t in 0..<256 {
            sum += Double(t * histogram[t])
        }
        var sumB = 0.0
        var wB = 0
        var maxVariance = -1.0
        var bestThreshold = 128

        for t in 0..<256 {
            wB += histogram[t]
            if wB == 0 { continue }
            let wF = total - wB
            if wF == 0 { break }
            sumB += Double(t * histogram[t])
            let mB = sumB / Double(wB)
            let mF = (sum - sumB) / Double(wF)
            let diff = mB - mF
            let variance = Double(wB) * Double(wF) * diff * diff
            if variance > maxVariance {
                maxVariance = variance
                bestThreshold = t
            }
        }
        return bestThreshold
    }

    public static func cropProofJPEG(
        from imageData: Data,
        roi: BenchOCRROI,
        quality: CGFloat = 0.85
    ) -> Data? {
        guard let cgImage = decodeCGImage(from: imageData) else { return nil }
        return cropProofJPEG(from: cgImage, roi: roi, quality: quality)
    }

    public static func cropProofJPEG(
        from cgImage: CGImage,
        roi: BenchOCRROI,
        quality: CGFloat = 0.85
    ) -> Data? {
        let cropped = cropImage(cgImage, roi: roi.clamped()) ?? cgImage
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
        ]
        CGImageDestinationAddImage(destination, cropped, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    public static func recognizeVideo(
        at url: URL,
        rois: [BenchOCRROI],
        intervalSeconds: Double,
        emitMode: BenchOCREmitMode = .everyInterval,
        recordingMode: BenchOCRRecordingMode = .standardVideo,
        consensusBurstFrames: Int = 3,
        burstStepSeconds: Double = 0.12,
        startDate: Date = Date(),
        onProgress: (@Sendable (Double, [BenchOCRReading]) -> Void)? = nil
    ) async throws -> BenchOCRVideoResult {
        let asset = AVURLAsset(url: url)
        let durationCM = try await asset.load(.duration)
        let duration = CMTimeGetSeconds(durationCM)
        guard duration.isFinite, duration > 0 else {
            throw BenchVisionOCRError.videoHasNoDuration
        }

        let step = max(0.5, intervalSeconds)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: 0.03, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        var recorder = BenchOCRStreamRecorder(
            configuration: BenchOCRStreamRecorder.Configuration(
                recordingMode: recordingMode,
                emitMode: emitMode,
                intervalSeconds: step,
                startDate: startDate,
                roiLabels: rois.map(\.label)
            )
        )

        var t = 0.0
        var samplesProcessed = 0
        let burstCount = max(1, min(3, consensusBurstFrames))

        while t < duration - 0.05 {
            let burstTimes: [Double]
            if burstCount == 1 {
                burstTimes = [t]
            } else if burstCount == 2 {
                burstTimes = [t, min(duration - 0.02, t + burstStepSeconds)]
            } else {
                burstTimes = [
                    t,
                    min(duration - 0.02, t + burstStepSeconds),
                    min(duration - 0.02, t + burstStepSeconds * 2.0),
                ]
            }

            var burstReadings: [[BenchOCRReading]] = []
            for sampleTime in burstTimes {
                let cmTime = CMTime(seconds: sampleTime, preferredTimescale: 600)
                if let image = try? await generator.image(at: cmTime).image {
                    let readings = try recognize(cgImage: image, rois: rois)
                    burstReadings.append(readings)
                }
            }

            let resolved = BenchOCRConsensusFilter.resolve(burst: burstReadings)
            if !resolved.isEmpty {
                recorder.appendSample(timestampSeconds: t, readings: resolved)
                samplesProcessed += 1
                onProgress?(min(1.0, t / duration), resolved)
            }
            t += step
        }

        onProgress?(1.0, [])
        return BenchOCRVideoResult(
            vtt: recorder.buildWebVTT(),
            cues: recorder.cues,
            durationSeconds: duration,
            samplesProcessed: samplesProcessed
        )
    }

    private static func recognizeSingleCrop(_ cgImage: CGImage) throws -> (String, Float) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        request.customWords = [
            "pH", "CO2", "O2", "OD600", "OD", "mbar", "bar", "rpm",
            "ng/uL", "ng/µL", "ug/mL", "µg/mL", "mg/mL", "mL", "µL", "uL", "mg", "µg", "°C", "°F",
        ]
        request.minimumTextHeight = 0.04

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        guard !observations.isEmpty else { return ("", 0) }

        let sorted = observations.sorted { lhs, rhs in
            if abs(lhs.boundingBox.midY - rhs.boundingBox.midY) > 0.08 {
                return lhs.boundingBox.midY > rhs.boundingBox.midY
            }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }

        var chunks: [String] = []
        var confidenceSum: Float = 0
        var count: Float = 0
        for observation in sorted {
            if let top = observation.topCandidates(1).first {
                let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    chunks.append(text)
                    confidenceSum += top.confidence
                    count += 1
                }
            }
        }
        let averageConfidence = count > 0 ? confidenceSum / count : 0
        return (chunks.joined(separator: " "), averageConfidence)
    }

    public static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func cropImage(_ cgImage: CGImage, roi: BenchOCRROI) -> CGImage? {
        let clamped = roi.clamped()
        let pixelRect = CGRect(
            x: (clamped.x * Double(cgImage.width)).rounded(.down),
            y: (clamped.y * Double(cgImage.height)).rounded(.down),
            width: max(8, (clamped.width * Double(cgImage.width)).rounded(.up)),
            height: max(8, (clamped.height * Double(cgImage.height)).rounded(.up))
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))

        guard !pixelRect.isEmpty else { return nil }
        return cgImage.cropping(to: pixelRect)
    }

    private static func upscaleIfSmall(_ cgImage: CGImage) -> CGImage {
        let minEdge = min(cgImage.width, cgImage.height)
        guard minEdge < 160, minEdge > 0 else { return cgImage }
        let scale = 2
        let targetWidth = cgImage.width * scale
        let targetHeight = cgImage.height * scale
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: targetWidth * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return cgImage
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        return ctx.makeImage() ?? cgImage
    }
}

public final class BenchTimeLapseVideoWriter: @unchecked Sendable {
    private let outputURL: URL
    private let width: Int
    private let height: Int
    private let playbackFPS: Int32
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var frameCount: Int64 = 0
    private let queue = DispatchQueue(label: "info.proteo.cupcake.timelapse-writer")

    public init(outputURL: URL, width: Int = 1280, height: Int = 720, playbackFPS: Int32 = 2) {
        self.outputURL = outputURL
        self.width = max(16, width - (width % 2))
        self.height = max(16, height - (height % 2))
        self.playbackFPS = max(1, playbackFPS)
    }

    public func start() throws {
        try queue.sync {
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }
            let assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 800_000,
                ],
            ]
            let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            writerInput.expectsMediaDataInRealTime = true
            let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: writerInput,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height,
                ]
            )
            guard assetWriter.canAdd(writerInput) else {
                throw BenchVisionOCRError.writerUnavailable("Cannot add video input")
            }
            assetWriter.add(writerInput)
            guard assetWriter.startWriting() else {
                throw BenchVisionOCRError.writerUnavailable(assetWriter.error?.localizedDescription ?? "Unknown error")
            }
            assetWriter.startSession(atSourceTime: .zero)
            self.writer = assetWriter
            self.input = writerInput
            self.adaptor = pixelAdaptor
            self.frameCount = 0
        }
    }

    public func append(cgImage: CGImage) -> Double {
        queue.sync {
            guard let input, let adaptor, input.isReadyForMoreMediaData else {
                return Double(frameCount) / Double(playbackFPS)
            }
            var buffer: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool {
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            }
            if buffer == nil {
                let attrs: [CFString: Any] = [
                    kCVPixelBufferCGImageCompatibilityKey: true,
                    kCVPixelBufferCGBitmapContextCompatibilityKey: true,
                ]
                CVPixelBufferCreate(
                    nil,
                    width,
                    height,
                    kCVPixelFormatType_32BGRA,
                    attrs as CFDictionary,
                    &buffer
                )
            }
            guard let pixelBuffer = buffer else {
                return Double(frameCount) / Double(playbackFPS)
            }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let ctx = CGContext(
                data: CVPixelBufferGetBaseAddress(pixelBuffer),
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) {
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            let pts = CMTime(value: frameCount, timescale: playbackFPS)
            if adaptor.append(pixelBuffer, withPresentationTime: pts) {
                let timestamp = Double(frameCount) / Double(playbackFPS)
                frameCount += 1
                return timestamp
            }
            return Double(frameCount) / Double(playbackFPS)
        }
    }

    public func finish() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard let writer = self.writer, let input = self.input else {
                    continuation.resume(throwing: BenchVisionOCRError.writerUnavailable("Writer not started"))
                    return
                }
                input.markAsFinished()
                writer.finishWriting {
                    if let error = self.writer?.error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: self.outputURL)
                    }
                }
            }
        }
    }
}
