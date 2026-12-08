import CupcakeModels
import SwiftUI
import Vision

#if os(iOS)
import VisionKit

struct BarcodeScannerView: UIViewControllerRepresentable {
    let isContinuous: Bool
    let cooldownInterval: TimeInterval
    let onScan: (String) -> Void

    init(
        isContinuous: Bool = false,
        cooldownInterval: TimeInterval = 2.5,
        onScan: @escaping (String) -> Void
    ) {
        self.isContinuous = isContinuous
        self.cooldownInterval = cooldownInterval
        self.onScan = onScan
    }

    static let recognizedSymbologies: [VNBarcodeSymbology] = [
        .ean13, .ean8, .code128, .code39, .code39Checksum, .codabar, .upce, .itf14, .qr, .dataMatrix,
    ]

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: Self.recognizedSymbologies)],
            qualityLevel: .balanced,
            recognizesMultipleItems: isContinuous,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isContinuous: isContinuous, cooldownInterval: cooldownInterval, onScan: onScan)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let isContinuous: Bool
        var debouncer: CupcakeScanDebouncer
        var hasDeliveredSingleScan = false
        var onScan: (String) -> Void

        init(isContinuous: Bool, cooldownInterval: TimeInterval, onScan: @escaping (String) -> Void) {
            self.isContinuous = isContinuous
            self.debouncer = CupcakeScanDebouncer(cooldownInterval: cooldownInterval)
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            process(items: addedItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard isContinuous else { return }
            process(items: updatedItems)
        }

        private func process(items: [RecognizedItem]) {
            for item in items {
                guard case let .barcode(barcode) = item,
                      let payload = barcode.payloadStringValue,
                      !payload.isEmpty else { continue }
                if isContinuous {
                    if let accepted = debouncer.acceptIfReady(payload) {
                        onScan(accepted)
                    }
                } else if !hasDeliveredSingleScan {
                    hasDeliveredSingleScan = true
                    onScan(payload)
                    return
                }
            }
        }
    }
}

enum BarcodeScannerAvailability {
    static var isSupported: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }
}

struct BarcodeScannerSheet: View {
    let title: String
    let onScan: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(title: String = "Scan Barcode", onScan: @escaping (String) -> Void) {
        self.title = title
        self.onScan = onScan
    }

    var body: some View {
        NavigationStack {
            BarcodeScannerView { payload in
                onScan(payload)
                dismiss()
            }
            .ignoresSafeArea()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct ContinuousScanStandSheet<BannerContent: View>: View {
    let title: String
    let subtitle: String
    let statusText: String?
    let unmatchedBarcode: String?
    let onScan: (String) -> Void
    let onRegisterNewReagent: ((String) -> Void)?
    let onBindExistingReagent: ((String) -> Void)?
    @ViewBuilder let bannerContent: () -> BannerContent

    @Environment(\.dismiss) private var dismiss
    @State private var manualPayloadText = ""
    @State private var manualDebouncer = CupcakeScanDebouncer(cooldownInterval: 0.4)
    @State private var recentScans: [String] = []

    init(
        title: String = "Continuous Scan Stand",
        subtitle: String = "Hold reagent bottles, QR labels, or Bench Action QR cards in view (2.5s cooldown).",
        statusText: String? = nil,
        unmatchedBarcode: String? = nil,
        onScan: @escaping (String) -> Void,
        onRegisterNewReagent: ((String) -> Void)? = nil,
        onBindExistingReagent: ((String) -> Void)? = nil,
        @ViewBuilder bannerContent: @escaping () -> BannerContent
    ) {
        self.title = title
        self.subtitle = subtitle
        self.statusText = statusText
        self.unmatchedBarcode = unmatchedBarcode
        self.onScan = onScan
        self.onRegisterNewReagent = onRegisterNewReagent
        self.onBindExistingReagent = onBindExistingReagent
        self.bannerContent = bannerContent
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack(alignment: .bottom) {
                    if BarcodeScannerAvailability.isSupported {
                        BarcodeScannerView(isContinuous: true, cooldownInterval: 2.5) { payload in
                            deliverPayload(payload)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.secondary.opacity(0.15))
                            .overlay {
                                ContentUnavailableView(
                                    "Live Camera Unavailable",
                                    systemImage: "qrcode.viewfinder",
                                    description: Text("Use a hardware barcode scanner or enter a barcode/URI below.")
                                )
                            }
                    }

                    if let statusText, !statusText.isEmpty {
                        Text(statusText)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.72), in: Capsule())
                            .padding(12)
                            .accessibilityIdentifier("scanStandStatusLabel")
                    }
                }
                .frame(minHeight: 260)

                bannerContent()

                if let unmatchedBarcode, !unmatchedBarcode.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Unmatched barcode: \(unmatchedBarcode)")
                            .font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("scanStandUnmatchedBarcodeLabel")
                        HStack(spacing: 10) {
                            if let onRegisterNewReagent {
                                Button {
                                    onRegisterNewReagent(unmatchedBarcode)
                                } label: {
                                    Label("Register New", systemImage: "plus.circle")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("scanStandRegisterNewButton")
                            }
                            if let onBindExistingReagent {
                                Button {
                                    onBindExistingReagent(unmatchedBarcode)
                                } label: {
                                    Label("Bind to Existing", systemImage: "link.badge.plus")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("scanStandBindExistingButton")
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 8) {
                    TextField("Manual barcode or cupcake:// URI", text: $manualPayloadText)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("scanStandManualPayloadField")
                        .onSubmit { submitManualPayload() }
                    Button("Scan") {
                        submitManualPayload()
                    }
                    .buttonStyle(.bordered)
                    .disabled(manualPayloadText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("scanStandManualSubmitButton")
                }

                if !recentScans.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recentScans, id: \.self) { code in
                                Text(code)
                                    .font(.caption.monospaced())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                    }
                }

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeScanStandButton")
                }
            }
        }
    }

    private func submitManualPayload() {
        let trimmed = manualPayloadText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manualPayloadText = ""
        if let accepted = manualDebouncer.acceptIfReady(trimmed) {
            deliverPayload(accepted)
        }
    }

    private func deliverPayload(_ payload: String) {
        if recentScans.first != payload {
            recentScans.insert(payload, at: 0)
            if recentScans.count > 6 {
                recentScans = Array(recentScans.prefix(6))
            }
        }
        onScan(payload)
    }
}

#elseif os(macOS)
import AVFoundation
import AppKit
import Combine

enum BarcodeScannerAvailability {
    static var isSupported: Bool {
        !AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices.isEmpty
    }
}

@MainActor
private final class MacBarcodeCameraController: NSObject, ObservableObject {
    @Published var availableDevices: [AVCaptureDevice] = []
    @Published var selectedDeviceID: String?
    @Published var errorMessage: String?

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "cupcake.macos.barcode.session")
    private let outputQueue = DispatchQueue(label: "cupcake.macos.barcode.output")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let lock = NSLock()
    nonisolated(unsafe) private var isProcessingFrame = false
    nonisolated(unsafe) private var hasDeliveredScan = false
    nonisolated(unsafe) var isContinuous = false
    nonisolated(unsafe) private var debouncer = CupcakeScanDebouncer(cooldownInterval: 2.5)
    var onDetect: ((String) -> Void)?

    private static let symbologies: [VNBarcodeSymbology] = [
        .ean13, .ean8, .code128, .code39, .code39Checksum, .codabar, .upce, .itf14, .qr, .dataMatrix,
    ]

    func configureContinuous(_ continuous: Bool, cooldownInterval: TimeInterval = 2.5) {
        lock.lock()
        isContinuous = continuous
        hasDeliveredScan = false
        debouncer = CupcakeScanDebouncer(cooldownInterval: cooldownInterval)
        lock.unlock()
    }

    func start() {
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices
        availableDevices = devices
        guard let initial = devices.first(where: { $0.uniqueID == selectedDeviceID }) ?? devices.first else {
            errorMessage = "No camera available on this Mac."
            return
        }
        selectedDeviceID = initial.uniqueID
        configureAndRun(device: initial)
    }

    func switchCamera(to uniqueID: String) {
        guard let device = availableDevices.first(where: { $0.uniqueID == uniqueID }) else { return }
        selectedDeviceID = device.uniqueID
        configureAndRun(device: device)
    }

    func stop() {
        sessionQueue.async { [session] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    private func configureAndRun(device: AVCaptureDevice) {
        errorMessage = nil
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .denied || status == .restricted {
            errorMessage = "Camera permission denied. Enable Camera access in System Settings."
            return
        }
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.configureAndRun(device: device)
                    } else {
                        self.errorMessage = "Camera permission is required to scan barcodes."
                    }
                }
            }
            return
        }
        let targetID = device.uniqueID
        sessionQueue.async { [weak self] in
            guard let self, let captureDevice = AVCaptureDevice(uniqueID: targetID) else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .high
            for input in self.session.inputs {
                self.session.removeInput(input)
            }
            for output in self.session.outputs {
                self.session.removeOutput(output)
            }
            do {
                let input = try AVCaptureDeviceInput(device: captureDevice)
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self, queue: self.outputQueue)
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                }
                self.session.commitConfiguration()
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            } catch {
                self.session.commitConfiguration()
                Task { @MainActor in
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}

extension MacBarcodeCameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        lock.lock()
        let continuous = isContinuous
        if isProcessingFrame || (!continuous && hasDeliveredScan) {
            lock.unlock()
            return
        }
        isProcessingFrame = true
        lock.unlock()

        defer {
            lock.lock()
            isProcessingFrame = false
            lock.unlock()
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let request = VNDetectBarcodesRequest()
        request.symbologies = Self.symbologies
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([request])
        let payloads = request.results?.compactMap(\.payloadStringValue).filter { !$0.isEmpty } ?? []
        guard !payloads.isEmpty else { return }

        var acceptedPayload: String?
        lock.lock()
        if isContinuous {
            for candidate in payloads {
                if let accepted = debouncer.acceptIfReady(candidate) {
                    acceptedPayload = accepted
                    break
                }
            }
        } else if !hasDeliveredScan, let first = payloads.first {
            hasDeliveredScan = true
            acceptedPayload = first
        }
        lock.unlock()

        guard let payload = acceptedPayload else { return }

        Task { @MainActor [weak self] in
            self?.onDetect?(payload)
        }
    }
}

private struct MacBarcodePreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ nsView: PreviewView, context: Context) {
        nsView.previewLayer.session = session
    }

    final class PreviewView: NSView {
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

struct BarcodeScannerSheet: View {
    let title: String
    let onScan: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = MacBarcodeCameraController()

    init(title: String = "Scan Barcode", onScan: @escaping (String) -> Void) {
        self.title = title
        self.onScan = onScan
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if controller.availableDevices.count > 1 {
                    HStack {
                        Text("Camera")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Picker("Camera", selection: Binding(
                            get: { controller.selectedDeviceID ?? "" },
                            set: { controller.switchCamera(to: $0) }
                        )) {
                            ForEach(controller.availableDevices, id: \.uniqueID) { device in
                                Text(device.localizedName).tag(device.uniqueID)
                            }
                        }
                        .labelsHidden()
                        Spacer()
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)
                    if let errorMessage = controller.errorMessage {
                        ContentUnavailableView("Camera Unavailable", systemImage: "camera.metering.unknown", description: Text(errorMessage))
                            .foregroundStyle(.white)
                    } else {
                        MacBarcodePreviewView(session: controller.session)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                            .frame(width: 260, height: 180)
                    }
                }
                .frame(minHeight: 320)

                Text("Hold a 1D barcode, QR code, or DataMatrix label in front of the camera.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        controller.stop()
                        dismiss()
                    }
                }
            }
            .onAppear {
                controller.configureContinuous(false)
                controller.onDetect = { payload in
                    controller.stop()
                    onScan(payload)
                    dismiss()
                }
                controller.start()
            }
            .onDisappear {
                controller.stop()
            }
        }
        .frame(minWidth: 520, minHeight: 440)
    }
}

struct ContinuousScanStandSheet<BannerContent: View>: View {
    let title: String
    let subtitle: String
    let statusText: String?
    let unmatchedBarcode: String?
    let onScan: (String) -> Void
    let onRegisterNewReagent: ((String) -> Void)?
    let onBindExistingReagent: ((String) -> Void)?
    @ViewBuilder let bannerContent: () -> BannerContent

    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = MacBarcodeCameraController()
    @State private var manualPayloadText = ""
    @State private var manualDebouncer = CupcakeScanDebouncer(cooldownInterval: 0.4)
    @State private var recentScans: [String] = []

    init(
        title: String = "Continuous Scan Stand",
        subtitle: String = "Hold reagent bottles, QR labels, or Bench Action QR cards in front of any built-in, USB, or Continuity camera (2.5s cooldown).",
        statusText: String? = nil,
        unmatchedBarcode: String? = nil,
        onScan: @escaping (String) -> Void,
        onRegisterNewReagent: ((String) -> Void)? = nil,
        onBindExistingReagent: ((String) -> Void)? = nil,
        @ViewBuilder bannerContent: @escaping () -> BannerContent
    ) {
        self.title = title
        self.subtitle = subtitle
        self.statusText = statusText
        self.unmatchedBarcode = unmatchedBarcode
        self.onScan = onScan
        self.onRegisterNewReagent = onRegisterNewReagent
        self.onBindExistingReagent = onBindExistingReagent
        self.bannerContent = bannerContent
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if controller.availableDevices.count > 1 {
                    HStack {
                        Text("Camera")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Picker("Camera", selection: Binding(
                            get: { controller.selectedDeviceID ?? "" },
                            set: { controller.switchCamera(to: $0) }
                        )) {
                            ForEach(controller.availableDevices, id: \.uniqueID) { device in
                                Text(device.localizedName).tag(device.uniqueID)
                            }
                        }
                        .labelsHidden()
                        Spacer()
                    }
                }

                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)
                    if let errorMessage = controller.errorMessage {
                        ContentUnavailableView("Camera Unavailable", systemImage: "camera.metering.unknown", description: Text(errorMessage))
                            .foregroundStyle(.white)
                    } else {
                        MacBarcodePreviewView(session: controller.session)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                            .frame(width: 260, height: 180)
                    }
                    if let statusText, !statusText.isEmpty {
                        Text(statusText)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.75), in: Capsule())
                            .padding(12)
                            .accessibilityIdentifier("scanStandStatusLabel")
                    }
                }
                .frame(minHeight: 280)

                bannerContent()

                if let unmatchedBarcode, !unmatchedBarcode.isEmpty {
                    HStack(spacing: 10) {
                        Text("Unmatched barcode: \(unmatchedBarcode)")
                            .font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("scanStandUnmatchedBarcodeLabel")
                        Spacer()
                        if let onRegisterNewReagent {
                            Button("Register New") {
                                onRegisterNewReagent(unmatchedBarcode)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("scanStandRegisterNewButton")
                        }
                        if let onBindExistingReagent {
                            Button("Bind to Existing") {
                                onBindExistingReagent(unmatchedBarcode)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("scanStandBindExistingButton")
                        }
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 8) {
                    TextField("Manual barcode or cupcake:// URI", text: $manualPayloadText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("scanStandManualPayloadField")
                        .onSubmit { submitManualPayload() }
                    Button("Scan") {
                        submitManualPayload()
                    }
                    .buttonStyle(.bordered)
                    .disabled(manualPayloadText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("scanStandManualSubmitButton")
                }

                if !recentScans.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recentScans, id: \.self) { code in
                                Text(code)
                                    .font(.caption.monospaced())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                    }
                }

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        controller.stop()
                        dismiss()
                    }
                    .accessibilityIdentifier("closeScanStandButton")
                }
            }
            .onAppear {
                controller.configureContinuous(true, cooldownInterval: 2.5)
                controller.onDetect = { payload in
                    deliverPayload(payload)
                }
                controller.start()
            }
            .onDisappear {
                controller.stop()
            }
        }
        .frame(minWidth: 580, minHeight: 540)
    }

    private func submitManualPayload() {
        let trimmed = manualPayloadText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manualPayloadText = ""
        if let accepted = manualDebouncer.acceptIfReady(trimmed) {
            deliverPayload(accepted)
        }
    }

    private func deliverPayload(_ payload: String) {
        if recentScans.first != payload {
            recentScans.insert(payload, at: 0)
            if recentScans.count > 6 {
                recentScans = Array(recentScans.prefix(6))
            }
        }
        onScan(payload)
    }
}
#endif
