
import CupcakeModels
import CupcakeNetworking
import CupcakeOntology
import SwiftData
import SwiftUI

struct RootNavigationView: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.openWindow) private var openWindow
    @Environment(\.namespaceID) private var namespaceID
    let ontologyStore: ModelContainer

    @Environment(ReferenceDataPreload.self) private var referenceDataPreload
    @State private var ontologyPreloadErrorMessage: String?
    @State private var isShowingOntologyPreloadError = false

    private enum Tab: CaseIterable {
        case protocols, sessions, jobs, inventory

        var label: String {
            switch self {
            case .protocols: "Protocols"
            case .sessions: "Sessions"
            case .jobs: "Jobs"
            case .inventory: "Inventory"
            }
        }

        var systemImage: String {
            switch self {
            case .protocols: "list.bullet.clipboard"
            case .sessions: "clock"
            case .jobs: "list.clipboard"
            case .inventory: "shippingbox"
            }
        }
    }

    @State private var selectedTab: Tab = .protocols
    @State private var isShowingSettings = false

    var body: some View {
        Group {
            if appSession.canUseApp {
                ZStack {
                    switch selectedTab {
                    case .protocols:
                        ProtocolListView()
                    case .sessions:
                        SessionListView()
                    case .jobs:
                        JobListView(ontologyStore: ontologyStore)
                    case .inventory:
                        InventoryView(ontologyStore: ontologyStore)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        if referenceDataPreload.isRunning {
                            ReferenceDataPreloadProgressView(preload: referenceDataPreload)
                                .frame(maxWidth: 320)
                                .padding(12)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                .padding(.horizontal, 12)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        if !appSession.isShowingPushedDetail {
                            floatingTabSelector
                                .padding(.bottom, 16)
                        }
                    }
                }
                .overlay(alignment: .top) {
                    if let progress = appSession.syncProgress {
                        SyncProgressBanner(progress: progress)
                            .padding(.top, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.default, value: appSession.syncProgress)
                .animation(.default, value: referenceDataPreload.isRunning)
                .task {
                    try? await appSession.syncAll()
                }
                #if !os(macOS)
                .sheet(isPresented: $isShowingSettings) {
                    SettingsView()
                        .modelContainer(ontologyStore)
                }
                #endif
            } else {
                NavigationStack {
                    LoginView()
                }
            }
        }
        .environment(\.benchOntologyStore, ontologyStore)
        .alert(
            "Import Local Notebook?",
            isPresented: Binding(
                get: { appSession.pendingLocalImportCount != nil },
                set: { if !$0 { appSession.dismissLocalImportPrompt() } }
            )
        ) {
            Button("Not Now", role: .cancel) { appSession.dismissLocalImportPrompt() }
            Button("Import") {
                Task { await appSession.importLocalNotebook() }
            }
            .accessibilityIdentifier("importLocalNotebookButton")
        } message: {
            Text("You have \(appSession.pendingLocalImportCount ?? 0) item(s) created while offline. Import them to this server now?")
        }
        .alert(
            "Preload Reference Data?",
            isPresented: Binding(
                get: { appSession.isShowingOntologyPreloadPrompt },
                set: { if !$0 { appSession.dismissOntologyPreloadPrompt() } }
            )
        ) {
            Button("Not Now", role: .cancel) { appSession.dismissOntologyPreloadPrompt() }
            Button("Preload Now") {
                appSession.dismissOntologyPreloadPrompt()
                Task { await preloadOntologyData() }
            }
            .accessibilityIdentifier("preloadOntologyDataButton")
        } message: {
            Text("Cupcake can download species, tissue, disease, and other reference data now so it's available offline later. This works best over Wi-Fi. You can also do this anytime from Settings.")
        }
        .alert("Couldn't preload reference data", isPresented: $isShowingOntologyPreloadError) {
            Button("OK") {}
        } message: {
            Text(ontologyPreloadErrorMessage ?? "")
        }
        .onChange(of: appSession.pendingDeepLink) { _, newValue in
            if newValue != nil {
                selectedTab = .sessions
            }
        }
        .onChange(of: appSession.pendingInventoryDeepLink) { _, newValue in
            if newValue != nil {
                selectedTab = .inventory
            }
        }
    }

    private func preloadOntologyData() async {
        do {
            let failedTableNames = try await referenceDataPreload.run()
            if !failedTableNames.isEmpty {
                ontologyPreloadErrorMessage = "Couldn't preload: \(failedTableNames.joined(separator: ", "))"
                isShowingOntologyPreloadError = true
            }
        } catch {
            ontologyPreloadErrorMessage = error.userFacingMessage
            isShowingOntologyPreloadError = true
        }
    }

    private var floatingTabSelector: some View {
        HStack(spacing: 10) {
            ForEach(Tab.allCases, id: \.self) { tab in
                capsuleButton(systemImage: tab.systemImage, label: tab.label, accessibilityIdentifier: "tab_\(tab.label)", isSelected: selectedTab == tab) {
                    selectedTab = tab
                }
            }
            #if !os(macOS)
            Divider()
                .frame(height: 24)
            capsuleButton(systemImage: "gearshape", label: "Settings", accessibilityIdentifier: "settingsButton", isSelected: false) {
                if PlatformWindowPreference.prefersSeparateWindow {
                    PlatformWindowPreference.openOrFocusWindow(id: "settings", namespaceID: namespaceID, using: openWindow)
                } else {
                    isShowingSettings = true
                }
            }
            if appSession.isAuthenticated {
                Menu {
                    Button("Switch Instance…") {
                        appSession.leaveActiveInstance()
                    }
                    .accessibilityIdentifier("switchInstanceButton")
                    Button("Sign Out", role: .destructive) {
                        Task { await appSession.signOut() }
                    }
                    .accessibilityIdentifier("signOutButton")
                } label: {
                    capsuleIcon(systemImage: "person.crop.circle", isSelected: false)
                }
                .accessibilityIdentifier("accountMenu")
                .help("Account")
            }
            #endif
        }
    }

    private func capsuleButton(systemImage: String, label: String, accessibilityIdentifier: String? = nil, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            capsuleIcon(systemImage: systemImage, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(accessibilityIdentifier ?? label)
    }

    private func capsuleIcon(systemImage: String, isSelected: Bool) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .medium))
            .frame(width: 44, height: 44)
            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            .background(
                Circle().fill(isSelected ? Color.accentColor.opacity(0.15) : .clear)
            )
            .background(
                Circle().fill(.regularMaterial)
            )
            .overlay(
                Circle().strokeBorder(.separator, lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }
}
