import CupcakeNetworking
import SwiftUI

struct DeviceDownloadRow: View {
    let job: DeviceDownloadJob
    let queue: DeviceDownloadQueue

    private var statusText: String {
        switch job.state {
        case .running:
            if queue.installing.contains(job.id) { return "Installing…" }
            if let fraction = job.fraction {
                return "Downloading, \(fraction.formatted(.percent.precision(.fractionLength(0))))"
            }
            return "Downloading…"
        case .queued:
            return job.request.wifiOnly ? "Waiting for Wi-Fi or a free slot" : "Waiting"
        case .paused:
            return "Paused"
        case .failed:
            return "Failed"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.request.label)
                        .fontWeight(.semibold)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("deviceDownloadStatus_\(job.id)")
                }
                Spacer()
                actions
            }
            if job.state == .running || job.state == .paused {
                ProgressView(value: job.fraction ?? 0)
            }
            if job.state == .failed, let error = job.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            Toggle("Only on Wi-Fi", isOn: Binding(
                get: { job.request.wifiOnly },
                set: { queue.setWifiOnly(job.id, $0) }
            ))
            .font(.caption)
            .accessibilityIdentifier("deviceDownloadWifiOnly_\(job.id)")
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 12) {
            switch job.state {
            case .queued, .running:
                Button {
                    queue.pause(job.id)
                } label: {
                    Label("Pause", systemImage: "pause.circle")
                }
                .accessibilityIdentifier("pauseDeviceDownload_\(job.id)")
            case .paused:
                Button {
                    queue.resume(job.id)
                } label: {
                    Label("Resume", systemImage: "play.circle")
                }
                .accessibilityIdentifier("resumeDeviceDownload_\(job.id)")
            case .failed:
                Button {
                    queue.retry(job.id)
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise.circle")
                }
                .accessibilityIdentifier("retryDeviceDownload_\(job.id)")
            }
            Button(role: .destructive) {
                queue.cancel(job.id)
            } label: {
                Label("Cancel", systemImage: "xmark.circle")
            }
            .accessibilityIdentifier("cancelDeviceDownload_\(job.id)")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .disabled(queue.installing.contains(job.id))
    }
}

struct DeviceDownloadInlineStatus: View {
    let job: DeviceDownloadJob

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            ProgressView(value: job.fraction ?? 0)
                .frame(width: 80)
            switch job.state {
            case .paused:
                Text("Paused")
            case .queued:
                Text("Waiting")
            case .running, .failed:
                EmptyView()
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

struct DeviceDownloadsView: View {
    @State private var queue = DeviceDownloadQueue.shared

    var body: some View {
        List {
            if queue.jobs.isEmpty {
                Text("Nothing is downloading.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(queue.jobs) { job in
                    DeviceDownloadRow(job: job, queue: queue)
                }
            }
        }
        .navigationTitle("Downloads on This Device")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

struct DeviceDownloadsLinkSection: View {
    @State private var queue = DeviceDownloadQueue.shared

    var body: some View {
        #if os(iOS)
        if !queue.jobs.isEmpty {
            Section {
                NavigationLink {
                    DeviceDownloadsView()
                } label: {
                    LabeledContent("Downloads on This Device", value: queue.jobs.count.formatted())
                }
                .accessibilityIdentifier("deviceDownloadsLink")
            }
        }
        #endif
    }
}
