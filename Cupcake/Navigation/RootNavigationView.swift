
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

        var tutorialAnchorID: String {
            switch self {
            case .protocols: "tab.protocols"
            case .sessions: "tab.sessions"
            case .jobs: "tab.jobs"
            case .inventory: "tab.inventory"
            }
        }
    }

    @State private var selectedTab: Tab = .protocols
    @State private var isShowingSettings = false
    @State private var isShowingNotifications = false
    @State private var isShowingTutorialExitConfirm = false
    @State private var isShowingTutorialResetConfirm = false
    @State private var tutorialErrorMessage: String?
    @State private var bottomInsetHeight: CGFloat = 0

    var body: some View {
        Group {
            if appSession.canUseApp {
                #if os(iOS)
                VStack(spacing: 0) {
                    if hasTopBanner {
                        topBannerStack
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    tabContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomInsetContent
                }
                .animation(.default, value: appSession.syncProgress)
                .animation(.default, value: referenceDataPreload.isRunning)
                .tutorialOverlayHost(showsCompletionDialog: true) {
                    isShowingTutorialExitConfirm = true
                }
                .task {
                    try? await appSession.syncAll()
                }
                .sheet(isPresented: $isShowingSettings) {
                    SettingsView()
                        .modelContainer(ontologyStore)
                }
                .sheet(isPresented: $isShowingNotifications) {
                    NavigationStack {
                        SystemNotificationsView()
                    }
                }
                #else
                tabContent
                    .environment(\.explorerBottomInset, bottomInsetHeight)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomInsetContent
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomInsetHeight = $0 }
                    }
                    .environment(
                        \.explorerTopBanner,
                        hasTopBanner ? AnyView(topBannerStack.padding(.horizontal, 12).padding(.vertical, 6)) : nil
                    )
                    .animation(.default, value: appSession.syncProgress)
                    .animation(.default, value: referenceDataPreload.isRunning)
                    .tutorialOverlayHost(showsCompletionDialog: true) {
                        isShowingTutorialExitConfirm = true
                    }
                    .task {
                        try? await appSession.syncAll()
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
        .alert("Leave the tutorial?", isPresented: $isShowingTutorialExitConfirm) {
            Button("Stay", role: .cancel) {}
            Button("Leave") {
                Task { await appSession.tutorialEngine.exitPartWay(appSession: appSession) }
            }
            .accessibilityIdentifier("confirmExitTutorialButton")
        } message: {
            Text("Your progress is kept.")
        }
        .alert("Reset the tutorial?", isPresented: $isShowingTutorialResetConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                Task {
                    do {
                        try await appSession.tutorialEngine.resetAll(appSession: appSession)
                    } catch {
                        tutorialErrorMessage = error.localizedDescription
                    }
                }
            }
            .accessibilityIdentifier("confirmResetTutorialButton")
        } message: {
            Text("This deletes everything you changed in the tutorial notebook and clears tutorial progress. Your own data is not affected.")
        }
        .alert(
            "Tutorial Error",
            isPresented: Binding(
                get: { tutorialErrorMessage != nil },
                set: { if !$0 { tutorialErrorMessage = nil } }
            )
        ) {
            Button("OK") { tutorialErrorMessage = nil }
        } message: {
            Text(tutorialErrorMessage ?? "")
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

    private var hasTopBanner: Bool {
        appSession.syncProgress != nil
            || appSession.activeRestoredNotebook != nil
            || appSession.isTutorialNotebook
            || appSession.simulatedTutorialNotice != nil
    }

    private var tabContent: some View {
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
    }

    private var bottomInsetContent: some View {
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

    private var topBannerStack: some View {
        VStack(spacing: 6) {
            if let progress = appSession.syncProgress {
                SyncProgressBanner(progress: progress)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let restored = appSession.activeRestoredNotebook {
                restoredOfflineBanner(restored)
            }
            if appSession.isTutorialNotebook {
                tutorialNotebookBanner
            }
            if let simulatedNotice = appSession.simulatedTutorialNotice {
                Text(simulatedNotice)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
                    .accessibilityIdentifier("simulatedTutorialNoticeBanner")
            }
        }
    }

    private var floatingTabSelector: some View {
        HStack(spacing: 10) {
            ForEach(Tab.allCases, id: \.self) { tab in
                capsuleButton(systemImage: tab.systemImage, label: tab.label, accessibilityIdentifier: "tab_\(tab.label)", isSelected: selectedTab == tab) {
                    selectedTab = tab
                }
                .tutorialAnchor(tab.tutorialAnchorID, setAccessibilityIdentifier: false)
            }
            if appSession.isAuthenticated, let unreadCount = appSession.unreadSystemNotificationCount {
                Divider()
                    .frame(height: 24)
                notificationsButton(unreadCount: unreadCount)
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

    private var tutorialNotebookBanner: some View {
        #if os(iOS)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "graduationcap.fill")
                    .font(.caption)
                    .accessibilityHidden(true)
                Text("Tutorial notebook: changes here are not saved to your data")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button {
                    isShowingTutorialResetConfirm = true
                } label: {
                    Text("Reset Tutorial")
                        .font(.caption.weight(.semibold))
                        .fixedSize()
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("tutorialBannerResetButton")
                Button {
                    isShowingTutorialExitConfirm = true
                } label: {
                    Text("Exit")
                        .font(.caption.weight(.semibold))
                        .fixedSize()
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("tutorialBannerExitButton")
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bannerSurfaceColor, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tutorialNotebookBanner")
        #else
        HStack(spacing: 8) {
            Image(systemName: "graduationcap.fill")
                .font(.caption)
                .accessibilityHidden(true)
            Text("Tutorial notebook: changes here are not saved to your data")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Button {
                isShowingTutorialResetConfirm = true
            } label: {
                Text("Reset Tutorial")
                    .font(.caption.weight(.semibold))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("tutorialBannerResetButton")
            Button {
                isShowingTutorialExitConfirm = true
            } label: {
                Text("Exit")
                    .font(.caption.weight(.semibold))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("tutorialBannerExitButton")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(bannerSurfaceColor, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tutorialNotebookBanner")
        #endif
    }

    private var bannerSurfaceColor: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    private func restoredOfflineBanner(_ restored: RestoredNotebookSummary) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.doc")
                .font(.caption)
            Text("Restored Offline: \(restored.label)")
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if restored.pausedOperationCount > 0 {
                Text("(\(restored.pausedOperationCount) paused)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Button("Leave") {
                appSession.leaveActiveInstance()
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityIdentifier("restoredOfflineBanner")
    }

    private func notificationsButton(unreadCount: Int) -> some View {
        Button {
            if PlatformWindowPreference.prefersSeparateWindow {
                PlatformWindowPreference.openOrFocusWindow(id: "system-notifications", namespaceID: namespaceID, using: openWindow)
            } else {
                isShowingNotifications = true
            }
        } label: {
            capsuleIcon(systemImage: "bell", isSelected: false)
                .overlay(alignment: .topTrailing) {
                    if unreadCount > 0 {
                        Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(.red))
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
        .help("Notifications")
        .accessibilityLabel(unreadCount > 0 ? "Notifications, \(unreadCount) unread" : "Notifications")
        .accessibilityIdentifier("notificationsButton")
    }

    private func capsuleButton(systemImage: String, label: String, accessibilityIdentifier: String? = nil, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            capsuleIcon(systemImage: systemImage, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityIdentifier ?? label)
    }

    private func capsuleIcon(systemImage: String, isSelected: Bool) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.medium))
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
