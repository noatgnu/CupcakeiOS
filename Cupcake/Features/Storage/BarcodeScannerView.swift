import SwiftUI
import Vision

#if os(iOS)
import VisionKit

struct BarcodeScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    static let recognizedSymbologies: [VNBarcodeSymbology] = [
        .ean13, .ean8, .code128, .code39, .code39Checksum, .codabar, .upce, .itf14, .qr, .dataMatrix,
    ]

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: Self.recognizedSymbologies)],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard case let .barcode(barcode) = addedItems.first, let payload = barcode.payloadStringValue else { return }
            onScan(payload)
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
    var onDetect: ((String) -> Void)?

    private static let symbologies: [VNBarcodeSymbology] = [
        .ean13, .ean8, .code128, .code39, .code39Checksum, .codabar, .upce, .itf14, .qr, .dataMatrix,
    ]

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
        if isProcessingFrame || hasDeliveredScan {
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
        guard let payload = request.results?.compactMap(\.payloadStringValue).first, !payload.isEmpty else { return }

        lock.lock()
        hasDeliveredScan = true
        lock.unlock()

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
#endif
