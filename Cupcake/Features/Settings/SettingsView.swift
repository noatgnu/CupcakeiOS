import SwiftUI

struct SettingsView: View {
    private enum Section: Hashable {
        case appearance, accessibility, account, deviceTokens, connection, backup, protocolsIOAccount, metadata, offlineOntologyData, ontologyBrowser, vocabularyBrowser, transcription, help
    }

    @Environment(AppSession.self) private var appSession
    @State private var selectedSection: Section?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissWindow) private var dismissWindow

    #if os(macOS)
    private let helpManualURL = URL(string: "https://noatgnu.github.io/cupcake-manual/cupcake-macos/latest/index.html")!
    #else
    private let helpManualURL = URL(string: "https://noatgnu.github.io/cupcake-manual/cupcake-ios/latest/index.html")!
    #endif

    private func close() {
        if PlatformWindowPreference.prefersSeparateWindow {
            dismissWindow()
        } else {
            dismiss()
        }
    }

    #if os(macOS)
    private var closeToolbarItem: some ToolbarContent { ToolbarItemGroup {} }
    #else
    @ToolbarContentBuilder
    private var closeToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done", action: close)
                .accessibilityIdentifier("doneButton")
        }
    }
    #endif

    @ViewBuilder
    private func sidebarRow(_ title: String, systemImage: String) -> some View {
        #if os(macOS)
        Label(title, systemImage: systemImage)
        #else
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
        }
        #endif
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedSection) {
                sidebarRow("Appearance", systemImage: "circle.lefthalf.filled")
                    .tag(Section.appearance)
                    .accessibilityIdentifier("settingsSidebarItem_appearance")
                sidebarRow("Accessibility", systemImage: "accessibility")
                    .tag(Section.accessibility)
                    .accessibilityIdentifier("settingsSidebarItem_accessibility")
                if appSession.isAuthenticated {
                    sidebarRow("Account", systemImage: "person.crop.circle")
                        .tag(Section.account)
                        .accessibilityIdentifier("settingsSidebarItem_account")
                    sidebarRow("API Tokens", systemImage: "key")
                        .tag(Section.deviceTokens)
                        .accessibilityIdentifier("settingsSidebarItem_deviceTokens")
                    sidebarRow("Connection", systemImage: "wifi.slash")
                        .tag(Section.connection)
                        .accessibilityIdentifier("settingsSidebarItem_connection")
                    sidebarRow("protocols.io", systemImage: "link")
                        .tag(Section.protocolsIOAccount)
                        .accessibilityIdentifier("settingsSidebarItem_protocolsIOAccount")
                }
                sidebarRow("Backup & Restore", systemImage: "lock.doc")
                    .tag(Section.backup)
                    .accessibilityIdentifier("settingsSidebarItem_backup")
                sidebarRow("Metadata", systemImage: "tablecells")
                    .tag(Section.metadata)
                    .accessibilityIdentifier("settingsSidebarItem_metadata")
                sidebarRow("Offline Ontology Data", systemImage: "arrow.down.circle")
                    .tag(Section.offlineOntologyData)
                    .accessibilityIdentifier("settingsSidebarItem_offlineOntologyData")
                sidebarRow("Ontology Browser", systemImage: "magnifyingglass")
                    .tag(Section.ontologyBrowser)
                    .accessibilityIdentifier("settingsSidebarItem_ontologyBrowser")
                if appSession.isAuthenticated {
                    sidebarRow("Vocabularies", systemImage: "character.book.closed")
                        .tag(Section.vocabularyBrowser)
                        .accessibilityIdentifier("settingsSidebarItem_vocabularyBrowser")
                }
                sidebarRow("Transcription", systemImage: "waveform")
                    .tag(Section.transcription)
                    .accessibilityIdentifier("settingsSidebarItem_transcription")
                sidebarRow("Help", systemImage: "questionmark.circle")
                    .tag(Section.help)
                    .accessibilityIdentifier("settingsSidebarItem_help")
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #else
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
            .accessibilityLabel(Text("Settings sections"))
            #endif
            .accessibilityIdentifier("settingsSidebarList")
            .navigationTitle("Settings")
            #if os(macOS)
            .toolbar(removing: .title)
            #endif
            .toolbar { closeToolbarItem }
        } detail: {
            NavigationStack {
                switch selectedSection {
                case .appearance:
                    AppearanceSettingsView()
                case .accessibility:
                    AccessibilitySettingsView()
                case .account:
                    AccountSettingsView()
                case .deviceTokens:
                    DeviceTokensView()
                case .connection:
                    ConnectionSettingsView()
                case .backup:
                    BackupSettingsView()
                case .protocolsIOAccount:
                    ProtocolsIOAccountSettingsView()
                case .metadata:
                    MetadataSettingsView()
                case .offlineOntologyData:
                    OfflineOntologyDataView()
                case .ontologyBrowser:
                    OntologyBrowserView()
                case .vocabularyBrowser:
                    VocabularyBrowserView()
                case .transcription:
                    TranscriptionSettingsView()
                case .help:
                    HelpSettingsView(helpManualURL: helpManualURL, onStartedTutorial: close)
                case nil:
                    ExplorerList(
                        isEmpty: true,
                        emptyTitle: "No Section Selected",
                        emptySystemImage: "gearshape",
                        emptyMessage: "Select a settings section to see its options.",
                        accessibilityLabel: "Settings section details"
                    ) { EmptyView() }
                }
            }
            .navigationTitle("Settings")
            #if os(macOS)
            .toolbar(removing: .title)
            #endif
            .toolbar { closeToolbarItem }
        }
        .navigationSplitViewStyle(.balanced)
        .tutorialOverlayHost(showsCompletionDialog: false)
    }
}
