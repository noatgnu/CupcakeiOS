import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct ProtocolsIOAccountSettingsView: View {
    @Environment(AppSession.self) private var appSession

    @State private var status: ProtocolsIOAccountStatusDTO?
    @State private var isLoading = true
    @State private var accessToken = ""
    @State private var isConnecting = false
    @State private var isDisconnecting = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    var body: some View {
        Form {
            if isLoading {
                ProgressView()
            } else if status?.connected == true {
                connectedSection
            } else {
                connectSection
            }
        }
        .navigationTitle("protocols.io")
        .alert("Something went wrong", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            await reload()
        }
    }

    @ViewBuilder
    private var connectedSection: some View {
        Section("Connected Account") {
            if let name = status?.name, !name.isEmpty {
                LabeledContent("Name", value: name)
            }
            if let username = status?.username {
                LabeledContent("Username", value: username)
            }
            if let lastUsedAt = status?.lastUsedAt {
                LabeledContent("Last Used", value: lastUsedAt)
            }
        }
        Section {
            Button(role: .destructive) {
                Task { await disconnect() }
            } label: {
                if isDisconnecting {
                    ProgressView()
                } else {
                    Text("Disconnect")
                }
            }
            .disabled(isDisconnecting)
            .accessibilityIdentifier("disconnectProtocolsIOAccountButton")
        }
    }

    @ViewBuilder
    private var connectSection: some View {
        Section {
            Text("Connect your protocols.io account to import protocols, export Cupcake protocols and sessions, and search protocols.io reagents and units from metadata columns.")
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField("Access Token", text: $accessToken)
                .accessibilityIdentifier("protocolsIOAccessTokenField")
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Button {
                Task { await connect() }
            } label: {
                if isConnecting {
                    ProgressView()
                } else {
                    Text("Connect")
                }
            }
            .disabled(accessToken.trimmingCharacters(in: .whitespaces).isEmpty || isConnecting)
            .accessibilityIdentifier("connectProtocolsIOAccountButton")
        }
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        status = try? await appSession.makeSyncServices().protocolsIOAccountSync.fetchStatus()
    }

    private func connect() async {
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        do {
            status = try await appSession.makeSyncServices().protocolsIOAccountSync.connect(accessToken: accessToken)
            accessToken = ""
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func disconnect() async {
        isDisconnecting = true
        defer { isDisconnecting = false }
        do {
            try await appSession.makeSyncServices().protocolsIOAccountSync.disconnect()
            status = try? await appSession.makeSyncServices().protocolsIOAccountSync.fetchStatus()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}
