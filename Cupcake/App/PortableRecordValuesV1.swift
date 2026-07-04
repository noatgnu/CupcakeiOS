import CryptoKit
import Foundation

nonisolated enum PortableRecordValuesV1 {
    static let timestampRange: ClosedRange<Int64> = -9_007_199_254_740_991...9_007_199_254_740_991

    static func milliseconds(_ date: Date) -> Int64? {
        Int64(exactly: (date.timeIntervalSince1970 * 1_000).rounded())
    }

    static func isLocalID(_ value: String) -> Bool {
        UUID(uuidString: value)?.uuidString.lowercased() == value
    }

    static func isServerID(_ value: String) -> Bool {
        guard let identifier = Int64(value), identifier > 0 else { return false }
        return String(identifier) == value
    }

    static func version3UUID(for name: String) -> String {
        var bytes = Array(Insecure.MD5.hash(data: Data(name.utf8)))
        bytes[6] = (bytes[6] & 0x0F) | 0x30
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let uuid = UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
        return uuid.uuidString.lowercased()
    }
}
