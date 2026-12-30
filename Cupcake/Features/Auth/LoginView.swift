import CupcakeModels
import CupcakeNetworking
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct LoginView: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.benchOntologyStore) private var ontologyStore
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    @State private var serverURLString = "https://cupcake.proteo.info/api/v1/"
    @State private var username = ""
    @State private var password = ""
    @State private var isPasswordVisible = false
    @State private var isSigningIn = false
    @State private var errorMessage: String?
    @State private var signInHint: String?
    @State private var instancePendingRemoval: KnownInstance?
    @State private var instancePendingWindowChoice: KnownInstance?
    @State private var restoredPendingRemoval: RestoredNotebookSummary?
    @State private var restoredPendingWindowChoice: RestoredNotebookSummary?
    @State private var isShowingRestoreSheet = false
    @State private var isShowingTutorialSheet = false
    @State private var isShowingLocalSDRFBrowser = false
    @State private var isShowingSignInWindowChoice = false
    @State private var isShowingORCIDWindowChoice = false
    @State private var isShowingContinueOfflineWindowChoice = false

    private var sortedKnownInstances: [KnownInstance] {
        appSession.knownInstances.sorted {
            ($0.lastSignedInAt ?? .distantPast) > ($1.lastSignedInAt ?? .distantPast)
        }
    }

    var body: some View {
        Form {
            if !sortedKnownInstances.isEmpty {
                Section("Known Instances") {
                    ForEach(sortedKnownInstances) { instance in
                        Button {
                            #if os(macOS)
                            if NamespaceRegistry.shared.hasOtherOpenMainWindows {
                                instancePendingWindowChoice = instance
                            } else {
                                appSession.switchToInstance(instance)
                            }
                            #else
                            appSession.switchToInstance(instance)
                            #endif
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(instance.label)
                                HStack(spacing: 4) {
                                    if let lastUsername = instance.lastUsername {
                                        Text(lastUsername)
                                    }
                                    Text(instance.baseURLString)
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("knownInstanceRow_\(instance.label)")
                        .contextMenu {
                            Button("Forget This Instance", role: .destructive) {
                                instancePendingRemoval = instance
                            }
                        }
                        .swipeActions {
                            Button("Forget", role: .destructive) {
                                instancePendingRemoval = instance
                            }
                        }
                    }
                }
            }
            if !appSession.restoredNotebooks.isEmpty {
                Section("Restored Offline Notebooks") {
                    ForEach(appSession.restoredNotebooks) { notebook in
                        Button {
                            #if os(macOS)
                            if NamespaceRegistry.shared.hasOtherOpenMainWindows {
                                restoredPendingWindowChoice = notebook
                            } else {
                                appSession.switchToRestoredNotebook(notebook)
                            }
                            #else
                            appSession.switchToRestoredNotebook(notebook)
                            #endif
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(notebook.label)
                                HStack(spacing: 4) {
                                    Text("Offline Backup Copy")
                                    if let host = notebook.sourceBaseURL.flatMap(URL.init(string:))?.host {
                                        Text("| \(host)")
                                    }
                                    Text("| \(notebook.restoredAt.formatted(date: .abbreviated, time: .omitted))")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("restoredNotebookRow_\(notebook.label)")
                        .contextMenu {
                            Button("Delete Restored Copy", role: .destructive) {
                                restoredPendingRemoval = notebook
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                restoredPendingRemoval = notebook
                            }
                        }
                    }
                }
            }
            Section {
                TextField("Server URL", text: $serverURLString)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("serverURLField")
            } header: {
                Text("Server")
                    #if os(iOS)
                    .foregroundStyle(Color(uiColor: .label))
                    #endif
            }
            Section {
                TextField("Username", text: $username)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("usernameField")
                HStack {
                    Group {
                        if isPasswordVisible {
                            TextField("Password", text: $password)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Password", text: $password)
                        }
                    }
                    .accessibilityIdentifier("passwordField")
                    Button {
                        isPasswordVisible.toggle()
                    } label: {
                        Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                            #if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
                            #endif
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(isPasswordVisible ? "Hide Password" : "Show Password")
                    .accessibilityIdentifier("togglePasswordVisibilityButton")
                    .help(isPasswordVisible ? "Hide Password" : "Show Password")
                }
            } header: {
                Text("Account")
                    #if os(iOS)
                    .foregroundStyle(Color(uiColor: .label))
                    #endif
            } footer: {
                if let signInHint {
                    Text(signInHint)
                        .accessibilityIdentifier("signInHint")
                }
            }
            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            Section {
                Button {
                    #if os(macOS)
                    if NamespaceRegistry.shared.hasOtherOpenMainWindows {
                        isShowingSignInWindowChoice = true
                    } else {
                        signIn()
                    }
                    #else
                    signIn()
                    #endif
                } label: {
                    if isSigningIn {
                        ProgressView()
                    } else {
                        Text("Sign In")
                    }
                }
                .disabled(isSigningIn || serverURLString.isEmpty || username.isEmpty || password.isEmpty)
                .accessibilityIdentifier("signInButton")
                #if os(macOS)
                .confirmationDialog("Open This Instance", isPresented: $isShowingSignInWindowChoice) {
                    Button("Open Here") { signIn() }
                    Button("Open in New Window") { openSignInInNewWindow() }
                    Button("Cancel", role: .cancel) {}
                }
                #endif
            }
            Section {
                Button {
                    #if os(macOS)
                    if NamespaceRegistry.shared.hasOtherOpenMainWindows {
                        isShowingORCIDWindowChoice = true
                    } else {
                        signInWithORCID()
                    }
                    #else
                    signInWithORCID()
                    #endif
                } label: {
                    if isSigningIn {
                        ProgressView()
                    } else {
                        Text("Sign in with ORCID")
                    }
                }
                .disabled(isSigningIn || serverURLString.isEmpty)
                .accessibilityIdentifier("signInWithOrcidButton")
                #if os(macOS)
                .confirmationDialog("Open This Instance", isPresented: $isShowingORCIDWindowChoice) {
                    Button("Open Here") { signInWithORCID() }
                    Button("Open in New Window") { openORCIDInNewWindow() }
                    Button("Cancel", role: .cancel) {}
                }
                #endif
            }
            Section {
                Button("Continue Offline") {
                    #if os(macOS)
                    if NamespaceRegistry.shared.hasOtherOpenMainWindows {
                        isShowingContinueOfflineWindowChoice = true
                    } else {
                        appSession.continueOffline()
                        appSession.checkForOntologyPreloadPrompt()
                    }
                    #else
                    appSession.continueOffline()
                    appSession.checkForOntologyPreloadPrompt()
                    #endif
                }
                .disabled(isSigningIn)
                .accessibilityIdentifier("continueOfflineButton")
                #if os(macOS)
                .confirmationDialog("Open Offline Notebook", isPresented: $isShowingContinueOfflineWindowChoice) {
                    Button("Open Here") {
                        appSession.continueOffline()
                        appSession.checkForOntologyPreloadPrompt()
                    }
                    Button("Open in New Window") { openContinueOfflineInNewWindow() }
                    Button("Cancel", role: .cancel) {}
                }
                #endif
                Button("SDRF Metadata Editor") {
                    #if os(macOS)
                    openWindow(id: "local-sdrf-browser")
                    #else
                    isShowingLocalSDRFBrowser = true
                    #endif
                }
                .disabled(isSigningIn)
                .accessibilityIdentifier("openLocalSdrfEditorButton")
                Button("Restore from Backup…") {
                    isShowingRestoreSheet = true
                }
                .disabled(isSigningIn)
                .accessibilityIdentifier("restoreFromBackupLoginButton")
                Button("Tutorial") {
                    isShowingTutorialSheet = true
                }
                .disabled(isSigningIn)
                .accessibilityIdentifier("loginTutorialButton")
            } footer: {
                Text("Use Cupcake as a personal, local-only lab notebook with no server, edit standalone SDRF files offline, or restore an encrypted .cupcakebackup file.")
                    #if os(iOS)
                    .foregroundStyle(Color(uiColor: .label))
                    #endif
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Cupcake")
        .onChange(of: appSession.signInPrefill, initial: true) { _, prefill in
            guard prefill != nil, let prefill = appSession.consumeSignInPrefill() else { return }
            serverURLString = prefill.serverURLString
            username = prefill.username
            password = ""
            errorMessage = nil
            signInHint = prefill.username.isEmpty
                ? "Sign in to open this notebook."
                : "Sign in as \(prefill.username) to open this notebook."
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 320)
        #endif
        .alert(
            "Forget \(instancePendingRemoval?.label ?? "this instance")?",
            isPresented: Binding(
                get: { instancePendingRemoval != nil },
                set: { if !$0 { instancePendingRemoval = nil } }
            ),
            presenting: instancePendingRemoval
        ) { instance in
            Button("Cancel", role: .cancel) {}
            Button("Forget", role: .destructive) {
                appSession.removeInstance(instance)
            }
        } message: { instance in
            if appSession.hasUnsyncedOutboxEntries(for: instance) {
                Text("This instance has unsynced changes that haven't uploaded yet. Forgetting it deletes its local data and sign-in permanently.")
            } else {
                Text("This deletes its local data and sign-in permanently. You'll need to sign in again to use it.")
            }
        }
        #if os(macOS)
        .confirmationDialog(
            "Open \(instancePendingWindowChoice?.label ?? "")",
            isPresented: Binding(
                get: { instancePendingWindowChoice != nil },
                set: { if !$0 { instancePendingWindowChoice = nil } }
            ),
            presenting: instancePendingWindowChoice
        ) { instance in
            Button("Open Here") { appSession.switchToInstance(instance) }
            Button("Open in New Window") { openKnownInstanceInNewWindow(instance) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Open \(restoredPendingWindowChoice?.label ?? "")",
            isPresented: Binding(
                get: { restoredPendingWindowChoice != nil },
                set: { if !$0 { restoredPendingWindowChoice = nil } }
            ),
            presenting: restoredPendingWindowChoice
        ) { notebook in
            Button("Open Here") { appSession.switchToRestoredNotebook(notebook) }
            Button("Open in New Window") { openRestoredNotebookInNewWindow(notebook) }
            Button("Cancel", role: .cancel) {}
        }
        #endif
        .alert(
            "Delete \(restoredPendingRemoval?.label ?? "Restored Notebook")?",
            isPresented: Binding(
                get: { restoredPendingRemoval != nil },
                set: { if !$0 { restoredPendingRemoval = nil } }
            ),
            presenting: restoredPendingRemoval
        ) { notebook in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                appSession.removeRestoredNotebook(notebook)
            }
        } message: { _ in
            Text("This deletes the restored offline copy and its local attachments from this device. Your .cupcakebackup file is untouched.")
        }
        .sheet(isPresented: $isShowingRestoreSheet) {
            RestoreBackupSheet()
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $isShowingLocalSDRFBrowser) {
            if let ontologyStore {
                LocalSDRFBrowserView(ontologyStore: ontologyStore, showCloseButton: true)
            }
        }
        #endif
        .sheet(isPresented: $isShowingTutorialSheet) {
            NavigationStack {
                TutorialListView(onStartedTutorial: {
                    isShowingTutorialSheet = false
                })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { isShowingTutorialSheet = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 420)
            #endif
        }
    }

    #if os(macOS)
    private func openKnownInstanceInNewWindow(_ instance: KnownInstance) {
        NamespaceRegistry.shared.enqueuePendingLaunchAction(.knownInstance(instance))
        openWindow(id: "main")
    }

    private func openRestoredNotebookInNewWindow(_ notebook: RestoredNotebookSummary) {
        NamespaceRegistry.shared.enqueuePendingLaunchAction(.restoredNotebook(notebook))
        openWindow(id: "main")
    }

    private func openSignInInNewWindow() {
        NamespaceRegistry.shared.enqueuePendingLaunchAction(.signIn(serverURLString: serverURLString, username: username, password: password))
        openWindow(id: "main")
    }

    private func openORCIDInNewWindow() {
        NamespaceRegistry.shared.enqueuePendingLaunchAction(.signInWithORCID(serverURLString: serverURLString))
        openWindow(id: "main")
    }

    private func openContinueOfflineInNewWindow() {
        NamespaceRegistry.shared.enqueuePendingLaunchAction(.continueOffline)
        openWindow(id: "main")
    }
    #endif

    private func signIn() {
        errorMessage = nil
        isSigningIn = true
        Task {
            defer { isSigningIn = false }
            do {
                try await appSession.signIn(serverURLString: serverURLString, username: username, password: password)
                await appSession.checkForLocalRecordsToImport()
                appSession.checkForOntologyPreloadPrompt()
            } catch {
                errorMessage = "Sign in failed: \(error.userFacingMessage)"
            }
        }
    }

    private func signInWithORCID() {
        errorMessage = nil
        isSigningIn = true
        Task {
            defer { isSigningIn = false }
            do {
                try await appSession.signInWithORCID(serverURLString: serverURLString)
                await appSession.checkForLocalRecordsToImport()
                appSession.checkForOntologyPreloadPrompt()
            } catch {
                errorMessage = "ORCID sign in failed: \(error.userFacingMessage)"
            }
        }
    }
}
