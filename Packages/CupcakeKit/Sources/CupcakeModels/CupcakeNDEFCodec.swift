import Foundation

public struct CupcakeNDEFRecord: Equatable, Sendable {
    public static let tnfWellKnown: UInt8 = 0x01
    public static let uriType = Data([0x55])
    public static let textType = Data([0x54])

    public let tnf: UInt8
    public let type: Data
    public let identifier: Data
    public let payload: Data

    public init(tnf: UInt8, type: Data, identifier: Data = Data(), payload: Data) {
        self.tnf = tnf
        self.type = type
        self.identifier = identifier
        self.payload = payload
    }
}

public enum CupcakeNDEFCodec {
    private static let uriPrefixes: [String] = [
        "",
        "http://www.",
        "https://www.",
        "http://",
        "https://",
        "tel:",
        "mailto:",
        "ftp://anonymous:anonymous@",
        "ftp://ftp.",
        "ftps://",
        "sftp://",
        "smb://",
        "nfs://",
        "ftp://",
        "dav://",
        "news:",
        "telnet://",
        "imap:",
        "rtsp://",
        "urn:",
        "pop:",
        "sip:",
        "sips:",
        "tftp:",
        "btspp://",
        "btl2cap://",
        "btgoep://",
        "tcpobex://",
        "irdaobex://",
        "file://",
        "urn:epc:id:",
        "urn:epc:tag:",
        "urn:epc:pat:",
        "urn:epc:raw:",
        "urn:epc:",
        "urn:nfc:",
    ]

    public static func encodeURIPayload(_ uriString: String) -> Data? {
        let trimmed = uriString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var matchedCode: UInt8 = 0
        var matchedPrefixLength = 0
        for (index, prefix) in uriPrefixes.enumerated() where index > 0 {
            if trimmed.hasPrefix(prefix), prefix.count > matchedPrefixLength {
                matchedCode = UInt8(index)
                matchedPrefixLength = prefix.count
            }
        }

        let suffix = String(trimmed.dropFirst(matchedPrefixLength))
        guard let suffixData = suffix.data(using: .utf8) else { return nil }
        var payload = Data(capacity: 1 + suffixData.count)
        payload.append(matchedCode)
        payload.append(suffixData)
        return payload
    }

    public static func decodeURIPayload(_ payload: Data) -> String? {
        guard let code = payload.first else { return nil }
        let index = Int(code)
        guard index < uriPrefixes.count else { return nil }
        let suffixData = payload.dropFirst()
        guard let suffix = String(data: suffixData, encoding: .utf8) else { return nil }
        let full = uriPrefixes[index] + suffix
        let trimmed = full.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func decodeTextPayload(_ payload: Data) -> String? {
        guard let statusByte = payload.first else { return nil }
        let isUTF16 = (statusByte & 0x80) != 0
        let languageLength = Int(statusByte & 0x3F)
        let textStart = 1 + languageLength
        guard textStart <= payload.count else { return nil }
        let textData = payload.subdata(in: textStart..<payload.count)
        let encoding: String.Encoding = isUTF16 ? .utf16 : .utf8
        let decoded = String(data: textData, encoding: encoding)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (decoded?.isEmpty == false) ? decoded : nil
    }

    public static func makeURIRecord(for uriString: String) -> CupcakeNDEFRecord? {
        guard let payload = encodeURIPayload(uriString) else { return nil }
        return CupcakeNDEFRecord(
            tnf: CupcakeNDEFRecord.tnfWellKnown,
            type: CupcakeNDEFRecord.uriType,
            payload: payload
        )
    }

    public static func extractPayloadString(from records: [CupcakeNDEFRecord]) -> String? {
        for record in records where record.tnf == CupcakeNDEFRecord.tnfWellKnown && record.type == CupcakeNDEFRecord.uriType {
            if let decoded = decodeURIPayload(record.payload) {
                return decoded
            }
        }
        for record in records where record.tnf == CupcakeNDEFRecord.tnfWellKnown && record.type == CupcakeNDEFRecord.textType {
            if let decoded = decodeTextPayload(record.payload) {
                return decoded
            }
        }
        return nil
    }

    public static func parseScanPayload(from records: [CupcakeNDEFRecord]) -> CupcakeScanPayload? {
        guard let raw = extractPayloadString(from: records) else { return nil }
        return CupcakeScanPayloadParser.parse(raw)
    }

    public static func estimatedNDEFMessageByteSize(for uriString: String) -> Int {
        guard let payload = encodeURIPayload(uriString) else { return 0 }
        let headerOverhead = payload.count < 256 ? 4 : 7
        return headerOverhead + payload.count
    }

    public static func uriString(
        forStoredReagentServerID serverID: Int64,
        storageObjectServerID: Int64?,
        serverBaseURLString: String?,
        mode: CupcakeQRLabelEncodingMode
    ) -> String {
        switch mode {
        case .webShareURL:
            return CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: serverBaseURLString,
                storedReagentServerID: serverID,
                storageObjectServerID: storageObjectServerID
            )?.absoluteString ?? "cupcake://reagent/\(serverID)"
        case .offlineCupcakeURI:
            if let storageObjectServerID {
                return "cupcake://reagent/\(serverID)?storage=\(storageObjectServerID)"
            }
            return "cupcake://reagent/\(serverID)"
        }
    }

    public static func uriString(
        forStorageObjectServerID serverID: Int64,
        serverBaseURLString: String?,
        mode: CupcakeQRLabelEncodingMode
    ) -> String {
        switch mode {
        case .webShareURL:
            return CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: serverBaseURLString,
                storageObjectServerID: serverID
            )?.absoluteString ?? "cupcake://storage/\(serverID)"
        case .offlineCupcakeURI:
            return "cupcake://storage/\(serverID)"
        }
    }

    public static func uriString(
        forInstrumentServerID serverID: Int64,
        serverBaseURLString: String?,
        mode: CupcakeQRLabelEncodingMode
    ) -> String {
        switch mode {
        case .webShareURL:
            return CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: serverBaseURLString,
                instrumentServerID: serverID
            )?.absoluteString ?? "cupcake://instrument/\(serverID)"
        case .offlineCupcakeURI:
            return "cupcake://instrument/\(serverID)"
        }
    }
}
