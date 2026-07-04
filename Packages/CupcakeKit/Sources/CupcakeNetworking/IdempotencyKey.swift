import Foundation

public enum IdempotencyKey {
    public static let headerName = "Idempotency-Key"

    @TaskLocal public static var current: String?
}
