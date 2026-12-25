import CupcakeWatchShared
import Foundation
import SwiftUI
import WidgetKit

struct CupcakeBenchWidgetEntry: TimelineEntry {
    let date: Date
    let summary: WatchBenchWidgetSummary?
}

struct CupcakeBenchWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CupcakeBenchWidgetEntry {
        CupcakeBenchWidgetEntry(
            date: Date(),
            summary: WatchBenchWidgetSummary(
                sessionClientID: UUID(),
                sessionName: "Rab10 Prep, Batch 12",
                stepNumber: 2,
                totalSteps: 2,
                sectionTitle: "Overnight culture",
                timerRunning: true,
                timerEndEpochMs: Int64((Date().timeIntervalSince1970 + 14400) * 1000),
                timerRemainingSeconds: 14400,
                timerPresetSeconds: 14400,
                pendingActionCount: 0
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (CupcakeBenchWidgetEntry) -> Void) {
        let now = Date()
        completion(CupcakeBenchWidgetEntry(date: now, summary: loadSummary(at: now) ?? placeholder(in: context).summary))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CupcakeBenchWidgetEntry>) -> Void) {
        let now = Date()
        let summary = loadSummary(at: now)
        var entries = [CupcakeBenchWidgetEntry(date: now, summary: summary)]

        if let summary, summary.timerRunning, let endMs = summary.timerEndEpochMs {
            let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
            if endDate > now {
                let completedSummary = WatchBenchWidgetSummary(
                    sessionClientID: summary.sessionClientID,
                    sessionName: summary.sessionName,
                    stepNumber: summary.stepNumber,
                    totalSteps: summary.totalSteps,
                    sectionTitle: summary.sectionTitle,
                    timerRunning: false,
                    timerEndEpochMs: nil,
                    timerRemainingSeconds: 0,
                    timerPresetSeconds: summary.timerPresetSeconds,
                    pendingActionCount: summary.pendingActionCount
                )
                entries.append(CupcakeBenchWidgetEntry(date: endDate, summary: completedSummary))
                completion(Timeline(entries: entries, policy: .after(endDate.addingTimeInterval(60))))
                return
            }
        }

        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(900))))
    }

    private func loadSummary(at now: Date) -> WatchBenchWidgetSummary? {
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: WatchBenchWireKeys.appGroupIdentifier
        ) else {
            return nil
        }
        let dir = base.appendingPathComponent("CupcakeWatch", isDirectory: true)
        let snapURL = dir.appendingPathComponent("snapshot.json")
        guard let snapData = try? Data(contentsOf: snapURL),
              let snapshot = try? WatchBenchCodec.decodeSnapshot(from: snapData) else {
            return nil
        }
        let queueURL = dir.appendingPathComponent("pending_actions.json")
        let queuedCount: Int = {
            guard let data = try? Data(contentsOf: queueURL),
                  let actions = try? JSONDecoder().decode([WatchBenchAction].self, from: data) else {
                return 0
            }
            return actions.count
        }()
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        return WatchBenchReconciler.widgetSummary(
            from: snapshot,
            at: nowMs,
            pendingActionCount: queuedCount
        )
    }
}

struct CupcakeBenchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CupcakeBenchWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                rectangularView
            case .accessoryCircular:
                circularView
            case .accessoryCorner:
                cornerView
            case .accessoryInline:
                inlineView
            default:
                rectangularView
            }
        }
        .widgetURL(entry.summary?.deepLinkURL)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private var rectangularView: some View {
        if let summary = entry.summary {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "flask.fill")
                        .font(.caption2)
                    Text(summary.sessionName)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.tint)

                Text("Step \(summary.stepNumber)/\(summary.totalSteps) · \(summary.sectionTitle)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if summary.timerRunning, let endMs = summary.timerEndEpochMs {
                        let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
                        Text(timerInterval: entry.date...max(entry.date, endDate), countsDown: true)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.green)
                    } else if let remaining = summary.timerRemainingSeconds {
                        Text(formatDuration(remaining))
                            .font(.headline.monospacedDigit())
                    } else {
                        Text("Ready")
                            .font(.caption.weight(.medium))
                    }
                    Spacer(minLength: 0)
                    if summary.pendingActionCount > 0 {
                        Label("\(summary.pendingActionCount)", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Label("Cupcake", systemImage: "flask.fill")
                    .font(.caption.weight(.semibold))
                Text("Pin or open a session on iPhone")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private var circularView: some View {
        if let summary = entry.summary {
            if let preset = summary.timerPresetSeconds, preset > 0, let remaining = summary.timerRemainingSeconds {
                let progress = min(max(Double(remaining) / Double(preset), 0.0), 1.0)
                Gauge(value: progress) {
                    Image(systemName: "timer")
                } currentValueLabel: {
                    if summary.timerRunning, let endMs = summary.timerEndEpochMs {
                        let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
                        Text(timerInterval: entry.date...max(entry.date, endDate), countsDown: true)
                            .font(.caption2.monospacedDigit())
                            .minimumScaleFactor(0.6)
                    } else {
                        Text(formatDuration(remaining))
                            .font(.caption2.monospacedDigit())
                            .minimumScaleFactor(0.6)
                    }
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                let progress = min(max(Double(summary.stepNumber) / Double(max(1, summary.totalSteps)), 0.0), 1.0)
                Gauge(value: progress) {
                    Image(systemName: "flask.fill")
                } currentValueLabel: {
                    Text("\(summary.stepNumber)/\(summary.totalSteps)")
                        .font(.caption2.weight(.semibold))
                }
                .gaugeStyle(.accessoryCircular)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "flask.fill")
                    .font(.title3)
            }
        }
    }

    @ViewBuilder
    private var cornerView: some View {
        if let summary = entry.summary {
            Group {
                if summary.timerRunning, let endMs = summary.timerEndEpochMs {
                    let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
                    Text(timerInterval: entry.date...max(entry.date, endDate), countsDown: true)
                        .font(.headline.monospacedDigit())
                } else {
                    Text("\(summary.stepNumber)/\(summary.totalSteps)")
                        .font(.headline)
                }
            }
            .widgetLabel {
                Text(summary.sessionName)
            }
        } else {
            Image(systemName: "flask.fill")
                .widgetLabel {
                    Text("Cupcake")
                }
        }
    }

    @ViewBuilder
    private var inlineView: some View {
        if let summary = entry.summary {
            if summary.timerRunning, let endMs = summary.timerEndEpochMs {
                let endDate = Date(timeIntervalSince1970: Double(endMs) / 1000.0)
                HStack(spacing: 4) {
                    Text("Step \(summary.stepNumber)/\(summary.totalSteps)")
                    Text(timerInterval: entry.date...max(entry.date, endDate), countsDown: true)
                }
            } else if let remaining = summary.timerRemainingSeconds {
                Text("Step \(summary.stepNumber)/\(summary.totalSteps) · \(formatDuration(remaining))")
            } else {
                Text("Cupcake · Step \(summary.stepNumber)/\(summary.totalSteps)")
            }
        } else {
            Text("Cupcake Bench")
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hrs = clamped / 3600
        let mins = (clamped % 3600) / 60
        let secs = clamped % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

@main
struct CupcakeWatchBenchWidget: Widget {
    let kind: String = WatchBenchWireKeys.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CupcakeBenchWidgetProvider()) { entry in
            CupcakeBenchWidgetView(entry: entry)
        }
        .configurationDisplayName("Bench Step & Timer")
        .description("View your active Cupcake protocol step and live preset timer from the watch face or Smart Stack.")
        .supportedFamilies([
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryCorner,
            .accessoryInline,
        ])
    }
}
