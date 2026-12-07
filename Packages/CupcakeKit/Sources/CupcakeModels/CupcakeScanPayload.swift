import Foundation

public enum CupcakeBenchAction: String, Codable, Sendable, CaseIterable {
    case nextStep = "next-step"
    case previousStep = "prev-step"
    case timerToggle = "timer-toggle"
    case takePhoto = "take-photo"
    case startNote = "start-note"
    case readDisplay = "read-display"
    case confirm = "confirm"
    case cancel = "cancel"

    public var displayTitle: String {
        switch self {
        case .nextStep: return "Next Step"
        case .previousStep: return "Previous Step"
        case .timerToggle: return "Start / Pause Timer"
        case .takePhoto: return "Take Photo"
        case .startNote: return "Start Note"
        case .readDisplay: return "Read Instrument Display"
        case .confirm: return "Confirm"
        case .cancel: return "Cancel"
        }
    }
}

public enum CupcakeScanPayload: Equatable, Sendable {
    case storedReagent(serverID: Int64, storageObjectServerID: Int64?)
    case storageObject(serverID: Int64)
    case instrument(serverID: Int64)
    case sessionAnnotation(sessionServerID: Int64, annotationServerID: Int64?)
    case benchAction(CupcakeBenchAction)
    case barcode(String)
}

public enum CupcakeScanPayloadParser {
    public static func parse(_ raw: String) -> CupcakeScanPayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            if scheme == "cupcake" {
                if let parsed = parseCupcakeScheme(url) {
                    return parsed
                }
            } else if scheme == "http" || scheme == "https" {
                if let parsed = parseWebURL(url) {
                    return parsed
                }
            }
        }

        return .barcode(trimmed)
    }

    public static func webOrigin(from serverBaseURLString: String?) -> String? {
        guard let raw = serverBaseURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              var components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host != nil else {
            return nil
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        for suffix in ["/api/v1", "/api"] {
            if path.lowercased().hasSuffix(suffix) {
                path = String(path.dropLast(suffix.count))
                break
            }
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.string
    }

    public static func shareURL(
        serverBaseURLString: String?,
        storedReagentServerID: Int64,
        storageObjectServerID: Int64?
    ) -> URL? {
        if let origin = webOrigin(from: serverBaseURLString), let storageObjectServerID {
            return URL(string: "\(origin)/storage/\(storageObjectServerID)?reagentId=\(storedReagentServerID)")
        }
        if let storageObjectServerID {
            return URL(string: "cupcake://reagent/\(storedReagentServerID)?storage=\(storageObjectServerID)")
        }
        return URL(string: "cupcake://reagent/\(storedReagentServerID)")
    }

    public static func shareURL(
        serverBaseURLString: String?,
        storageObjectServerID: Int64
    ) -> URL? {
        if let origin = webOrigin(from: serverBaseURLString) {
            return URL(string: "\(origin)/storage/\(storageObjectServerID)")
        }
        return URL(string: "cupcake://storage/\(storageObjectServerID)")
    }

    public static func shareURL(
        serverBaseURLString: String?,
        instrumentServerID: Int64
    ) -> URL? {
        if let origin = webOrigin(from: serverBaseURLString) {
            return URL(string: "\(origin)/instruments/\(instrumentServerID)")
        }
        return URL(string: "cupcake://instrument/\(instrumentServerID)")
    }

    public static func actionURI(for action: CupcakeBenchAction) -> URL {
        URL(string: "cupcake://action/\(action.rawValue)")!
    }

    private static func parseCupcakeScheme(_ url: URL) -> CupcakeScanPayload? {
        guard let host = url.host?.lowercased() else { return nil }
        let pathSegments = url.pathComponents.filter { $0 != "/" }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        switch host {
        case "reagent", "stored-reagent":
            let idString = pathSegments.first ?? queryItems.first(where: { $0.name == "id" || $0.name == "reagentId" })?.value
            guard let idString, let serverID = Int64(idString) else { return nil }
            let storageID = queryItems.first(where: { $0.name == "storage" || $0.name == "storageId" })?.value.flatMap(Int64.init)
            return .storedReagent(serverID: serverID, storageObjectServerID: storageID)

        case "storage":
            let idString = pathSegments.first ?? queryItems.first(where: { $0.name == "id" })?.value
            guard let idString, let storageID = Int64(idString) else { return nil }
            if let reagentID = queryItems.first(where: { $0.name == "reagentId" || $0.name == "reagent" })?.value.flatMap(Int64.init) {
                return .storedReagent(serverID: reagentID, storageObjectServerID: storageID)
            }
            return .storageObject(serverID: storageID)

        case "instrument", "instruments":
            let idString = pathSegments.first ?? queryItems.first(where: { $0.name == "id" })?.value
            guard let idString, let instrumentID = Int64(idString) else { return nil }
            return .instrument(serverID: instrumentID)

        case "action":
            let actionName = (pathSegments.first ?? queryItems.first(where: { $0.name == "name" })?.value)?.lowercased()
            guard let actionName, let action = CupcakeBenchAction(rawValue: actionName) else { return nil }
            return .benchAction(action)

        case "annotation":
            guard let sessionID = queryItems.first(where: { $0.name == "session" })?.value.flatMap(Int64.init) else {
                return nil
            }
            let annotationID = queryItems.first(where: { $0.name == "id" })?.value.flatMap(Int64.init)
            return .sessionAnnotation(sessionServerID: sessionID, annotationServerID: annotationID)

        default:
            return nil
        }
    }

    private static func parseWebURL(_ url: URL) -> CupcakeScanPayload? {
        let segments = url.pathComponents.filter { $0 != "/" }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        if let storageIndex = segments.lastIndex(where: { $0.lowercased() == "storage" }),
           storageIndex + 1 < segments.count,
           let storageID = Int64(segments[storageIndex + 1]) {
            if let reagentID = queryItems.first(where: { $0.name == "reagentId" || $0.name == "reagent" })?.value.flatMap(Int64.init) {
                return .storedReagent(serverID: reagentID, storageObjectServerID: storageID)
            }
            return .storageObject(serverID: storageID)
        }

        if let instrumentIndex = segments.lastIndex(where: { $0.lowercased() == "instruments" }),
           instrumentIndex + 1 < segments.count,
           let instrumentID = Int64(segments[instrumentIndex + 1]) {
            return .instrument(serverID: instrumentID)
        }

        return nil
    }
}
