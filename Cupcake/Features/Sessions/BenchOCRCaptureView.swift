import AVFoundation
import Combine
import CoreGraphics
import CoreImage
import CupcakeTranscription
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum BenchOCRCaptureMode: String, CaseIterable, Identifiable {
    case staticDisplay
    case continuousStream

    var id: String { rawValue }

    var title: String {
        switch self {
        case .staticDisplay: return "Static Display"
        case .continuousStream: return "Stream -> WebVTT"
        }
    }
}

enum BenchOCRInputSource: String, CaseIterable, Identifiable {
    case liveCamera
    case importedFile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liveCamera: return "Camera"
        case .importedFile: return "Photo / Video"
        }
    }
}

final class BenchOCRLiveCameraController: NSObject, ObservableObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "info.proteo.cupcake.ocr-camera-session")
    private let videoOutputQueue = DispatchQueue(label: "info.proteo.cupcake.ocr-video-frames")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let ciContext = CIContext(options: nil)
    private let frameLock = NSLock()
    private var latestCGImage: CGImage?
    private var isConfigured = false
    private var movieFinishContinuation: CheckedContinuation<URL, Error>?

    @MainActor @Published var availableCameras: [BenchCameraDevice] = []
    @MainActor @Published var selectedCameraID: String = ""
    @MainActor @Published var isRunning = false
    @MainActor @Published var cameraError: String?
    @MainActor @Published var qualityTier: BenchOCRCaptureQuality = .maximum

    @MainActor
    func refreshAndStart(preferredCameraID: String? = nil) {
        let devices = BenchVisionOCREngine.availableCameras()
        availableCameras = devices
        guard !devices.isEmpty else {
            cameraError = "No camera detected. Use Photo / Video import or connect a USB camera."
            return
        }
        let targetID: String
        if let preferredCameraID, devices.contains(where: { $0.id == preferredCameraID }) {
            targetID = preferredCameraID
        } else if !selectedCameraID.isEmpty, devices.contains(where: { $0.id == selectedCameraID }) {
            targetID = selectedCameraID
        } else {
            targetID = devices[0].id
        }
        selectedCameraID = targetID
        cameraError = nil
        configureAndStart(cameraID: targetID, tier: qualityTier)
    }

    func switchCamera(to cameraID: String) {
        Task { @MainActor in
            selectedCameraID = cameraID
            cameraError = nil
            configureAndStart(cameraID: cameraID, tier: qualityTier)
        }
    }

    @MainActor
    func updateQuality(_ tier: BenchOCRCaptureQuality) {
        qualityTier = tier
        guard !selectedCameraID.isEmpty else { return }
        configureAndStart(cameraID: selectedCameraID, tier: tier)
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
            Task { @MainActor in
                self.isRunning = false
            }
        }
    }

    func snapshotFrame() -> CGImage? {
        frameLock.lock()
        defer { frameLock.unlock() }
        return latestCGImage
    }

    func startMovieRecording(to url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        sessionQueue.async {
            guard !self.movieOutput.isRecording else { return }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopMovieRecording() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                if !self.movieOutput.isRecording {
                    continuation.resume(throwing: BenchVisionOCRError.writerUnavailable("Camera recorder was not active"))
                    return
                }
                self.movieFinishContinuation = continuation
                self.movieOutput.stopRecording()
            }
        }
    }

    private static func candidatePresets(for tier: BenchOCRCaptureQuality) -> [AVCaptureSession.Preset] {
        switch tier {
        case .standard: return [.hd1280x720, .vga640x480]
        case .high: return [.hd1920x1080, .hd1280x720, .vga640x480]
        case .maximum: return [.hd4K3840x2160, .hd1920x1080, .hd1280x720, .vga640x480]
        }
    }

    private static func bestAvailablePreset(for session: AVCaptureSession, tier: BenchOCRCaptureQuality) -> AVCaptureSession.Preset {
        for preset in candidatePresets(for: tier) where session.canSetSessionPreset(preset) {
            return preset
        }
        return .high
    }

    private func configureAndStart(cameraID: String, tier: BenchOCRCaptureQuality) {
        sessionQueue.async {
            guard let device = AVCaptureDevice(uniqueID: cameraID) else {
                Task { @MainActor in
                    self.cameraError = "Selected camera is no longer available."
                }
                return
            }
            self.session.beginConfiguration()

            for existing in self.session.inputs {
                self.session.removeInput(existing)
            }
            do {
                let input = try AVCaptureDeviceInput(device: device)
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
            } catch {
                self.session.commitConfiguration()
                Task { @MainActor in
                    self.cameraError = error.localizedDescription
                }
                return
            }
            self.session.sessionPreset = Self.bestAvailablePreset(for: self.session, tier: tier)

            if !self.isConfigured {
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                ]
                self.videoOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                }
                if self.session.canAddOutput(self.movieOutput) {
                    self.session.addOutput(self.movieOutput)
                }
                self.isConfigured = true
            }
            self.session.commitConfiguration()

            if !self.session.isRunning {
                self.session.startRunning()
            }
            Task { @MainActor in
                self.isRunning = self.session.isRunning
            }
        }
    }
}

extension BenchOCRLiveCameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        frameLock.lock()
        latestCGImage = cgImage
        frameLock.unlock()
    }
}

extension BenchOCRLiveCameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let continuation = movieFinishContinuation
        movieFinishContinuation = nil
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume(returning: outputFileURL)
        }
    }
}

#if os(iOS)
private struct BenchCameraPreviewSurface: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.previewLayer.session = session
    }

    final class PreviewContainerView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
#elseif os(macOS)
private struct BenchCameraPreviewSurface: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: PreviewContainerView, context: Context) {
        nsView.previewLayer.session = session
    }

    final class PreviewContainerView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.addSublayer(previewLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            previewLayer.frame = bounds
        }
    }
}
#endif

private struct BenchOCRROIOverlay: View {
    @Binding var rois: [BenchOCRROI]
    @Binding var selectedROIID: UUID?

    private static let palette: [Color] = [.green, .cyan, .orange]

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(Array(rois.enumerated()), id: \.element.id) { index, roi in
                    let color = Self.palette[index % Self.palette.count]
                    let isSelected = selectedROIID == roi.id
                    let boxRect = CGRect(
                        x: roi.x * geo.size.width,
                        y: roi.y * geo.size.height,
                        width: roi.width * geo.size.width,
                        height: roi.height * geo.size.height
                    )

                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(color, lineWidth: isSelected ? 3 : 2)
                            .background(color.opacity(isSelected ? 0.14 : 0.07))

                        Text(roi.label.isEmpty ? "ROI \(index + 1)" : roi.label)
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(color)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .offset(x: 4, y: 4)
                    }
                    .frame(width: max(44, boxRect.width), height: max(44, boxRect.height))
                    .overlay(alignment: .bottomTrailing) {
                        ZStack {
                            Circle()
                                .fill(color)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.black)
                                )
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Resize \(roi.label.isEmpty ? "ROI \(index + 1)" : roi.label)")
                        .accessibilityAdjustableAction { direction in
                            var updated = rois[index]
                            switch direction {
                            case .increment:
                                updated.width += 0.05
                                updated.height += 0.05
                            case .decrement:
                                updated.width -= 0.05
                                updated.height -= 0.05
                            @unknown default:
                                break
                            }
                            rois[index] = updated.clamped()
                            selectedROIID = roi.id
                        }
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    guard geo.size.width > 0, geo.size.height > 0 else { return }
                                    var updated = rois[index]
                                    updated.width = (boxRect.width + value.translation.width) / geo.size.width
                                    updated.height = (boxRect.height + value.translation.height) / geo.size.height
                                    rois[index] = updated.clamped()
                                    selectedROIID = roi.id
                                }
                        )
                        .offset(x: 10, y: 10)
                    }
                    .position(x: boxRect.midX, y: boxRect.midY)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                guard geo.size.width > 0, geo.size.height > 0 else { return }
                                var updated = rois[index]
                                updated.x = (boxRect.minX + value.translation.width) / geo.size.width
                                updated.y = (boxRect.minY + value.translation.height) / geo.size.height
                                rois[index] = updated.clamped()
                                selectedROIID = roi.id
                            }
                    )
                    .onTapGesture {
                        selectedROIID = roi.id
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(roi.label.isEmpty ? "ROI \(index + 1)" : roi.label) region")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: "Move up") {
                        var updated = rois[index]
                        updated.y -= 0.05
                        rois[index] = updated.clamped()
                        selectedROIID = roi.id
                    }
                    .accessibilityAction(named: "Move down") {
                        var updated = rois[index]
                        updated.y += 0.05
                        rois[index] = updated.clamped()
                        selectedROIID = roi.id
                    }
                    .accessibilityAction(named: "Move left") {
                        var updated = rois[index]
                        updated.x -= 0.05
                        rois[index] = updated.clamped()
                        selectedROIID = roi.id
                    }
                    .accessibilityAction(named: "Move right") {
                        var updated = rois[index]
                        updated.x += 0.05
                        rois[index] = updated.clamped()
                        selectedROIID = roi.id
                    }
                    .accessibilityAction(named: "Increase size") {
                        var updated = rois[index]
                        updated.width += 0.05
                        updated.height += 0.05
                        rois[index] = updated.clamped()
                        selectedROIID = roi.id
                    }
                    .accessibilityAction(named: "Decrease size") {
                        var updated = rois[index]
                        updated.width -= 0.05
                        updated.height -= 0.05
                        rois[index] = updated.clamped()
                        selectedROIID = roi.id
                    }
                }
            }
        }
    }
}

struct BenchOCRCaptureView: View {
    let initialMode: BenchOCRCaptureMode
    let initialPreset: BenchOCRInstrumentPreset
    let onSpeak: ((String) -> Void)?
    let onSaveStatic: (String, Data?, [BenchOCRReading]) async -> Void
    let onSaveStream: (URL, String) async -> Void

    @Environment(\.dismiss) private var dismiss

    @AppStorage("benchOCRCaptureQuality") private var captureQualityRawValue = BenchOCRCaptureQuality.maximum.rawValue
    private var captureQuality: BenchOCRCaptureQuality {
        BenchOCRCaptureQuality(rawValue: captureQualityRawValue) ?? .maximum
    }

    @StateObject private var cameraController = BenchOCRLiveCameraController()
    @State private var captureMode: BenchOCRCaptureMode
    @State private var inputSource: BenchOCRInputSource = .liveCamera
    @State private var preset: BenchOCRInstrumentPreset
    @State private var rois: [BenchOCRROI]
    @State private var selectedROIID: UUID?

    @State private var importedImage: CGImage?
    @State private var importedImageData: Data?
    @State private var importedVideoURL: URL?
    @State private var isShowingFileImporter = false

    @State private var latestReadings: [BenchOCRReading] = []
    @State private var editableNoteText = ""
    @State private var proofJPEGData: Data?

    @State private var recordingMode: BenchOCRRecordingMode = .standardVideo
    @State private var emitMode: BenchOCREmitMode = .onChangeOnly
    @State private var intervalSeconds: Double = 2.0
    @State private var isStreaming = false
    @State private var isAnalyzingVideo = false
    @State private var analysisProgress: Double = 0
    @State private var streamRecorder: BenchOCRStreamRecorder?
    @State private var streamTask: Task<Void, Never>?
    @State private var timeLapseWriter: BenchTimeLapseVideoWriter?
    @State private var pendingVideoURL: URL?
    @State private var generatedVTT: String = ""
    @State private var liveCues: [WebVTTCue] = []
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(
        initialMode: BenchOCRCaptureMode = .staticDisplay,
        initialPreset: BenchOCRInstrumentPreset = .general,
        onSpeak: ((String) -> Void)? = nil,
        onSaveStatic: @escaping (String, Data?, [BenchOCRReading]) async -> Void,
        onSaveStream: @escaping (URL, String) async -> Void
    ) {
        self.initialMode = initialMode
        self.initialPreset = initialPreset
        self.onSpeak = onSpeak
        self.onSaveStatic = onSaveStatic
        self.onSaveStream = onSaveStream
        _captureMode = State(initialValue: initialMode)
        _preset = State(initialValue: initialPreset)
        let defaultROIs = initialPreset.defaultROIs
        _rois = State(initialValue: defaultROIs)
        _selectedROIID = State(initialValue: defaultROIs.first?.id)
    }

    var body: some View {
        NavigationStack {
            Group {
                #if os(macOS)
                HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            headerPickers
                            previewCanvas
                            roiControls
                        }
                        .padding()
                    }
                    .frame(minWidth: 500)

                    Divider()

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if captureMode == .staticDisplay {
                                staticCaptureControls
                            } else {
                                streamCaptureControls
                            }
                            if let statusMessage {
                                Text(statusMessage)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.callout)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding()
                    }
                    .frame(minWidth: 320, maxWidth: 380)
                }
                #else
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerPickers
                        previewCanvas
                        roiControls
                        if captureMode == .staticDisplay {
                            staticCaptureControls
                        } else {
                            streamCaptureControls
                        }
                        if let statusMessage {
                            Text(statusMessage)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.callout)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding()
                }
                #endif
            }
            .navigationTitle("Instrument Display OCR")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        cleanupAndDismiss()
                    }
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: captureMode == .staticDisplay ? [.image] : [.movie, .mpeg4Movie, .quickTimeMovie, .image],
                allowsMultipleSelection: false
            ) { result in
                handleImportedFile(result)
            }
            .onAppear {
                cameraController.qualityTier = captureQuality
                if !loadUITestFixtureIfPresent(for: captureMode) && inputSource == .liveCamera {
                    cameraController.refreshAndStart()
                }
            }
            .onChange(of: captureMode) { _, newMode in
                _ = loadUITestFixtureIfPresent(for: newMode)
            }
            .onDisappear {
                streamTask?.cancel()
                cameraController.stop()
            }
            .onChange(of: captureQualityRawValue) { _, _ in
                cameraController.updateQuality(captureQuality)
            }
            .onChange(of: inputSource) { _, newValue in
                if newValue == .liveCamera {
                    cameraController.refreshAndStart()
                } else {
                    cameraController.stop()
                }
            }
            .onChange(of: recordingMode) { _, newValue in
                let suggested = newValue.suggestedIntervals
                if !suggested.contains(intervalSeconds), let first = suggested.first {
                    intervalSeconds = first
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 880, minHeight: 560)
        #endif
    }

    private var headerPickers: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Mode", selection: $captureMode) {
                ForEach(BenchOCRCaptureMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("benchOCRModePicker")

            HStack(spacing: 10) {
                Picker("Source", selection: $inputSource) {
                    ForEach(BenchOCRInputSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if inputSource == .liveCamera && !cameraController.availableCameras.isEmpty {
                    Menu {
                        ForEach(cameraController.availableCameras) { cam in
                            Button {
                                cameraController.switchCamera(to: cam.id)
                            } label: {
                                Label(
                                    cam.isExternal ? "\(cam.name) (External)" : cam.name,
                                    systemImage: cam.id == cameraController.selectedCameraID ? "checkmark" : (cam.isExternal ? "cable.connector" : "camera")
                                )
                            }
                        }
                    } label: {
                        Label("Camera", systemImage: "camera.rotate")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isStreaming)

                    Menu {
                        ForEach(BenchOCRCaptureQuality.allCases) { option in
                            Button {
                                captureQualityRawValue = option.rawValue
                            } label: {
                                Label(option.label, systemImage: option == captureQuality ? "checkmark" : "camera.aperture")
                            }
                        }
                    } label: {
                        Label(captureQuality.label, systemImage: "camera.aperture")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isStreaming)
                } else if inputSource == .importedFile {
                    Button {
                        isShowingFileImporter = true
                    } label: {
                        Label(
                            captureMode == .staticDisplay ? "Import Photo" : "Import Video",
                            systemImage: "folder"
                        )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("benchOCRImportButton")
                }
            }
        }
    }

    private var previewCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.black)

            if inputSource == .liveCamera {
                if let cameraError = cameraController.cameraError {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.metering.unknown")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(cameraError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button("Import Photo / Video Instead") {
                            inputSource = .importedFile
                            isShowingFileImporter = true
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    BenchCameraPreviewSurface(session: cameraController.session)
                }
            } else if let importedImage {
                Image(decorative: importedImage, scale: 1.0)
                    .resizable()
                    .scaledToFit()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: captureMode == .staticDisplay ? "photo.on.rectangle" : "film")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(captureMode == .staticDisplay ? "Choose a photo of an instrument display" : "Choose a recorded video of an instrument display")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Choose File") {
                        isShowingFileImporter = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            BenchOCRROIOverlay(rois: $rois, selectedROIID: $selectedROIID)
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        #if os(macOS)
        .frame(maxHeight: 270)
        #endif
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var roiControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Display Regions (ROI)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Menu {
                    ForEach(BenchOCRInstrumentPreset.allCases) { item in
                        Button(item.title) {
                            preset = item
                            rois = item.defaultROIs
                            selectedROIID = rois.first?.id
                        }
                    }
                } label: {
                    Label(preset.title, systemImage: "slider.horizontal.3")
                        .font(.caption)
                }
                .buttonStyle(.bordered)

                if rois.count < 3 {
                    Button {
                        let next = BenchOCRROI(
                            label: "ROI \(rois.count + 1)",
                            x: 0.15,
                            y: min(0.65, 0.20 + Double(rois.count) * 0.22),
                            width: 0.70,
                            height: 0.24
                        )
                        rois.append(next)
                        selectedROIID = next.id
                    } label: {
                        Label("Add ROI", systemImage: "plus")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }
            }

            ForEach($rois) { $roi in
                HStack(spacing: 8) {
                    TextField("Label", text: $roi.label)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 150)
                    Text(String(format: "%.0f%% x %.0f%%", roi.width * 100, roi.height * 100))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        var updated = roi
                        updated.width -= 0.05
                        updated.height -= 0.05
                        roi = updated.clamped()
                        selectedROIID = roi.id
                    } label: {
                        Image(systemName: "minus")
                            .accessibleTapTarget()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Shrink \(roi.label.isEmpty ? "region" : roi.label)")
                    .accessibilityIdentifier("benchOCRShrinkROIButton_\(roi.id.uuidString)")

                    Button {
                        var updated = roi
                        updated.width += 0.05
                        updated.height += 0.05
                        roi = updated.clamped()
                        selectedROIID = roi.id
                    } label: {
                        Image(systemName: "plus")
                            .accessibleTapTarget()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Expand \(roi.label.isEmpty ? "region" : roi.label)")
                    .accessibilityIdentifier("benchOCRExpandROIButton_\(roi.id.uuidString)")

                    if rois.count > 1 {
                        Button(role: .destructive) {
                            rois.removeAll { $0.id == roi.id }
                        } label: {
                            Image(systemName: "trash")
                                .accessibleTapTarget()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete \(roi.label.isEmpty ? "region" : roi.label)")
                    }
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var staticCaptureControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    runStaticOCR()
                } label: {
                    Label("Read Display", systemImage: "text.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("benchOCRReadDisplayButton")
            }

            if !latestReadings.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if latestReadings.contains(where: \.isBlurry) {
                        Label("Display appears blurry. Move closer or refocus for best accuracy.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Text("Detected Reading")
                        .font(.subheadline.weight(.semibold))
                    TextField("Reading note", text: $editableNoteText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("benchOCRReadingField")

                    ForEach(Array(latestReadings.enumerated()), id: \.offset) { _, reading in
                        HStack {
                            Text(reading.roiLabel.isEmpty ? "Value" : reading.roiLabel)
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(reading.displayString.isEmpty ? reading.rawText : reading.displayString)
                                .font(.body.monospaced())
                            Text(String(format: "%.0f%%", reading.confidence * 100))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        Task {
                            isSaving = true
                            await onSaveStatic(editableNoteText, proofJPEGData, latestReadings)
                            isSaving = false
                            cleanupAndDismiss()
                        }
                    } label: {
                        Label(
                            proofJPEGData != nil ? "Save Note + Proof Image" : "Save Reading Note",
                            systemImage: "checkmark.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(isSaving || editableNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("benchOCRSaveStaticButton")
                }
                .padding(12)
                .background(Color.green.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var streamCaptureControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("Recording", selection: $recordingMode) {
                    ForEach(BenchOCRRecordingMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(isStreaming || isAnalyzingVideo)
            }

            HStack(spacing: 12) {
                Picker("Interval", selection: $intervalSeconds) {
                    ForEach(recordingMode.suggestedIntervals, id: \.self) { sec in
                        Text("\(Int(sec))s").tag(sec)
                    }
                }
                .pickerStyle(.menu)
                .disabled(isStreaming || isAnalyzingVideo)

                Picker("Emit", selection: $emitMode) {
                    ForEach(BenchOCREmitMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .disabled(isStreaming || isAnalyzingVideo)

                Spacer()
            }

            if inputSource == .liveCamera {
                Button {
                    if isStreaming {
                        Task { await stopLiveStream() }
                    } else {
                        startLiveStream()
                    }
                } label: {
                    Label(
                        isStreaming ? "Stop OCR Stream" : "Start OCR Stream",
                        systemImage: isStreaming ? "stop.circle.fill" : "record.circle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isStreaming ? .red : .accentColor)
                .disabled(cameraController.cameraError != nil)
                .accessibilityIdentifier("benchOCRStreamToggleButton")
            } else {
                Button {
                    Task { await analyzeImportedVideo() }
                } label: {
                    Label(
                        isAnalyzingVideo ? "Analyzing Video..." : "Analyze Video -> WebVTT",
                        systemImage: "waveform.and.magnifyingglass"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(importedVideoURL == nil || isAnalyzingVideo)
                .accessibilityIdentifier("benchOCRAnalyzeVideoButton")
            }

            if isAnalyzingVideo {
                ProgressView(value: analysisProgress)
            }

            if !liveCues.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("OCR Timeline (\(liveCues.count) cues)")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if !generatedVTT.isEmpty {
                            Text("WebVTT Ready")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.2))
                                .clipShape(Capsule())
                        }
                    }

                    ForEach(Array(liveCues.suffix(6).enumerated()), id: \.offset) { _, cue in
                        HStack {
                            Text(String(format: "%.1fs - %.1fs", cue.start, cue.end))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(cue.text)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                        }
                    }

                    if let pendingVideoURL, !generatedVTT.isEmpty, !isStreaming, !isAnalyzingVideo {
                        Button {
                            Task {
                                isSaving = true
                                await onSaveStream(pendingVideoURL, generatedVTT)
                                isSaving = false
                                cleanupAndDismiss()
                            }
                        } label: {
                            Label("Save Video Annotation + OCR WebVTT", systemImage: "checkmark.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .disabled(isSaving)
                        .accessibilityIdentifier("benchOCRSaveStreamButton")
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func runStaticOCR() {
        errorMessage = nil
        let frame: CGImage?
        if inputSource == .liveCamera {
            frame = cameraController.snapshotFrame()
        } else {
            frame = importedImage
        }
        guard let frame else {
            errorMessage = "No frame available yet. Point camera at display or import a photo."
            return
        }
        do {
            let readings = try BenchVisionOCREngine.recognize(cgImage: frame, rois: rois)
            latestReadings = readings
            let formatted = BenchOCRParser.formatCueText(readings: readings)
            editableNoteText = formatted
            if let firstROI = rois.first {
                proofJPEGData = BenchVisionOCREngine.cropProofJPEG(from: frame, roi: firstROI)
            }
            let spoken = BenchOCRParser.spokenSummary(readings: readings)
            statusMessage = spoken
            onSpeak?(spoken)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startLiveStream() {
        errorMessage = nil
        generatedVTT = ""
        liveCues = []
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake-ocr-\(UUID().uuidString).mp4")
        pendingVideoURL = tempURL

        let config = BenchOCRStreamRecorder.Configuration(
            recordingMode: recordingMode,
            emitMode: emitMode,
            intervalSeconds: recordingMode == .timeLapse ? 0.5 : intervalSeconds,
            startDate: Date(),
            roiLabels: rois.map(\.label)
        )
        streamRecorder = BenchOCRStreamRecorder(configuration: config)

        do {
            if recordingMode == .standardVideo {
                try cameraController.startMovieRecording(to: tempURL)
            } else {
                let writer = BenchTimeLapseVideoWriter(outputURL: tempURL, width: 1280, height: 720, playbackFPS: 2)
                try writer.start()
                timeLapseWriter = writer
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isStreaming = true
        statusMessage = "Recording \(recordingMode.title) with \(Int(intervalSeconds))s OCR sampling..."
        let startTime = Date()
        let activeROIs = rois
        let sampleInterval = intervalSeconds
        let mode = recordingMode

        streamTask = Task {
            while !Task.isCancelled {
                var burst: [[BenchOCRReading]] = []
                var lastFrame: CGImage?
                for burstIdx in 0..<3 {
                    if let frame = cameraController.snapshotFrame() {
                        lastFrame = frame
                        if let readings = try? BenchVisionOCREngine.recognize(cgImage: frame, rois: activeROIs) {
                            burst.append(readings)
                        }
                    }
                    if burstIdx < 2 {
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                }
                let resolved = BenchOCRConsensusFilter.resolve(burst: burst)
                let timestamp: Double
                if mode == .timeLapse, let writer = timeLapseWriter, let frame = lastFrame {
                    timestamp = writer.append(cgImage: frame)
                } else {
                    timestamp = Date().timeIntervalSince(startTime)
                }
                await MainActor.run {
                    if !resolved.isEmpty {
                        streamRecorder?.appendSample(timestampSeconds: timestamp, readings: resolved)
                        liveCues = streamRecorder?.cues ?? []
                        latestReadings = resolved
                    }
                }
                let sleepDuration = max(0.3, sampleInterval - 0.24)
                try? await Task.sleep(for: .seconds(sleepDuration))
            }
        }
    }

    private func stopLiveStream() async {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false

        do {
            if recordingMode == .standardVideo {
                pendingVideoURL = try await cameraController.stopMovieRecording()
            } else if let writer = timeLapseWriter {
                pendingVideoURL = try await writer.finish()
                timeLapseWriter = nil
            }
            if let recorder = streamRecorder {
                generatedVTT = recorder.buildWebVTT()
                liveCues = recorder.cues
                statusMessage = "Recorded \(liveCues.count) OCR cues into WebVTT."
                onSpeak?("OCR stream stopped. \(liveCues.count) readings captured.")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func analyzeImportedVideo() async {
        guard let url = importedVideoURL else { return }
        errorMessage = nil
        isAnalyzingVideo = true
        analysisProgress = 0
        generatedVTT = ""
        liveCues = []

        do {
            let result = try await BenchVisionOCREngine.recognizeVideo(
                at: url,
                rois: rois,
                intervalSeconds: intervalSeconds,
                emitMode: emitMode,
                recordingMode: recordingMode,
                onProgress: { progress, _ in
                    Task { @MainActor in
                        analysisProgress = progress
                    }
                }
            )
            generatedVTT = result.vtt
            liveCues = result.cues
            pendingVideoURL = url
            statusMessage = "Extracted \(result.cues.count) OCR cues from video."
            onSpeak?("Video analysis complete. \(result.cues.count) readings captured.")
        } catch {
            errorMessage = error.localizedDescription
        }
        isAnalyzingVideo = false
    }

    private func loadUITestFixtureIfPresent(for mode: BenchOCRCaptureMode) -> Bool {
        let env = ProcessInfo.processInfo.environment
        let b64Key = mode == .staticDisplay ? "CUPCAKE_UI_TEST_OCR_STATIC_B64" : "CUPCAKE_UI_TEST_OCR_STREAM_B64"
        let ext = mode == .staticDisplay ? "png" : "mp4"
        if let b64 = env[b64Key], !b64.isEmpty, let decoded = Data(base64Encoded: b64) {
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("cupcake-ui-test-ocr-\(mode.rawValue).\(ext)")
            if (try? decoded.write(to: tempURL, options: .atomic)) != nil {
                inputSource = .importedFile
                loadLocalFile(at: tempURL)
                return true
            }
        }
        let pathKey = mode == .staticDisplay ? "CUPCAKE_UI_TEST_OCR_STATIC_FIXTURE" : "CUPCAKE_UI_TEST_OCR_STREAM_FIXTURE"
        guard let path = env[pathKey], !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            return false
        }
        inputSource = .importedFile
        loadLocalFile(at: URL(fileURLWithPath: path))
        return true
    }

    private func handleImportedFile(_ result: Result<[URL], Error>) {
        errorMessage = nil
        guard case .success(let urls) = result, let pickedURL = urls.first else {
            if case .failure(let error) = result {
                errorMessage = error.localizedDescription
            }
            return
        }

        let accessed = pickedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                pickedURL.stopAccessingSecurityScopedResource()
            }
        }
        loadLocalFile(at: pickedURL)
    }

    private func loadLocalFile(at pickedURL: URL) {
        let ext = pickedURL.pathExtension.lowercased()
        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake-ocr-import-\(UUID().uuidString).\(ext.isEmpty ? "dat" : ext)")
        do {
            if FileManager.default.fileExists(atPath: tempCopy.path) {
                try FileManager.default.removeItem(at: tempCopy)
            }
            try FileManager.default.copyItem(at: pickedURL, to: tempCopy)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        if ["mp4", "mov", "m4v"].contains(ext) {
            importedVideoURL = tempCopy
            pendingVideoURL = tempCopy
            captureMode = .continuousStream
            Task {
                let asset = AVURLAsset(url: tempCopy)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                if let thumb = try? await generator.image(at: .zero).image {
                    await MainActor.run {
                        importedImage = thumb
                    }
                }
            }
        } else if let data = try? Data(contentsOf: tempCopy),
                  let cgImage = BenchVisionOCREngine.decodeCGImage(from: data) {
            importedImageData = data
            importedImage = cgImage
            importedVideoURL = nil
            captureMode = .staticDisplay
        } else {
            errorMessage = "Unsupported file format."
        }
    }

    private func cleanupAndDismiss() {
        streamTask?.cancel()
        cameraController.stop()
        dismiss()
    }
}
