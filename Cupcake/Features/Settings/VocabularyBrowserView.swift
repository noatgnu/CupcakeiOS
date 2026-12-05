import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct VocabularyBrowserView: View {
    @Environment(AppSession.self) private var appSession

    @State private var vocabularies: [VocabularyDTO] = []
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if isLoading {
                ProgressView()
            } else if vocabularies.isEmpty {
                Text("No vocabularies found.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(vocabularies) { vocabulary in
                    NavigationLink {
                        VocabularyTermsView(vocabulary: vocabulary)
                    } label: {
                        vocabularyRow(vocabulary)
                    }
                    .accessibilityIdentifier("vocabularyRow_\(vocabulary.key)")
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search vocabularies")
        .onChange(of: searchText) { _, _ in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await load()
            }
        }
        .navigationTitle("Vocabularies")
        .task { await load() }
    }

    @ViewBuilder
    private func vocabularyRow(_ vocabulary: VocabularyDTO) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(vocabulary.label)
            HStack(spacing: 6) {
                Text(vocabulary.provider.capitalized)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .clipShape(Capsule())
                Text("\(vocabulary.termCount) terms")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let labGroupName = vocabulary.labGroupName {
                    Text(labGroupName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            vocabularies = try await appSession.makeSyncServices().vocabularySync.list(search: searchText).results
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}

private struct VocabularyTermsView: View {
    let vocabulary: VocabularyDTO

    @Environment(AppSession.self) private var appSession

    @State private var terms: [VocabularyTermDTO] = []
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if isLoading {
                ProgressView()
            } else if terms.isEmpty {
                Text("No terms found.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(terms) { term in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(term.name)
                        if !term.description.isEmpty {
                            Text(term.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !term.synonyms.isEmpty {
                            Text(term.synonyms.joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("vocabularyTermRow_\(term.externalId)")
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search terms")
        .onChange(of: searchText) { _, _ in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await load()
            }
        }
        .navigationTitle(vocabulary.label)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            terms = try await appSession.makeSyncServices().vocabularySync.fetchTerms(
                vocabularyKey: vocabulary.key,
                search: searchText
            ).results
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
