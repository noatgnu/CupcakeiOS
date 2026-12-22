import CupcakeModels
import SwiftData
import SwiftUI

struct DictationTermsSection: View {
    let parent: DictationTermParent
    var title: String = "Dictation Terms"
    var footer: String?

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CachedTranscriptionTerm.createdAt) private var allTerms: [CachedTranscriptionTerm]

    @State private var newText = ""
    @State private var newSpokenForm = ""
    @State private var editingTerm: CachedTranscriptionTerm?
    @State private var editText = ""
    @State private var editSpokenForm = ""
    @State private var errorMessage: String?

    private var terms: [CachedTranscriptionTerm] {
        allTerms.filter { !$0.pendingDeletion && parent.contains($0) }
    }

    private var identifierSuffix: String { parent.scope.rawValue }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Term (e.g. RAB8A, Superdex 75)", text: $newText)
                    .accessibilityIdentifier("newDictationTermField_\(identifierSuffix)")
                HStack {
                    TextField("Said as (optional, e.g. rab eight a)", text: $newSpokenForm)
                        .accessibilityIdentifier("newDictationSpokenFormField_\(identifierSuffix)")
                    Button("Add") {
                        Task { await addTerm() }
                    }
                    .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("addDictationTermButton_\(identifierSuffix)")
                }
            }
            ForEach(terms) { term in
                termRow(term)
            }
        } header: {
            Text(title)
        } footer: {
            if let footer {
                Text(footer)
            }
        }
        .alert("Edit Dictation Term", isPresented: Binding(get: { editingTerm != nil }, set: { if !$0 { editingTerm = nil } })) {
            TextField("Term", text: $editText)
            TextField("Said as (optional)", text: $editSpokenForm)
            Button("Cancel", role: .cancel) { editingTerm = nil }
            Button("Save") {
                Task { await saveEdit() }
            }
        }
        .alert("Couldn't update dictation terms", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private func termRow(_ term: CachedTranscriptionTerm) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(term.text)
                if !term.spokenForm.isEmpty {
                    Text("Said as “\(term.spokenForm)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if term.canEdit {
                Button {
                    editText = term.text
                    editSpokenForm = term.spokenForm
                    editingTerm = term
                } label: {
                    Image(systemName: "pencil")
                        .accessibleTapTarget()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Edit \(term.text)")
                .accessibilityIdentifier("editDictationTermButton_\(term.text)")
                .help("Edit Term")
                Button {
                    Task { await remove(term) }
                } label: {
                    Image(systemName: "minus.circle")
                        .accessibleTapTarget()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(term.text)")
                .accessibilityIdentifier("removeDictationTermButton_\(term.text)")
                .help("Remove Term")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func addTerm() async {
        let text = newText
        let spokenForm = newSpokenForm
        newText = ""
        newSpokenForm = ""
        do {
            try await DictationTerms.add(text: text, spokenForm: spokenForm, parent: parent, context: modelContext, appSession: appSession)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveEdit() async {
        guard let term = editingTerm else { return }
        editingTerm = nil
        do {
            try await DictationTerms.update(term, text: editText, spokenForm: editSpokenForm, context: modelContext, appSession: appSession)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove(_ term: CachedTranscriptionTerm) async {
        do {
            try await DictationTerms.delete(term, context: modelContext, appSession: appSession)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
