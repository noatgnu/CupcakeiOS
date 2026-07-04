import CupcakeTranscription
import SwiftUI

struct BenchBLESensorSheet: View {
    let bleController: BenchBLEController
    let onLogReadings: ([BenchBLEReading]) async -> Void
    let onLogContinuousStream: (String, [BenchBLEReading]) async -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @State private var exportedCSVURL: URL?
    @State private var simulatedStatusMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Connection") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(simulatedStatusMessage ?? bleController.stateSummary)
                                .font(.callout.weight(.medium))
                                .accessibilityIdentifier("bleStatusText")
                            if let error = bleController.lastError {
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        Spacer()
                        if bleController.connectionState.isConnected {
                            Button("Disconnect", role: .destructive) {
                                bleController.disconnect()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("bleDisconnectButton")
                        } else if bleController.isScanning {
                            Button("Stop") {
                                bleController.stopScan()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("bleStopScanButton")
                        } else {
                            Button("Scan") {
                                if appSession.isTutorialNotebook {
                                    simulatedStatusMessage = "Simulated in tutorial"
                                    appSession.reportSimulatedTutorialAction("BLE instrument scan")
                                    return
                                }
                                bleController.startScan()
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("bleStartScanButton")
                        }
                    }

                    if !bleController.connectionState.isConnected {
                        Toggle(
                            "Show all nearby BLE devices",
                            isOn: Binding(
                                get: { bleController.showAllDevices },
                                set: { bleController.toggleShowAllDevices($0) }
                            )
                        )
                        .accessibilityIdentifier("bleShowAllToggle")
                    }
                }

                if bleController.connectionState.isConnected {
                    Section("Live Reading") {
                        if bleController.latestReadings.isEmpty {
                            Text("Waiting for readings from instrument…")
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(bleController.latestReadings) { reading in
                                    HStack(alignment: .firstTextBaseline) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(reading.label)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(reading.formattedValue)
                                                .font(.title2.monospacedDigit().weight(.bold))
                                        }
                                        Spacer()
                                        Text(reading.isStable ? "Stable" : "Unstable")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(
                                                (reading.isStable ? Color.green : Color.orange).opacity(0.16),
                                                in: Capsule()
                                            )
                                            .foregroundStyle(reading.isStable ? .green : .orange)
                                    }
                                }
                            }
                            .padding(.vertical, 4)

                            Button {
                                let snapshot = bleController.latestReadings
                                Task { await onLogReadings(snapshot) }
                            } label: {
                                Label("Log Reading to Step", systemImage: "square.and.arrow.down")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("bleLogSnapshotButton")
                        }

                        if bleController.supportsPollCommand {
                            Button {
                                if appSession.isTutorialNotebook {
                                    simulatedStatusMessage = "Simulated in tutorial"
                                    appSession.reportSimulatedTutorialAction("BLE instrument command")
                                    return
                                }
                                bleController.sendPollCommand()
                            } label: {
                                Label("Request Reading (Serial Poll)", systemImage: "arrow.clockwise")
                            }
                            .accessibilityIdentifier("blePollButton")
                        }
                    }

                    Section("Continuous Stream Logging") {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bleController.isRecording ? "Recording readings…" : "Log time-series stream")
                                    .font(.callout.weight(.medium))
                                Text("\(bleController.recordedLog.count) sample\(bleController.recordedLog.count == 1 ? "" : "s") captured")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if bleController.isRecording {
                                Button("Stop & Save") {
                                    let captured = bleController.stopRecording()
                                    let name = bleController.connectionState.connectedDeviceName ?? "BLE Sensor"
                                    prepareCSVExport(readings: captured)
                                    Task { await onLogContinuousStream(name, captured) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.red)
                                .accessibilityIdentifier("bleStopRecordingButton")
                            } else {
                                Button("Start Log") {
                                    exportedCSVURL = nil
                                    bleController.startRecording()
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("bleStartRecordingButton")
                            }
                        }

                        if let csvURL = exportedCSVURL {
                            ShareLink(item: csvURL) {
                                Label("Export BLE Readings CSV", systemImage: "tablecells")
                            }
                            .accessibilityIdentifier("bleExportCSVButton")
                        }
                    }
                } else {
                    Section("Discovered Instruments") {
                        if bleController.discoveredDevices.isEmpty {
                            Text(
                                bleController.isScanning
                                    ? "Searching for Bluetooth SIG sensors and serial UART BLE adapters…"
                                    : "Tap Scan to discover Bluetooth Low Energy lab instruments."
                            )
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        } else {
                            ForEach(bleController.discoveredDevices) { device in
                                Button {
                                    bleController.connect(deviceID: device.id)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(device.name)
                                                .font(.body.weight(.medium))
                                                .foregroundStyle(.primary)
                                            if let hint = device.profileHint {
                                                Text(hint)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text("\(device.rssi) dBm")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        Text("Supports standard Bluetooth SIG Weight Scale (0x181D), Health Thermometer (0x1809), Environmental Sensing (0x181A), and generic ASCII serial instruments over Nordic UART, HM-10, and Microchip Transparent UART. Proprietary vendor-specific BLE protocols require a serial UART bridge or Display OCR.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Supported Profiles")
                    }
                }
            }
            .navigationTitle("BLE Lab Sensors")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeBLESensorSheetButton")
                }
            }
            .onAppear {
                if !bleController.connectionState.isConnected {
                    bleController.prepareIfNeeded()
                }
            }
            .onDisappear {
                bleController.stopScan()
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 460)
        #endif
    }

    private func prepareCSVExport(readings: [BenchBLEReading]) {
        guard !readings.isEmpty else { return }
        let csv = BenchBLESessionFormatter.exportCSV(readings: readings)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake_ble_readings_\(Int(Date().timeIntervalSince1970)).csv")
        if (try? csv.write(to: url, atomically: true, encoding: .utf8)) != nil {
            exportedCSVURL = url
        }
    }
}
