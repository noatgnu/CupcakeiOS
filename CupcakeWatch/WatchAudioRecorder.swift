import AVFoundation
import Foundation
import WatchKit

@MainActor
@Observable
final class WatchAudioRecorder {
    private(set) var isRecording = false
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var lastError: String?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var currentFileURL: URL?
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var tickerTask: Task<Void, Never>?

    func startRecording(actionID: UUID) {
        lastError = nil
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)
        } catch {
            lastError = "Audio session error: \(error.localizedDescription)"
            return
        }

        let dir = Self.pendingAudioDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent("\(actionID.uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        do {
            let rec = try AVAudioRecorder(url: fileURL, settings: settings)
            rec.prepareToRecord()
            guard rec.record() else {
                lastError = "Could not start recording."
                return
            }
            recorder = rec
            currentFileURL = fileURL
            startedAt = Date()
            elapsedSeconds = 0
            isRecording = true
            WatchTimerNotifier.playHaptic(.start)
            tickerTask?.cancel()
            tickerTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, self.isRecording, let startedAt = self.startedAt else { break }
                    self.elapsedSeconds = Date().timeIntervalSince(startedAt)
                }
            }
        } catch {
            lastError = "Recorder failed: \(error.localizedDescription)"
        }
    }

    func stopRecording() -> (url: URL, durationSeconds: Double)? {
        tickerTask?.cancel()
        tickerTask = nil
        let duration = max(1.0, elapsedSeconds)
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false)
        WatchTimerNotifier.playHaptic(.stop)
        guard let url = currentFileURL, FileManager.default.fileExists(atPath: url.path) else {
            currentFileURL = nil
            return nil
        }
        currentFileURL = nil
        return (url, duration)
    }

    func cancelRecording() {
        tickerTask?.cancel()
        tickerTask = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        if let url = currentFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        currentFileURL = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    static func pendingAudioDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("CupcakeWatch/PendingAudio", isDirectory: true)
    }
}
