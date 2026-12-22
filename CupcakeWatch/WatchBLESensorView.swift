import CupcakeWatchShared
import SwiftUI
import WatchKit

struct WatchBLESensorSheet: View {
    let bleController: WatchBLEController
    let stepNumber: Int
    let onLogNote: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmationMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if bleController.connectionState.isConnected {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                                Text(bleController.stateSummary)
                                    .font(.caption.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if let primary = bleController.latestReadings.first {
                                HStack(spacing: 4) {
                                    Text(primary.formattedValue)
                                        .font(.title3.monospacedDigit().weight(.bold))
                                        .foregroundStyle(primary.isStable ? .green : .orange)
                                    if !primary.isStable {
                                        Text("Unstable")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                if bleController.latestReadings.count > 1 {
                                    Text(bleController.latestReadings.dropFirst().map(\.formattedValue).joined(separator: " · "))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.green.opacity(0.85))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } else {
                                Text("Waiting for reading…")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            if let confirmationMessage {
                                Label(confirmationMessage, systemImage: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }

                            if let err = bleController.lastError {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.vertical, 2)

                        if !bleController.latestReadings.isEmpty {
                            Button {
                                let note = BenchBLESessionFormatter.formatSnapshotNote(readings: bleController.latestReadings)
                                guard !note.isEmpty else { return }
                                onLogNote(note)
                                confirmationMessage = "Logged to Step \(stepNumber)"
                                WatchTimerNotifier.playHaptic(.success)
                            } label: {
                                Label("Log Reading", systemImage: "plus.circle.fill")
                            }
                            .tint(.green)
                        }

                        if bleController.isRecording {
                            Button {
                                let logged = bleController.stopRecording()
                                let device = bleController.connectionState.connectedDeviceName ?? "BLE Lab Sensor"
                                let note = BenchBLESessionFormatter.formatContinuousLogNote(deviceName: device, readings: logged)
                                if !note.isEmpty {
                                    onLogNote(note)
                                    confirmationMessage = "Stream saved (\(logged.count))"
                                    WatchTimerNotifier.playHaptic(.success)
                                }
                            } label: {
                                Label("Stop Stream (\(bleController.recordedLog.count))", systemImage: "stop.circle.fill")
                            }
                            .tint(.red)
                        } else {
                            Button {
                                bleController.startRecording()
                                WatchTimerNotifier.playHaptic(.start)
                            } label: {
                                Label("Record Stream", systemImage: "waveform.path.ecg")
                            }
                        }

                        if bleController.supportsPollCommand {
                            Button {
                                bleController.sendPollCommand()
                                WatchTimerNotifier.playHaptic(.click)
                            } label: {
                                Label("Poll Sensor", systemImage: "arrow.clockwise")
                            }
                        }

                        Button(role: .destructive) {
                            bleController.disconnect()
                            WatchTimerNotifier.playHaptic(.stop)
                        } label: {
                            Label("Disconnect", systemImage: "xmark.circle")
                        }
                    }
                } else {
                    Section("Scan") {
                        HStack(spacing: 6) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .foregroundStyle(.secondary)
                            Text(bleController.stateSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let err = bleController.lastError {
                            Text(err)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }

                        Button {
                            if bleController.isScanning {
                                bleController.stopScan()
                            } else {
                                bleController.startScan()
                            }
                        } label: {
                            Label(
                                bleController.isScanning ? "Stop Scan" : "Scan BLE Sensors",
                                systemImage: bleController.isScanning ? "stop.fill" : "magnifyingglass"
                            )
                        }
                        .tint(bleController.isScanning ? .orange : .blue)

                        Toggle(
                            "Show All BLE",
                            isOn: Binding(
                                get: { bleController.showAllDevices },
                                set: { bleController.toggleShowAllDevices($0) }
                            )
                        )
                        .font(.caption)
                    }

                    if !bleController.discoveredDevices.isEmpty {
                        Section("Nearby Sensors") {
                            ForEach(bleController.discoveredDevices) { device in
                                Button {
                                    bleController.connect(deviceID: device.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.name)
                                            .font(.footnote.weight(.semibold))
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text("\(device.profileHint ?? "BLE Device") · \(device.rssi) dBm")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Simulated Sensor") {
                    Button {
                        bleController.simulateGenericBalance()
                        confirmationMessage = nil
                    } label: {
                        Label("Balance (1.2485 g)", systemImage: "scalemass")
                    }

                    Button {
                        bleController.simulateGenericPHMeter()
                        confirmationMessage = nil
                    } label: {
                        Label("pH Meter (7.42)", systemImage: "drop.degreesign")
                    }

                    Button {
                        bleController.simulateGenericThermometer()
                        confirmationMessage = nil
                    } label: {
                        Label("Thermometer (37.0 °C)", systemImage: "thermometer.medium")
                    }
                }
            }
            .navigationTitle("BLE Sensor")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct WatchLiveBLEBanner: View {
    let bleController: WatchBLEController
    let onLog: () -> Void
    let onOpenSheet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.caption2)
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text(bleController.connectionState.connectedDeviceName ?? "BLE Sensor")
                    .font(.caption2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Open", action: onOpenSheet)
                    .font(.caption2)
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
            }
            if let primary = bleController.latestReadings.first {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(primary.formattedValue)
                            .font(.footnote.monospacedDigit().weight(.bold))
                            .foregroundStyle(.green)
                        Spacer()
                        Button("Log", action: onLog)
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(primary.formattedValue)
                            .font(.footnote.monospacedDigit().weight(.bold))
                            .foregroundStyle(.green)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Log", action: onLog)
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                    }
                }
            } else {
                Text("Waiting for reading…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
    }
}
