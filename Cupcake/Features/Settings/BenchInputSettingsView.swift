import SwiftUI
#if os(iOS)
import UIKit
#endif

struct BenchInputSettingsView: View {
    @AppStorage(BenchInputKeys.configData) private var configData = Data()
    @Environment(\.colorScheme) private var colorScheme

    private var config: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: configData)
    }

    private func updateConfig(_ mutate: (inout BenchInputConfiguration) -> Void) {
        var next = config
        mutate(&next)
        configData = next.encodedData()
    }

    @ViewBuilder
    private func sectionCaption(_ text: String) -> some View {
        Text(text)
            .fixedSize(horizontal: false, vertical: true)
            #if os(iOS)
            .foregroundStyle(Color(uiColor: .label))
            #endif
    }

    var body: some View {
        Form {
            Section {
                Toggle(
                    isOn: Binding(
                        get: { config.singleKeyShortcutsEnabled },
                        set: { value in updateConfig { $0.singleKeyShortcutsEnabled = value } }
                    )
                ) {
                    Text("Single-Key Shortcuts (T / C)")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("singleKeyShortcutsToggle")

                NavigationLink {
                    BenchKeyboardShortcutsSettingsView()
                } label: {
                    HStack {
                        Text("Remap T & C Shortcuts")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Text("\(config.timerShortcutDisplay ?? "Off") / \(config.confirmShortcutDisplay ?? "Off")")
                            #if os(iOS)
                            .foregroundStyle(Color(uiColor: .label))
                            #else
                            .foregroundStyle(.secondary)
                            #endif
                    }
                }
                .accessibilityIdentifier("benchKeyboardShortcutsLink")

                NavigationLink {
                    BenchMediaButtonsSettingsView()
                } label: {
                    Text("Media Remote Controls")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("benchMediaButtonsLink")

                NavigationLink {
                    BenchGameControllerSettingsView()
                } label: {
                    Text("Game Controller")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("benchGameControllerLink")

                NavigationLink {
                    BenchRemappableKeysSettingsView()
                } label: {
                    Text("Navigation & Function Keys")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("benchFunctionKeysLink")
            } header: {
                sectionCaption("Controls & Shortcuts")
            }

            Section {
                Button("Reset Controls & Shortcuts to Defaults", role: .destructive) {
                    configData = BenchInputConfiguration.default.encodedData()
                }
                .foregroundStyle(ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: true))
                .accessibilityIdentifier("resetBenchInputDefaultsButton")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("External Controllers")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct BenchKeyboardShortcutsSettingsView: View {
    @AppStorage(BenchInputKeys.configData) private var configData = Data()
    @Environment(\.colorScheme) private var colorScheme
    @State private var conflictMessage: String?

    private var config: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: configData)
    }

    private func applyTimerShortcut(_ candidate: BenchShortcutBinding) {
        var next = config
        if next.setTimerShortcut(candidate) {
            conflictMessage = nil
            configData = next.encodedData()
        } else {
            conflictMessage = "Timer and Confirm cannot use the same shortcut (\(candidate.displayLabel))."
        }
    }

    private func applyConfirmShortcut(_ candidate: BenchShortcutBinding) {
        var next = config
        if next.setConfirmShortcut(candidate) {
            conflictMessage = nil
            configData = next.encodedData()
        } else {
            conflictMessage = "Timer and Confirm cannot use the same shortcut (\(candidate.displayLabel))."
        }
    }

    var body: some View {
        Form {
            if let conflictMessage {
                Section {
                    Label(conflictMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(ReadingComfortColors.alertFill(for: colorScheme, increasedContrast: true))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("shortcutConflictMessage")
                }
            }

            Section("Timer Shortcut") {
                Picker(
                    selection: Binding(
                        get: { config.timerShortcut.normalizedKey },
                        set: { value in
                            applyTimerShortcut(BenchShortcutBinding(key: value, modifier: config.timerShortcut.modifier))
                        }
                    )
                ) {
                    ForEach(BenchShortcutBinding.availableKeys, id: \.self) { key in
                        Text(BenchShortcutBinding.keyOptionLabel(key)).tag(key)
                    }
                } label: {
                    Text("Key")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("timerShortcutKeyPicker")

                Picker(
                    selection: Binding(
                        get: { config.timerShortcut.modifier },
                        set: { value in
                            applyTimerShortcut(BenchShortcutBinding(key: config.timerShortcut.normalizedKey, modifier: value))
                        }
                    )
                ) {
                    ForEach(BenchShortcutModifier.allCases) { modifier in
                        Text(modifier.label).tag(modifier)
                    }
                } label: {
                    Text("Modifier")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(!config.timerShortcut.isEnabled)
                .accessibilityIdentifier("timerShortcutModifierPicker")
            }

            Section("Confirm Shortcut") {
                Picker(
                    selection: Binding(
                        get: { config.confirmShortcut.normalizedKey },
                        set: { value in
                            applyConfirmShortcut(BenchShortcutBinding(key: value, modifier: config.confirmShortcut.modifier))
                        }
                    )
                ) {
                    ForEach(BenchShortcutBinding.availableKeys, id: \.self) { key in
                        Text(BenchShortcutBinding.keyOptionLabel(key)).tag(key)
                    }
                } label: {
                    Text("Key")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("confirmShortcutKeyPicker")

                Picker(
                    selection: Binding(
                        get: { config.confirmShortcut.modifier },
                        set: { value in
                            applyConfirmShortcut(BenchShortcutBinding(key: config.confirmShortcut.normalizedKey, modifier: value))
                        }
                    )
                ) {
                    ForEach(BenchShortcutModifier.allCases) { modifier in
                        Text(modifier.label).tag(modifier)
                    }
                } label: {
                    Text("Modifier")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(!config.confirmShortcut.isEnabled)
                .accessibilityIdentifier("confirmShortcutModifierPicker")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Keyboard Shortcuts")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct BenchMediaButtonsSettingsView: View {
    @AppStorage(BenchInputKeys.configData) private var configData = Data()

    private var config: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: configData)
    }

    private func updateConfig(_ mutate: (inout BenchInputConfiguration) -> Void) {
        var next = config
        mutate(&next)
        configData = next.encodedData()
    }

    var body: some View {
        Form {
            Section {
                ForEach(BenchMediaButton.allCases) { button in
                    Picker(
                        selection: Binding(
                            get: { config.action(for: button) },
                            set: { value in updateConfig { $0.mediaButtonActions[button] = value } }
                        )
                    ) {
                        ForEach(BenchConfigurableAction.allCases) { action in
                            Text(action.label).tag(action)
                        }
                    } label: {
                        Text(button.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("mediaButtonPicker_\(button.rawValue)")
                }
            } footer: {
                Text("Bind media control buttons from Bluetooth remotes, headsets, or external media switches to Bench Mode actions.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Media Remote Controls")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct BenchGameControllerSettingsView: View {
    @AppStorage(BenchInputKeys.configData) private var configData = Data()

    private var config: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: configData)
    }

    private func updateConfig(_ mutate: (inout BenchInputConfiguration) -> Void) {
        var next = config
        mutate(&next)
        configData = next.encodedData()
    }

    var body: some View {
        Form {
            Section {
                ForEach(BenchGameControllerButton.allCases) { button in
                    Picker(
                        selection: Binding(
                            get: { config.action(for: button) },
                            set: { value in updateConfig { $0.gameControllerButtonActions[button] = value } }
                        )
                    ) {
                        ForEach(BenchConfigurableAction.allCases) { action in
                            Text(action.label).tag(action)
                        }
                    } label: {
                        Text(button.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("controllerButtonPicker_\(button.rawValue)")
                }
            } footer: {
                Text("Bind buttons on standard or adaptive game controllers to Bench Mode actions.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Game Controller")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct BenchRemappableKeysSettingsView: View {
    @AppStorage(BenchInputKeys.configData) private var configData = Data()

    private var config: BenchInputConfiguration {
        BenchInputConfiguration.decode(from: configData)
    }

    private func updateConfig(_ mutate: (inout BenchInputConfiguration) -> Void) {
        var next = config
        mutate(&next)
        configData = next.encodedData()
    }

    var body: some View {
        Form {
            Section {
                ForEach(BenchRemappableKey.allCases.filter { !$0.isFunctionKey }) { key in
                    Picker(
                        selection: Binding(
                            get: { config.action(for: key) },
                            set: { value in updateConfig { $0.remappableKeyActions[key] = value } }
                        )
                    ) {
                        ForEach(BenchConfigurableAction.allCases) { action in
                            Text(action.label).tag(action)
                        }
                    } label: {
                        Text(key.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("remappableKeyPicker_\(key.rawValue)")
                }
            } header: {
                Text("Navigation Keys")
            } footer: {
                Text("Page Up, Page Down, and arrow keys are ignored while typing in a text field.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                ForEach(BenchRemappableKey.allCases.filter(\.isFunctionKey)) { key in
                    Picker(
                        selection: Binding(
                            get: { config.action(for: key) },
                            set: { value in updateConfig { $0.remappableKeyActions[key] = value } }
                        )
                    ) {
                        ForEach(BenchConfigurableAction.allCases) { action in
                            Text(action.label).tag(action)
                        }
                    } label: {
                        Text(key.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("functionKeyPicker_\(key.rawValue)")
                }
            } header: {
                Text("Function Keys (F13–F24)")
            } footer: {
                Text("Bind F13 through F24 keys from extra keyboards, macro pads, or programmable HID controllers to Bench Mode actions.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Navigation & Function Keys")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
