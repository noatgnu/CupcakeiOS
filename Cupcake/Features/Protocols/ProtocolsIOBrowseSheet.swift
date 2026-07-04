import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct ProtocolsIOBrowseSheet: View {
    private enum Destination: Hashable {
        case workspace(uri: String, title: String)
        case folder(guid: String, title: String)
    }

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    @State private var path: [Destination] = []
    @State private var searchText = ""

    var body: some View {
        NavigationStack(path: $path) {
            ProtocolsIOWorkspaceListView(searchText: $searchText) { uri, title in
                path.append(.workspace(uri: uri, title: title))
            }
            .navigationTitle("Browse protocols.io")
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .workspace(let uri, let title):
                    ProtocolsIOItemListView(title: title, fetch: { page in
                        try await appSession.makeSyncServices().protocolsIOBrowseSync.workspaceItems(workspace: uri, page: page)
                    }, onSelectFolder: { guid, folderTitle in
                        path.append(.folder(guid: guid, title: folderTitle))
                    }, onImported: { dismiss() })
                case .folder(let guid, let title):
                    ProtocolsIOItemListView(title: title, fetch: { page in
                        try await appSession.makeSyncServices().protocolsIOBrowseSync.folderItems(folder: guid, page: page)
                    }, onSelectFolder: { nestedGuid, nestedTitle in
                        path.append(.folder(guid: nestedGuid, title: nestedTitle))
                    }, onImported: { dismiss() })
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
    }
}

private struct ProtocolsIOWorkspaceListView: View {
    @Environment(AppSession.self) private var appSession
    @Binding var searchText: String
    let onSelectWorkspace: (String, String) -> Void

    @State private var workspaces: [ProtocolsIOWorkspaceDTO] = []
    @State private var searchResults: [ProtocolsIOBrowseItemDTO] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isImporting = false

    private var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if isLoading {
                ProgressView()
            } else if isSearching {
                ForEach(searchResults, id: \.rowKey) { item in
                    ProtocolsIOItemRow(item: item) {
                        Task { await importProtocol(item) }
                    }
                }
            } else {
                ForEach(workspaces, id: \.uri) { workspace in
                    Button {
                        onSelectWorkspace(workspace.uri, workspace.title)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(workspace.title)
                            if !workspace.description.isEmpty {
                                Text(workspace.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("protocolsIOWorkspaceRow_\(workspace.title)")
                }
            }
        }
        .overlay {
            if isImporting {
                ProgressView("Importing…")
            }
        }
        .searchable(text: $searchText, prompt: "Search protocols.io")
        .onChange(of: searchText) { _, _ in Task { await search() } }
        .task { await loadWorkspaces() }
    }

    private func loadWorkspaces() async {
        isLoading = true
        defer { isLoading = false }
        do {
            workspaces = try await appSession.makeSyncServices().protocolsIOBrowseSync.workspaces().items
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func search() async {
        guard isSearching else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            searchResults = try await appSession.makeSyncServices().protocolsIOBrowseSync.search(text: searchText).items
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func importProtocol(_ item: ProtocolsIOBrowseItemDTO) async {
        guard let reference = item.uri else { return }
        isImporting = true
        errorMessage = nil
        defer { isImporting = false }
        do {
            try await appSession.makeSyncServices().protocolSync.importFromProtocolsIOAccount(reference: reference)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}

private struct ProtocolsIOItemListView: View {
    @Environment(AppSession.self) private var appSession
    let title: String
    let fetch: (Int) async throws -> ProtocolsIOPage<ProtocolsIOBrowseItemDTO>
    let onSelectFolder: (String, String) -> Void
    let onImported: () -> Void

    @State private var items: [ProtocolsIOBrowseItemDTO] = []
    @State private var page = 1
    @State private var hasNext = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isImporting = false

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if isLoading {
                ProgressView()
            } else if items.isEmpty {
                Text("Nothing here.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items, id: \.rowKey) { item in
                    if item.isFolder {
                        Button {
                            onSelectFolder(item.guid ?? "", item.title)
                        } label: {
                            Label(item.title, systemImage: "folder")
                        }
                    } else {
                        ProtocolsIOItemRow(item: item) {
                            Task { await importProtocol(item) }
                        }
                    }
                }
                if page > 1 || hasNext {
                    HStack {
                        Button("Previous") {
                            page -= 1
                            Task { await load() }
                        }
                        .disabled(page <= 1)
                        Spacer()
                        Text("Page \(page)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Next") {
                            page += 1
                            Task { await load() }
                        }
                        .disabled(!hasNext)
                    }
                }
            }
        }
        .overlay {
            if isImporting {
                ProgressView("Importing…")
            }
        }
        .navigationTitle(title)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await fetch(page)
            items = result.items
            hasNext = result.hasNext
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func importProtocol(_ item: ProtocolsIOBrowseItemDTO) async {
        guard let reference = item.uri else { return }
        isImporting = true
        errorMessage = nil
        defer { isImporting = false }
        do {
            try await appSession.makeSyncServices().protocolSync.importFromProtocolsIOAccount(reference: reference)
            onImported()
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}

private struct ProtocolsIOItemRow: View {
    let item: ProtocolsIOBrowseItemDTO
    let onImport: () -> Void

    var body: some View {
        Button(action: onImport) {
            HStack {
                VStack(alignment: .leading) {
                    Text(item.title)
                    if let protocolType = item.protocolType, protocolType != "protocol" {
                        Text(protocolType.capitalized)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if item.importable == false {
                    Text("Not importable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "square.and.arrow.down")
                }
            }
        }
        .disabled(item.importable == false)
        .accessibilityIdentifier("protocolsIOProtocolRow_\(item.title)")
    }
}
