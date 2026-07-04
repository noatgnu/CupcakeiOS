import Foundation

public enum CupcakeQRLabelEncodingMode: String, CaseIterable, Identifiable, Sendable {
    case webShareURL
    case offlineCupcakeURI

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .webShareURL: return "Web Share URL"
        case .offlineCupcakeURI: return "Compact Offline URI"
        }
    }

    public var descriptionText: String {
        switch self {
        case .webShareURL: return "Opens in web browsers and Cupcake native apps."
        case .offlineCupcakeURI: return "Compact cupcake:// URI for tiny cryovial labels and offline-only scanning."
        }
    }
}

public struct CupcakeQRLabelSpec: Identifiable, Equatable, Sendable {
    public let id: String
    public let badge: String
    public let title: String
    public let subtitle: String?
    public let payload: String
    public let footer: String?

    public init(
        id: String = UUID().uuidString,
        badge: String,
        title: String,
        subtitle: String? = nil,
        payload: String,
        footer: String? = nil
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.payload = payload
        self.footer = footer
    }

    public static func benchActionDeck() -> [CupcakeQRLabelSpec] {
        CupcakeBenchAction.allCases.map { action in
            CupcakeQRLabelSpec(
                id: "bench-action-\(action.rawValue)",
                badge: "BENCH ACTION",
                title: action.displayTitle,
                subtitle: action.benchHint,
                payload: CupcakeScanPayloadParser.actionURI(for: action).absoluteString,
                footer: "cupcake://action/\(action.rawValue)"
            )
        }
    }

    public static func forStoredReagent(
        name: String,
        serverID: Int64,
        storageObjectServerID: Int64?,
        storageLocationName: String?,
        barcode: String?,
        quantitySummary: String?,
        serverBaseURLString: String?,
        mode: CupcakeQRLabelEncodingMode
    ) -> CupcakeQRLabelSpec {
        let payload: String
        switch mode {
        case .webShareURL:
            payload = CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: serverBaseURLString,
                storedReagentServerID: serverID,
                storageObjectServerID: storageObjectServerID
            )?.absoluteString ?? "cupcake://reagent/\(serverID)"
        case .offlineCupcakeURI:
            if let storageObjectServerID {
                payload = "cupcake://reagent/\(serverID)?storage=\(storageObjectServerID)"
            } else {
                payload = "cupcake://reagent/\(serverID)"
            }
        }
        let subtitleParts = [storageLocationName, quantitySummary].compactMap { value -> String? in
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
        let footerParts = [
            barcode?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty.map { "Barcode: \($0)" },
            "ID #\(serverID)",
        ].compactMap { $0 }

        return CupcakeQRLabelSpec(
            id: "reagent-\(serverID)-\(mode.rawValue)",
            badge: "REAGENT",
            title: name,
            subtitle: subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " · "),
            payload: payload,
            footer: footerParts.joined(separator: " · ")
        )
    }

    public static func forStorageLocation(
        name: String,
        objectType: String,
        serverID: Int64,
        breadcrumb: String?,
        serverBaseURLString: String?,
        mode: CupcakeQRLabelEncodingMode
    ) -> CupcakeQRLabelSpec {
        let payload: String
        switch mode {
        case .webShareURL:
            payload = CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: serverBaseURLString,
                storageObjectServerID: serverID
            )?.absoluteString ?? "cupcake://storage/\(serverID)"
        case .offlineCupcakeURI:
            payload = "cupcake://storage/\(serverID)"
        }
        return CupcakeQRLabelSpec(
            id: "storage-\(serverID)-\(mode.rawValue)",
            badge: "STORAGE",
            title: name,
            subtitle: breadcrumb?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? objectType,
            payload: payload,
            footer: "\(objectType) · ID #\(serverID)"
        )
    }

    public static func forInstrument(
        name: String,
        serverID: Int64,
        descriptionText: String?,
        serverBaseURLString: String?,
        mode: CupcakeQRLabelEncodingMode
    ) -> CupcakeQRLabelSpec {
        let payload: String
        switch mode {
        case .webShareURL:
            payload = CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: serverBaseURLString,
                instrumentServerID: serverID
            )?.absoluteString ?? "cupcake://instrument/\(serverID)"
        case .offlineCupcakeURI:
            payload = "cupcake://instrument/\(serverID)"
        }
        return CupcakeQRLabelSpec(
            id: "instrument-\(serverID)-\(mode.rawValue)",
            badge: "INSTRUMENT",
            title: name,
            subtitle: descriptionText?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            payload: payload,
            footer: "Instrument #\(serverID)"
        )
    }
}

public extension CupcakeBenchAction {
    var benchHint: String {
        switch self {
        case .nextStep: return "Advance to the next protocol step"
        case .previousStep: return "Return to the previous protocol step"
        case .timerToggle: return "Start or pause the active step timer"
        case .takePhoto: return "Capture a photo for the current step"
        case .startNote: return "Start voice dictation for a step note"
        case .readDisplay: return "Open instrument display OCR reader"
        case .confirm: return "Confirm the pending voice or scan action"
        case .cancel: return "Cancel the pending confirmation"
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
