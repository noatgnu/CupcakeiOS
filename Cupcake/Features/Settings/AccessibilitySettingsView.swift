import SwiftUI
#if os(iOS)
import UIKit
#endif

struct AccessibilitySettingsView: View {
    @AppStorage(ReadingComfortKeys.protocolLineSpacing) private var lineSpacingRaw = ProtocolLineSpacing.normal.rawValue
    @AppStorage(ReadingComfortKeys.useAtkinsonHyperlegible) private var useAtkinsonFont = false
    @AppStorage(BenchInputKeys.largerTapTargets) private var largerTapTargets = false

    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.legibilityWeight) private var legibilityWeight

    private var lineSpacing: Binding<ProtocolLineSpacing> {
        Binding(
            get: { ProtocolLineSpacing(rawValue: lineSpacingRaw) ?? .normal },
            set: { lineSpacingRaw = $0.rawValue }
        )
    }

    private var activeSystemSettingsSummary: String {
        var active: [String] = []
        if colorSchemeContrast == .increased { active.append("Increase Contrast") }
        if differentiateWithoutColor { active.append("Differentiate Without Color") }
        if reduceMotion { active.append("Reduce Motion") }
        if legibilityWeight == .bold { active.append("Bold Text") }
        if active.isEmpty {
            return "None currently enabled. Dynamic Type, Bold Text, Increase Contrast, Differentiate Without Color, and Reduce Motion are followed automatically from system settings."
        }
        return "Active from system settings: \(active.joined(separator: ", "))."
    }

    private var samplePreviewHTML: String {
        "Add <span style=\"background-color:#cfe2ff;color:#052c65;font-weight:600;\">&nbsp;50&nbsp;</span> <span style=\"background-color:#fff3cd;color:#664d03;font-weight:600;\">&nbsp;µL&nbsp;</span> of <span style=\"background-color:#cff4fc;color:#055160;font-weight:600;\">&nbsp;1 M Tris-HCl (pH 7.5)&nbsp;</span>, mix gently by inversion, and incubate on ice for 15 minutes."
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
                Picker("Protocol Line Spacing", selection: lineSpacing) {
                    ForEach(ProtocolLineSpacing.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("protocolLineSpacingPicker")

                Toggle(isOn: $useAtkinsonFont) {
                    Text("Atkinson Hyperlegible Font")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("atkinsonHyperlegibleToggle")
            } header: {
                sectionCaption("Reading Comfort")
            } footer: {
                sectionCaption("Adjusts line spacing and enables Atkinson Hyperlegible (SIL OFL) for protocol instructions.")
            }

            Section {
                Toggle(isOn: $largerTapTargets) {
                    Text("Larger Tap Targets")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("largerTapTargetsToggle")

                NavigationLink {
                    BenchInputSettingsView()
                } label: {
                    Text("External Controllers & Shortcuts")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("benchInputSettingsLink")
            } header: {
                sectionCaption("Motor & Touch")
            } footer: {
                sectionCaption("Enlarges touch targets and configures external controllers, F13–F24 keys, and T/C shortcuts.")
            }

            Section {
                HTMLText(html: samplePreviewHTML)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("readingComfortPreviewText")
            } header: {
                sectionCaption("Preview")
            }

            Section {
                Text(activeSystemSettingsSummary)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("systemAccessibilitySummary")
            } header: {
                sectionCaption("System Accessibility Settings")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Accessibility")
        .tutorialScreen("accessibilitySettings")
    }
}
