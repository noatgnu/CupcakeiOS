import CupcakeModels
import Foundation
import SwiftUI

#if os(iOS) && canImport(CoreNFC)
import CoreNFC

enum CupcakeNFCAvailability {
    static var isSupported: Bool {
        NFCNDEFReaderSession.readingAvailable
    }
}

@Observable
@MainActor
final class CupcakeNFCService: NSObject {
    private(set) var isSessionActive = false
    private(set) var statusMessage: String?
    private(set) var lastErrorMessage: String?

    @ObservationIgnored private var readerSession: NFCNDEFReaderSession?
    @ObservationIgnored private var pendingWriteURI: String?
    @ObservationIgnored private var onReadPayload: ((String) -> Void)?
    @ObservationIgnored private var onWriteSuccess: (() -> Void)?

    func startReading(
        alertMessage: String = "Hold the top of your iPhone near a Cupcake NFC tag.",
        onPayload: @escaping (String) -> Void
    ) {
        guard CupcakeNFCAvailability.isSupported else {
            lastErrorMessage = "NFC is not available on this device."
            return
        }
        cancelSession()
        pendingWriteURI = nil
        onWriteSuccess = nil
        onReadPayload = onPayload
        lastErrorMessage = nil
        statusMessage = "Waiting for NFC tag…"

        let session = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: true)
        session.alertMessage = alertMessage
        readerSession = session
        isSessionActive = true
        session.begin()
    }

    func startWriting(
        uriString: String,
        alertMessage: String = "Hold a writable NFC tag near the top of your iPhone.",
        onSuccess: @escaping () -> Void
    ) {
        guard CupcakeNFCAvailability.isSupported else {
            lastErrorMessage = "NFC is not available on this device."
            return
        }
        guard CupcakeNDEFCodec.encodeURIPayload(uriString) != nil else {
            lastErrorMessage = "Invalid URI for NFC tag."
            return
        }
        cancelSession()
        pendingWriteURI = uriString
        onReadPayload = nil
        onWriteSuccess = onSuccess
        lastErrorMessage = nil
        statusMessage = "Ready to write NFC tag…"

        let session = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: false)
        session.alertMessage = alertMessage
        readerSession = session
        isSessionActive = true
        session.begin()
    }

    func cancelSession() {
        readerSession?.invalidate()
        readerSession = nil
        isSessionActive = false
    }

    private func handleDetectedReadRecords(_ records: [CupcakeNDEFRecord]) {
        guard let payload = CupcakeNDEFCodec.extractPayloadString(from: records) else {
            lastErrorMessage = "NFC tag did not contain a readable URI or text record."
            statusMessage = nil
            isSessionActive = false
            return
        }
        statusMessage = "Read NFC tag"
        lastErrorMessage = nil
        isSessionActive = false
        let callback = onReadPayload
        onReadPayload = nil
        callback?(payload)
    }

    private func handleSessionFinished(error: Error?) {
        readerSession = nil
        isSessionActive = false
        if let nfcError = error as? NFCReaderError {
            if nfcError.code == .readerSessionInvalidationErrorFirstNDEFTagRead ||
                nfcError.code == .readerSessionInvalidationErrorUserCanceled {
                return
            }
            lastErrorMessage = nfcError.localizedDescription
        } else if let error {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func handleWriteCompleted(errorMessage: String?) {
        readerSession = nil
        pendingWriteURI = nil
        isSessionActive = false
        if let errorMessage {
            lastErrorMessage = errorMessage
            statusMessage = nil
        } else {
            lastErrorMessage = nil
            statusMessage = "NFC tag written successfully."
            let callback = onWriteSuccess
            onWriteSuccess = nil
            callback?()
        }
    }
}

extension CupcakeNFCService: NFCNDEFReaderSessionDelegate {
    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.handleSessionFinished(error: error)
        }
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        let records = messages.flatMap { message in
            message.records.map { record in
                CupcakeNDEFRecord(
                    tnf: record.typeNameFormat.rawValue,
                    type: record.type,
                    identifier: record.identifier,
                    payload: record.payload
                )
            }
        }
        Task { @MainActor [weak self] in
            self?.handleDetectedReadRecords(records)
        }
    }

    nonisolated func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        guard let tag = tags.first else { return }
        if tags.count > 1 {
            session.alertMessage = "More than one NFC tag detected. Hold a single tag near your iPhone."
            session.restartPolling()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let uriToWrite = self.pendingWriteURI

            session.connect(to: tag) { connectError in
                if let connectError {
                    session.invalidate(errorMessage: "Connection failed: \(connectError.localizedDescription)")
                    Task { @MainActor [weak self] in
                        self?.handleWriteCompleted(errorMessage: connectError.localizedDescription)
                    }
                    return
                }

                if let uriToWrite {
                    guard let encodedPayload = CupcakeNDEFCodec.encodeURIPayload(uriToWrite) else {
                        session.invalidate(errorMessage: "Unable to encode URI payload.")
                        Task { @MainActor [weak self] in
                            self?.handleWriteCompleted(errorMessage: "Unable to encode URI payload.")
                        }
                        return
                    }
                    let ndefPayload = NFCNDEFPayload(
                        format: .nfcWellKnown,
                        type: CupcakeNDEFRecord.uriType,
                        identifier: Data(),
                        payload: encodedPayload
                    )
                    let message = NFCNDEFMessage(records: [ndefPayload])

                    tag.queryNDEFStatus { status, capacity, queryError in
                        if let queryError {
                            session.invalidate(errorMessage: "Could not inspect NFC tag: \(queryError.localizedDescription)")
                            Task { @MainActor [weak self] in
                                self?.handleWriteCompleted(errorMessage: queryError.localizedDescription)
                            }
                            return
                        }
                        switch status {
                        case .notSupported:
                            session.invalidate(errorMessage: "This NFC tag is not NDEF compliant.")
                            Task { @MainActor [weak self] in
                                self?.handleWriteCompleted(errorMessage: "This NFC tag is not NDEF compliant.")
                            }
                        case .readOnly:
                            session.invalidate(errorMessage: "This NFC tag is read-only.")
                            Task { @MainActor [weak self] in
                                self?.handleWriteCompleted(errorMessage: "This NFC tag is read-only.")
                            }
                        case .readWrite:
                            if message.length > capacity {
                                let msg = "Tag capacity (\(capacity) bytes) is smaller than payload (\(message.length) bytes). Try Compact Offline URI."
                                session.invalidate(errorMessage: msg)
                                Task { @MainActor [weak self] in
                                    self?.handleWriteCompleted(errorMessage: msg)
                                }
                                return
                            }
                            tag.writeNDEF(message) { writeError in
                                if let writeError {
                                    session.invalidate(errorMessage: "Write failed: \(writeError.localizedDescription)")
                                    Task { @MainActor [weak self] in
                                        self?.handleWriteCompleted(errorMessage: writeError.localizedDescription)
                                    }
                                } else {
                                    session.alertMessage = "NFC tag written successfully."
                                    session.invalidate()
                                    Task { @MainActor [weak self] in
                                        self?.handleWriteCompleted(errorMessage: nil)
                                    }
                                }
                            }
                        @unknown default:
                            session.invalidate(errorMessage: "Unsupported NFC tag state.")
                            Task { @MainActor [weak self] in
                                self?.handleWriteCompleted(errorMessage: "Unsupported NFC tag state.")
                            }
                        }
                    }
                } else {
                    tag.readNDEF { message, readError in
                        if let readError {
                            session.invalidate(errorMessage: "Read failed: \(readError.localizedDescription)")
                            Task { @MainActor [weak self] in
                                self?.handleSessionFinished(error: readError)
                            }
                            return
                        }
                        let records = (message?.records ?? []).map { record in
                            CupcakeNDEFRecord(
                                tnf: record.typeNameFormat.rawValue,
                                type: record.type,
                                identifier: record.identifier,
                                payload: record.payload
                            )
                        }
                        session.alertMessage = "NFC tag read."
                        session.invalidate()
                        Task { @MainActor [weak self] in
                            self?.handleDetectedReadRecords(records)
                        }
                    }
                }
            }
        }
    }
}

#else

enum CupcakeNFCAvailability {
    static var isSupported: Bool { false }
}

@Observable
@MainActor
final class CupcakeNFCService {
    private(set) var isSessionActive = false
    private(set) var statusMessage: String?
    private(set) var lastErrorMessage: String?

    func startReading(alertMessage: String = "", onPayload: @escaping (String) -> Void) {
        lastErrorMessage = "NFC is not supported on this device."
    }

    func startWriting(uriString: String, alertMessage: String = "", onSuccess: @escaping () -> Void) {
        lastErrorMessage = "NFC is not supported on this device."
    }

    func cancelSession() {
        isSessionActive = false
    }
}

#endif

struct BindNFCTagSheet: View {
    let title: String
    let entityDescription: String
    let uriBuilder: (CupcakeQRLabelEncodingMode) -> String

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @State private var encodingMode: CupcakeQRLabelEncodingMode = .webShareURL
    @State private var nfcService = CupcakeNFCService()
    @State private var didWriteTag = false
    @State private var simulatedStatusMessage: String?

    private var currentURI: String {
        uriBuilder(encodingMode)
    }

    private var estimatedBytes: Int {
        CupcakeNDEFCodec.estimatedNDEFMessageByteSize(for: currentURI)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tag Payload") {
                    Text(entityDescription)
                        .font(.headline)
                    Picker("URI Format", selection: $encodingMode) {
                        ForEach(CupcakeQRLabelEncodingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("nfcEncodingModePicker")
                    Text(encodingMode.descriptionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(currentURI)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .accessibilityIdentifier("nfcPayloadPreviewLabel")
                    Text("Estimated NDEF size: \(estimatedBytes) bytes (fits NTAG213 144B: \(estimatedBytes <= 137 ? "Yes" : "Use NTAG215/216 or Compact URI"))")
                        .font(.caption)
                        .foregroundStyle(estimatedBytes <= 137 ? Color.secondary : Color.orange)
                }

                Section {
                    Button {
                        if appSession.isTutorialNotebook {
                            didWriteTag = true
                            simulatedStatusMessage = "Simulated in tutorial"
                            appSession.reportSimulatedTutorialAction("NFC tag write")
                            return
                        }
                        didWriteTag = false
                        simulatedStatusMessage = nil
                        nfcService.startWriting(
                            uriString: currentURI,
                            alertMessage: "Hold a passive NFC tag near the top of your iPhone to bind \(entityDescription)."
                        ) {
                            didWriteTag = true
                        }
                    } label: {
                        Label(
                            didWriteTag ? "Write Another NFC Tag" : "Write to NFC Tag",
                            systemImage: "wave.3.right.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((!CupcakeNFCAvailability.isSupported && !appSession.isTutorialNotebook) || nfcService.isSessionActive)
                    .accessibilityIdentifier("writeNFCTagButton")

                    if let status = simulatedStatusMessage ?? nfcService.statusMessage {
                        Label(status, systemImage: didWriteTag ? "checkmark.circle.fill" : "wave.3.right")
                            .foregroundStyle(didWriteTag ? .green : .secondary)
                    }
                    if let error = nfcService.lastErrorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("Passive NTAG213/215/216 tags work without batteries. Tap the bound tag anytime to open this item or act on it inside Bench Mode.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        nfcService.cancelSession()
                        dismiss()
                    }
                    .accessibilityIdentifier("closeBindNFCTagButton")
                }
            }
            .onDisappear {
                nfcService.cancelSession()
            }
        }
    }
}
