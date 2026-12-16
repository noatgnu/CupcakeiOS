import Foundation

public enum IdempotencyKey {
    public static let headerName = "Idempotency-Key"

    @TaskLocal public static var current: String?
}

extension APIError {
    public var isIdempotentRequestInProgress: Bool {
        guard case let .http(status, body) = self, status == 409,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let detail = object["detail"] as? String else { return false }
        return detail.contains(IdempotencyKey.headerName) && detail.contains("still being processed")
    }
}
