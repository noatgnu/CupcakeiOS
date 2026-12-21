import SwiftUI

struct SettingsView: View {
    private enum Section: Hashable {
        case appearance, account, deviceTokens, connection, backup, protocolsIOAccount, metadata, offlineOntologyData, ontologyBrowser, vocabularyBrowser, transcription, help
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

    var body: some View {
        NavigationSplitView {
            SelectableExplorerList(
                selection: $selectedSection,
                isEmpty: false,
                emptyTitle: "",
                emptySystemImage: "",
                emptyMessage: "",
                accessibilityLabel: "Settings sections"
            ) {
                Label("Appearance", systemImage: "circle.lefthalf.filled")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.appearance)
                    .accessibilityIdentifier("settingsSidebarItem_appearance")
                if appSession.isAuthenticated {
                    Label("Account", systemImage: "person.crop.circle")
                        .fixedSize(horizontal: false, vertical: true)
                        .tag(Section.account)
                        .accessibilityIdentifier("settingsSidebarItem_account")
                    Label("API Tokens", systemImage: "key")
                        .fixedSize(horizontal: false, vertical: true)
                        .tag(Section.deviceTokens)
                        .accessibilityIdentifier("settingsSidebarItem_deviceTokens")
                    Label("Connection", systemImage: "wifi.slash")
                        .fixedSize(horizontal: false, vertical: true)
                        .tag(Section.connection)
                        .accessibilityIdentifier("settingsSidebarItem_connection")
                    Label("protocols.io", systemImage: "link")
                        .fixedSize(horizontal: false, vertical: true)
                        .tag(Section.protocolsIOAccount)
                        .accessibilityIdentifier("settingsSidebarItem_protocolsIOAccount")
                }
                Label("Backup & Restore", systemImage: "lock.doc")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.backup)
                    .accessibilityIdentifier("settingsSidebarItem_backup")
                Label("Metadata", systemImage: "tablecells")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.metadata)
                    .accessibilityIdentifier("settingsSidebarItem_metadata")
                Label("Offline Ontology Data", systemImage: "arrow.down.circle")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.offlineOntologyData)
                    .accessibilityIdentifier("settingsSidebarItem_offlineOntologyData")
                Label("Ontology Browser", systemImage: "magnifyingglass")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.ontologyBrowser)
                    .accessibilityIdentifier("settingsSidebarItem_ontologyBrowser")
                if appSession.isAuthenticated {
                    Label("Vocabularies", systemImage: "character.book.closed")
                        .fixedSize(horizontal: false, vertical: true)
                        .tag(Section.vocabularyBrowser)
                        .accessibilityIdentifier("settingsSidebarItem_vocabularyBrowser")
                }
                Label("Transcription", systemImage: "waveform")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.transcription)
                    .accessibilityIdentifier("settingsSidebarItem_transcription")
                Label("Help", systemImage: "questionmark.circle")
                    .fixedSize(horizontal: false, vertical: true)
                    .tag(Section.help)
                    .accessibilityIdentifier("settingsSidebarItem_help")
            }
            .accessibilityIdentifier("settingsSidebarList")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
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
