import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct ShareMetadataTableSheet: View {
    let metadataTableServerID: Int64

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    @State private var shareToken: String?
    @State private var isLoading = true
    @State private var isGenerating = false
    @State private var isRevoking = false
    @State private var errorMessage: String?

    private var shareLink: String? {
        guard let shareToken else { return nil }
        guard let baseURL = appSession.baseURL else { return nil }
        var origin = baseURL.absoluteString
        for suffix in ["api/v1/", "api/v1"] where origin.hasSuffix(suffix) {
            origin = String(origin.dropLast(suffix.count))
        }
        if !origin.hasSuffix("/") { origin += "/" }
        return "\(origin)shared/\(shareToken)"
    }

    var body: some View {
        NavigationStack {
            Form {
                if isLoading {
                    ProgressView()
                } else if let shareToken {
                    Section("Share Link") {
                        Text(shareLink ?? shareToken)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        if let shareLink {
                            Button {
                                copyToClipboard(shareLink)
                            } label: {
                                Label("Copy Link", systemImage: "doc.on.doc")
                            }
                            .accessibilityIdentifier("copyShareLinkButton")
                        }
                        Text("Anyone with this link can view this table without signing in. They can't edit it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        Button(role: .destructive) {
                            Task { await revoke() }
                        } label: {
                            if isRevoking {
                                ProgressView()
                            } else {
                                Text("Revoke Link")
                            }
                        }
                        .disabled(isRevoking)
                        .accessibilityIdentifier("revokeShareLinkButton")
                    }
                } else {
                    Section {
                        Text("Generate a read-only link anyone can open to view this table, without needing an account.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            Task { await generate() }
                        } label: {
                            if isGenerating {
                                ProgressView()
                            } else {
                                Text("Generate Link")
                            }
                        }
                        .disabled(isGenerating)
                        .accessibilityIdentifier("generateShareLinkButton")
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Share Table")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 260)
        #endif
        .task { await reload() }
    }

    private func copyToClipboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        shareToken = try? await appSession.makeSyncServices().metadataTableSync.fetchDetail(tableServerID: metadataTableServerID).shareToken
    }

    private func generate() async {
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }
        do {
            shareToken = try await appSession.makeSyncServices().metadataTableSync.generateShareToken(tableServerID: metadataTableServerID)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func revoke() async {
        isRevoking = true
        errorMessage = nil
        defer { isRevoking = false }
        do {
            try await appSession.makeSyncServices().metadataTableSync.revokeShareToken(tableServerID: metadataTableServerID)
            shareToken = nil
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
