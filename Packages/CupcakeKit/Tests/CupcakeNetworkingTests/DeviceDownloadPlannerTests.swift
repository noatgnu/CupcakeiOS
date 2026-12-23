import CryptoKit
import Foundation
import Testing

@testable import CupcakeNetworking

@Suite("DeviceDownloadPlanner")
struct DeviceDownloadPlannerTests {
    private func request(_ key: String, bytes: Int64 = 0) -> DeviceDownloadRequest {
        DeviceDownloadRequest(key: key, kind: .ontologyBundle, label: key, url: URL(string: "https://example.org/\(key)"), target: key, expectedBytes: bytes)
    }

    @Test("enqueuing the same key twice keeps one job")
    func enqueueIsIdempotent() {
        var jobs = DeviceDownloadPlanner.enqueue(request("a"), into: [])
        jobs = DeviceDownloadPlanner.enqueue(request("a"), into: jobs)
        #expect(jobs.count == 1)
    }

    @Test("a failed job queued again starts fresh but keeps the user's wifi choice")
    func requeueFailed() {
        var jobs = DeviceDownloadPlanner.enqueue(request("a", bytes: 500_000_000), into: [])
        jobs[0].state = .failed
        jobs[0].attempts = 3
        jobs[0].request.wifiOnly = false
        jobs = DeviceDownloadPlanner.enqueue(request("a", bytes: 500_000_000), into: jobs)
        #expect(jobs[0].state == .queued)
        #expect(jobs[0].attempts == 0)
        #expect(jobs[0].request.wifiOnly == false)
    }

    @Test("at most two run at once, oldest first")
    func concurrencyCap() {
        let start = Date(timeIntervalSince1970: 0)
        var jobs: [DeviceDownloadJob] = []
        for (index, key) in ["c", "a", "b", "d"].enumerated() {
            jobs = DeviceDownloadPlanner.enqueue(request(key), into: jobs, now: start.addingTimeInterval(Double(index)))
        }
        #expect(DeviceDownloadPlanner.jobsToStart(jobs) == ["c", "a"])
        jobs[0].state = .running
        #expect(DeviceDownloadPlanner.jobsToStart(jobs) == ["a"])
        jobs[1].state = .paused
        #expect(DeviceDownloadPlanner.jobsToStart(jobs) == ["b"])
    }

    @Test("transport errors retry up to three attempts and bad files never retry")
    func retryPolicy() {
        #expect(DeviceDownloadPlanner.shouldRetry(attempts: 1, error: URLError(.networkConnectionLost)))
        #expect(DeviceDownloadPlanner.shouldRetry(attempts: 2, error: URLError(.timedOut)))
        #expect(!DeviceDownloadPlanner.shouldRetry(attempts: 3, error: URLError(.timedOut)))
        #expect(!DeviceDownloadPlanner.shouldRetry(attempts: 1, error: URLError(.badServerResponse)))
        #expect(!DeviceDownloadPlanner.shouldRetry(attempts: 1, error: DeviceDownloadVerificationError.checksumMismatch))
    }

    @Test("large downloads default to wifi only")
    func wifiOnlyDefault() {
        #expect(!request("small", bytes: 50_000_000).wifiOnly)
        #expect(request("big", bytes: 600_000_000).wifiOnly)
    }

    @Test("checksums are verified")
    func checksum() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let payload = Data((0..<10_000).map { UInt8($0 % 251) })
        try payload.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let sha = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        try DeviceDownloadPlanner.verify(file: file, sha256: sha)
        #expect(throws: DeviceDownloadVerificationError.self) {
            try DeviceDownloadPlanner.verify(file: file, sha256: String(repeating: "0", count: 64))
        }
    }

    @Test("jobs survive a save and load, including resume data")
    func persistence() {
        let store = DeviceDownloadJobStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/jobs.json"))
        var job = DeviceDownloadJob(request: request("a", bytes: 1_000))
        job.state = .paused
        job.resumeData = Data([1, 2, 3])
        job.receivedBytes = 400
        store.save([job])
        let loaded = store.load()
        #expect(loaded == [job])
        #expect(loaded.first?.fraction == 0.4)
    }
}
