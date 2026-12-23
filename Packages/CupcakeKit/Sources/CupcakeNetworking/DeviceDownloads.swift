import CryptoKit
import Foundation

public enum DeviceDownloadKind: String, Codable, Sendable {
    case whisperModel
    case wakeWordModel
    case ontologyBundle
}

public struct DeviceDownloadRequest: Codable, Equatable, Sendable {
    public static let wifiOnlyThresholdBytes: Int64 = 100 * 1024 * 1024

    public var key: String
    public var kind: DeviceDownloadKind
    public var label: String
    public var url: URL?
    public var target: String
    public var expectedBytes: Int64
    public var sha256: String?
    public var wifiOnly: Bool

    public init(
        key: String,
        kind: DeviceDownloadKind,
        label: String,
        url: URL?,
        target: String,
        expectedBytes: Int64 = 0,
        sha256: String? = nil,
        wifiOnly: Bool? = nil
    ) {
        self.key = key
        self.kind = kind
        self.label = label
        self.url = url
        self.target = target
        self.expectedBytes = expectedBytes
        self.sha256 = sha256
        self.wifiOnly = wifiOnly ?? (expectedBytes > Self.wifiOnlyThresholdBytes)
    }
}

public enum DeviceDownloadState: String, Codable, Sendable {
    case queued
    case running
    case paused
    case failed
}

public struct DeviceDownloadJob: Codable, Equatable, Sendable, Identifiable {
    public var request: DeviceDownloadRequest
    public var state: DeviceDownloadState
    public var receivedBytes: Int64
    public var totalBytes: Int64
    public var attempts: Int
    public var lastError: String?
    public var resumeData: Data?
    public var createdAt: Date

    public var id: String { request.key }
    public var isActive: Bool { state == .queued || state == .running }
    public var fraction: Double? {
        let total = totalBytes > 0 ? totalBytes : request.expectedBytes
        guard total > 0 else { return nil }
        return min(1, max(0, Double(receivedBytes) / Double(total)))
    }

    public init(request: DeviceDownloadRequest, createdAt: Date = Date()) {
        self.request = request
        self.state = .queued
        self.receivedBytes = 0
        self.totalBytes = request.expectedBytes
        self.attempts = 0
        self.lastError = nil
        self.resumeData = nil
        self.createdAt = createdAt
    }
}

public struct DeviceDownloadJobStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() -> [DeviceDownloadJob] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([DeviceDownloadJob].self, from: data)) ?? []
    }

    public func save(_ jobs: [DeviceDownloadJob]) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(jobs) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

public enum DeviceDownloadPlanner {
    public static let maxConcurrent = 2
    public static let maxAttempts = 3

    public static func enqueue(_ request: DeviceDownloadRequest, into jobs: [DeviceDownloadJob], now: Date = Date()) -> [DeviceDownloadJob] {
        var jobs = jobs
        if let index = jobs.firstIndex(where: { $0.request.key == request.key }) {
            guard !jobs[index].isActive else { return jobs }
            var updated = request
            updated.wifiOnly = jobs[index].request.wifiOnly
            jobs[index].request = updated
            jobs[index].state = .queued
            jobs[index].attempts = 0
            jobs[index].lastError = nil
            return jobs
        }
        jobs.append(DeviceDownloadJob(request: request, createdAt: now))
        return jobs
    }

    public static func jobsToStart(_ jobs: [DeviceDownloadJob]) -> [String] {
        let running = jobs.filter { $0.state == .running }.count
        let free = max(0, maxConcurrent - running)
        return jobs
            .filter { $0.state == .queued }
            .sorted { $0.createdAt < $1.createdAt }
            .prefix(free)
            .map(\.request.key)
    }

    public static func shouldRetry(attempts: Int, error: Error) -> Bool {
        guard attempts < maxAttempts else { return false }
        if error is DeviceDownloadVerificationError { return false }
        if let urlError = error as? URLError {
            return [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost,
                    .cannotFindHost, .dnsLookupFailed, .resourceUnavailable, .secureConnectionFailed]
                .contains(urlError.code)
        }
        return false
    }

    public static func retryDelay(attempts: Int) -> Duration {
        .seconds(15 * (1 << max(0, min(attempts - 1, 4))))
    }

    public static func verify(file: URL, sha256: String?) throws {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? 0
        guard size > 0 else { throw DeviceDownloadVerificationError.empty }
        guard let sha256 else { return }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual.caseInsensitiveCompare(sha256) == .orderedSame else {
            throw DeviceDownloadVerificationError.checksumMismatch
        }
    }
}

public enum DeviceDownloadVerificationError: Error, LocalizedError {
    case empty
    case checksumMismatch
    case invalidContent(String)

    public var errorDescription: String? {
        switch self {
        case .empty: "The downloaded file was empty."
        case .checksumMismatch: "The downloaded file failed its checksum."
        case .invalidContent(let detail): detail
        }
    }
}
