import CupcakeNetworking
import CupcakeTranscription
import Foundation
import Observation

@Observable
@MainActor
final class DeviceDownloadQueue {
    static let shared = DeviceDownloadQueue()
    static let sessionIdentifier = "info.proteo.cupcake.downloads"

    private(set) var jobs: [DeviceDownloadJob] = []
    private(set) var installing: Set<String> = []

    @ObservationIgnored var ontologyInstaller: (@MainActor (String, URL) async throws -> Void)?
    @ObservationIgnored var backgroundEventsCompletion: (() -> Void)?
    @ObservationIgnored private let store: DeviceDownloadJobStore
    @ObservationIgnored private let delegate = DeviceDownloadSessionDelegate()
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var modelTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var retryNotBefore: [String: Date] = [:]
    @ObservationIgnored private var lastProgressSave = Date.distantPast
    @ObservationIgnored private var activated = false
    @ObservationIgnored private var completionWaiters: [String: [CheckedContinuation<Bool, Never>]] = [:]

    nonisolated static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DeviceDownloads", isDirectory: true)
    }

    nonisolated static func stagedFile(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return directory.appendingPathComponent("\(safe).download")
    }

    private init() {
        store = DeviceDownloadJobStore(fileURL: Self.directory.appendingPathComponent("jobs.json"))
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-reset-state") {
            try? FileManager.default.removeItem(at: Self.directory)
        }
        jobs = store.load()
    }

    func job(_ key: String) -> DeviceDownloadJob? {
        jobs.first { $0.request.key == key }
    }

    func activate() {
        guard !activated else { return }
        activated = true
        delegate.owner = self
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        self.session = session
        Task {
            let liveKeys = Set(await session.allTasks.compactMap(\.taskDescription))
            for index in jobs.indices where jobs[index].state == .running && !liveKeys.contains(jobs[index].request.key) {
                jobs[index].state = .queued
            }
            save()
            pump()
        }
    }

    func enqueue(_ request: DeviceDownloadRequest) {
        activate()
        let isNew = job(request.key) == nil
        jobs = DeviceDownloadPlanner.enqueue(request, into: jobs)
        if isNew, ProcessInfo.processInfo.arguments.contains("--ui-testing-hold-downloads"), let index = index(of: request.key) {
            jobs[index].state = .paused
        }
        save()
        pump()
    }

    func waitUntilFinished(_ key: String) async -> Bool {
        guard job(key)?.isActive == true else { return job(key) == nil }
        return await withCheckedContinuation { continuation in
            completionWaiters[key, default: []].append(continuation)
        }
    }

    func pause(_ key: String) {
        guard let index = index(of: key), jobs[index].isActive else { return }
        jobs[index].state = .paused
        save()
        if let task = modelTasks.removeValue(forKey: key) {
            task.cancel()
            return
        }
        Task {
            guard let task = await urlTask(for: key) as? URLSessionDownloadTask else { return }
            let data = await task.cancelByProducingResumeData()
            if let index = self.index(of: key) {
                jobs[index].resumeData = data
                save()
            }
        }
    }

    func resume(_ key: String) {
        guard let index = index(of: key), jobs[index].state == .paused || jobs[index].state == .failed else { return }
        jobs[index].state = .queued
        if jobs[index].lastError != nil { jobs[index].attempts = 0 }
        jobs[index].lastError = nil
        save()
        pump()
    }

    func retry(_ key: String) {
        resume(key)
    }

    func cancel(_ key: String) {
        modelTasks.removeValue(forKey: key)?.cancel()
        jobs.removeAll { $0.request.key == key }
        save()
        try? FileManager.default.removeItem(at: Self.stagedFile(for: key))
        Task { await urlTask(for: key)?.cancel() }
        finish(key, succeeded: false)
        pump()
    }

    func setWifiOnly(_ key: String, _ wifiOnly: Bool) {
        guard let index = index(of: key) else { return }
        jobs[index].request.wifiOnly = wifiOnly
        save()
    }

    private func index(of key: String) -> Int? {
        jobs.firstIndex { $0.request.key == key }
    }

    private func save() {
        store.save(jobs)
    }

    private func urlTask(for key: String) async -> URLSessionTask? {
        await session?.allTasks.first { $0.taskDescription == key }
    }

    private func pump() {
        let now = Date()
        let eligible = jobs.filter { (retryNotBefore[$0.request.key] ?? .distantPast) <= now }
        let running = jobs.filter { $0.state == .running }
        for key in DeviceDownloadPlanner.jobsToStart(running + eligible.filter { $0.state != .running }) {
            start(key)
        }
    }

    private func start(_ key: String) {
        guard let index = index(of: key) else { return }
        jobs[index].state = .running
        jobs[index].attempts += 1
        jobs[index].lastError = nil
        save()
        let request = jobs[index].request
        if request.kind == .whisperModel {
            startModelDownload(request)
            return
        }
        guard let session, let url = request.url else {
            fail(key, error: DeviceDownloadVerificationError.invalidContent("This download has no address."), resumeData: nil)
            return
        }
        let task: URLSessionDownloadTask
        if let resumeData = jobs[index].resumeData {
            task = session.downloadTask(withResumeData: resumeData)
            jobs[index].resumeData = nil
        } else {
            var urlRequest = URLRequest(url: url)
            urlRequest.allowsExpensiveNetworkAccess = !request.wifiOnly
            urlRequest.allowsConstrainedNetworkAccess = !request.wifiOnly
            task = session.downloadTask(with: urlRequest)
        }
        task.taskDescription = key
        task.resume()
    }

    private func startModelDownload(_ request: DeviceDownloadRequest) {
        let key = request.key
        modelTasks[key] = Task { [weak self] in
            do {
                try await WhisperModelStore.download(variant: request.target, useBackgroundSession: true) { fraction in
                    Task { @MainActor in self?.progress(key, received: Int64(fraction * Double(request.expectedBytes)), total: request.expectedBytes) }
                }
                try Task.checkCancellation()
                await MainActor.run { self?.modelTasks[key] = nil; self?.complete(key) }
            } catch {
                await MainActor.run {
                    self?.modelTasks[key] = nil
                    guard let self, self.job(key)?.state == .running else { return }
                    self.fail(key, error: error, resumeData: nil)
                }
            }
        }
    }

    fileprivate func progress(_ key: String, received: Int64, total: Int64) {
        guard let index = index(of: key), jobs[index].state == .running else { return }
        jobs[index].receivedBytes = received
        if total > 0 { jobs[index].totalBytes = total }
        if Date().timeIntervalSince(lastProgressSave) > 2 {
            lastProgressSave = Date()
            save()
        }
    }

    fileprivate func downloaded(_ key: String, file: URL) {
        guard let index = index(of: key) else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        let request = jobs[index].request
        installing.insert(key)
        Task {
            defer { installing.remove(key) }
            do {
                try DeviceDownloadPlanner.verify(file: file, sha256: request.sha256)
                try await install(request, file: file)
                try? FileManager.default.removeItem(at: file)
                complete(key)
            } catch {
                try? FileManager.default.removeItem(at: file)
                fail(key, error: error, resumeData: nil)
            }
        }
    }

    private func install(_ request: DeviceDownloadRequest, file: URL) async throws {
        switch request.kind {
        case .whisperModel:
            return
        case .wakeWordModel:
            try await Task.detached { try BenchWakeWordModelStore.install(archive: file) }.value
        case .ontologyBundle:
            for _ in 0..<40 where ontologyInstaller == nil {
                try await Task.sleep(for: .milliseconds(250))
            }
            guard let ontologyInstaller else {
                throw DeviceDownloadVerificationError.invalidContent("Reference data can't be installed right now.")
            }
            try await ontologyInstaller(request.target, file)
        }
    }

    private func complete(_ key: String) {
        jobs.removeAll { $0.request.key == key }
        retryNotBefore[key] = nil
        save()
        finish(key, succeeded: true)
        pump()
    }

    fileprivate func fail(_ key: String, error: Error, resumeData: Data?) {
        guard let index = index(of: key) else { return }
        if jobs[index].state == .paused {
            if let resumeData { jobs[index].resumeData = resumeData }
            save()
            return
        }
        jobs[index].resumeData = resumeData
        if DeviceDownloadPlanner.shouldRetry(attempts: jobs[index].attempts, error: error) {
            jobs[index].state = .queued
            let delay = DeviceDownloadPlanner.retryDelay(attempts: jobs[index].attempts)
            retryNotBefore[key] = Date().addingTimeInterval(TimeInterval(delay.components.seconds))
            save()
            Task {
                try? await Task.sleep(for: delay)
                pump()
            }
        } else {
            jobs[index].state = .failed
            jobs[index].lastError = error.localizedDescription
            save()
            finish(key, succeeded: false)
            pump()
        }
    }

    private func finish(_ key: String, succeeded: Bool) {
        completionWaiters.removeValue(forKey: key)?.forEach { $0.resume(returning: succeeded) }
    }

    fileprivate func backgroundEventsFinished() {
        backgroundEventsCompletion?()
        backgroundEventsCompletion = nil
    }
}

final class DeviceDownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    weak var owner: DeviceDownloadQueue?

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let key = downloadTask.taskDescription else { return }
        Task { @MainActor in owner?.progress(key, received: totalBytesWritten, total: totalBytesExpectedToWrite) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            Task { @MainActor in owner?.fail(key, error: URLError(.badServerResponse), resumeData: nil) }
            return
        }
        let staged = DeviceDownloadQueue.stagedFile(for: key)
        do {
            try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.moveItem(at: location, to: staged)
            Task { @MainActor in owner?.downloaded(key, file: staged) }
        } catch {
            Task { @MainActor in owner?.fail(key, error: error, resumeData: nil) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = task.taskDescription else { return }
        let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        if (error as? URLError)?.code == .cancelled, resumeData == nil { return }
        Task { @MainActor in owner?.fail(key, error: error, resumeData: resumeData) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in owner?.backgroundEventsFinished() }
    }
}

enum DeviceDownloadRequests {
    static let wakeWordKey = "wakeword:default"

    static func whisperKey(_ variant: String) -> String { "whisper:\(variant)" }
    static func ontologyKey(_ typeKey: String) -> String { "ontology:\(typeKey)" }

    static func whisper(_ variant: String) -> DeviceDownloadRequest {
        DeviceDownloadRequest(
            key: whisperKey(variant),
            kind: .whisperModel,
            label: "Whisper \(variant)",
            url: nil,
            target: variant,
            expectedBytes: approximateWhisperBytes(variant)
        )
    }

    static var wakeWord: DeviceDownloadRequest {
        DeviceDownloadRequest(
            key: wakeWordKey,
            kind: .wakeWordModel,
            label: "Wake-word model",
            url: BenchWakeWordModelStore.modelArchiveURL,
            target: BenchWakeWordModelStore.modelID,
            expectedBytes: 15_700_000
        )
    }

    static func ontology(typeKey: String, label: String, url: URL, compressedBytes: Int64) -> DeviceDownloadRequest {
        DeviceDownloadRequest(
            key: ontologyKey(typeKey),
            kind: .ontologyBundle,
            label: label,
            url: url,
            target: typeKey,
            expectedBytes: compressedBytes,
            wifiOnly: false
        )
    }

    static func approximateWhisperBytes(_ variant: String) -> Int64 {
        let name = variant.lowercased()
        let megabytes: Int64
        if name.contains("tiny") {
            megabytes = 75
        } else if name.contains("base") {
            megabytes = 145
        } else if name.contains("small") {
            megabytes = 480
        } else if name.contains("medium") {
            megabytes = 1_500
        } else if name.contains("turbo") {
            megabytes = 1_600
        } else if name.contains("large") {
            megabytes = 3_000
        } else {
            megabytes = 500
        }
        return megabytes * 1_000_000
    }
}
