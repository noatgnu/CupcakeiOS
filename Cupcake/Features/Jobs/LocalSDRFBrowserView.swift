import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LocalSDRFBrowserView: View {
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    let ontologyStore: ModelContainer
    var store: LocalSDRFDocumentStore = .shared
    var showCloseButton: Bool = false

    @State private var selectedDocumentID: UUID?
    @State private var isShowingTemplateSheet = false
    @State private var isShowingBlankSheet = false
    @State private var isShowingFileImporter = false
    @State private var blankName = "Untitled SDRF"
    @State private var blankSamples = 6
    @State private var errorMessage: String?
    @State private var isShowingError = false

    var body: some View {
        NavigationStack {
            List {
                Section("Create or Open") {
                    Button {
                        isShowingTemplateSheet = true
                    } label: {
                        Label("New from SDRF Template", systemImage: "doc.badge.plus")
                    }
                    .accessibilityIdentifier("newLocalSdrfFromTemplateButton")

                    Button {
                        blankName = "Untitled SDRF"
                        blankSamples = 6
                        isShowingBlankSheet = true
                    } label: {
                        Label("New Blank SDRF", systemImage: "tablecells.badge.ellipsis")
                    }
                    .accessibilityIdentifier("newBlankLocalSdrfButton")

                    Button {
                        isShowingFileImporter = true
                    } label: {
                        Label("Open SDRF File…", systemImage: "folder")
                    }
                    .accessibilityIdentifier("openLocalSdrfFileButton")
                }

                Section("Local SDRF Documents") {
                    if store.documents.isEmpty {
                        ContentUnavailableView(
                            "No Local SDRF Files Yet",
                            systemImage: "tablecells",
                            description: Text("Create a table from a bundled sdrf-pipelines template or open an existing .sdrf.tsv file offline without signing in.")
                        )
                    } else {
                        ForEach(store.documents) { doc in
                            Button {
                                openDocument(doc.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(doc.name)
                                            .font(.headline)
                                        HStack(spacing: 8) {
                                            Text("\(doc.sampleCount) sample\(doc.sampleCount == 1 ? "" : "s")")
                                            Text("\(doc.columns.count) columns")
                                            if let tpl = doc.templateName {
                                                Text(tpl)
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        Text(doc.attachmentState.shortStatusText)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(doc.attachmentState.isWaitingToAttach ? .orange : (doc.attachmentState == .detached ? .secondary : .green))
                                            .accessibilityIdentifier("localSdrfStatus_\(doc.name)")
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .accessibilityIdentifier("localSdrfDocRow_\(doc.name)")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    deleteDocument(doc.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                Button("Open") { openDocument(doc.id) }
                                Button("Delete", role: .destructive) { deleteDocument(doc.id) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("SDRF Metadata Editor")
            .toolbar {
                if showCloseButton {
                    ToolbarItem(placement: .cancellationAction) {
                        LocalSDRFBrowserCloseButton()
                    }
                }
            }
            .navigationDestination(item: $selectedDocumentID) { docID in
                LocalSDRFEditorView(
                    documentID: docID,
                    ontologyStore: ontologyStore,
                    store: store
                )
            }
            .sheet(isPresented: $isShowingTemplateSheet) {
                NewLocalSDRFTemplateSheet(templates: store.bundledTemplates) { template, name, samples in
                    do {
                        let created = try store.createFromTemplate(template, name: name, sampleCount: samples)
                        openDocument(created.id)
                    } catch {
                        errorMessage = error.localizedDescription
                        isShowingError = true
                    }
                }
            }
            .sheet(isPresented: $isShowingBlankSheet) {
                NavigationStack {
                    Form {
                        Section("New Blank SDRF") {
                            TextField("Document name", text: $blankName)
                                .accessibilityIdentifier("blankSdrfNameField")
                            Stepper("Samples: \(blankSamples)", value: $blankSamples, in: 1...500)
                        }
                    }
                    .formStyle(.grouped)
                    .navigationTitle("Blank SDRF")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { isShowingBlankSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Create") {
                                isShowingBlankSheet = false
                                do {
                                    let created = try store.createBlank(name: blankName, sampleCount: blankSamples)
                                    openDocument(created.id)
                                } catch {
                                    errorMessage = error.localizedDescription
                                    isShowingError = true
                                }
                            }
                            .disabled(blankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("confirmCreateBlankSdrfButton")
                        }
                    }
                }
                #if os(macOS)
                .frame(minWidth: 380, minHeight: 220)
                #endif
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.tabSeparatedText, .plainText, .text],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        let doc = try store.importFromURL(url)
                        openDocument(doc.id)
                    } catch {
                        errorMessage = error.localizedDescription
                        isShowingError = true
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                    isShowingError = true
                }
            }
            .alert("Couldn't open SDRF file", isPresented: $isShowingError) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .onAppear {
            store.reload()
        }
    }

    private func deleteDocument(_ id: UUID) {
        let outboxSync = NamespaceRegistry.shared.activeSignedInSession?.makeSyncServices().outboxSync
        Task {
            await LocalSDRFAttachCoordinator.deleteDocument(id: id, store: store, outboxSync: outboxSync)
        }
    }

    private func openDocument(_ id: UUID) {
        #if os(macOS)
        openWindow(id: "local-sdrf-editor", value: id)
        #else
        selectedDocumentID = id
        #endif
    }
}

private struct LocalSDRFBrowserCloseButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("Close") { dismiss() }
            .accessibilityIdentifier("closeLocalSdrfBrowserButton")
    }
}

private struct NewLocalSDRFTemplateSheet: View {
    @Environment(\.dismiss) private var dismiss

    let templates: [LocalSDRFBundledTemplate]
    let onCreate: (LocalSDRFBundledTemplate, String, Int) -> Void

    @State private var searchText = ""
    @State private var selectedID: String?
    @State private var documentName = "New SDRF Table"
    @State private var sampleCount = 6

    private var filtered: [LocalSDRFBundledTemplate] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return templates }
        return templates.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.description.localizedCaseInsensitiveContains(q)
        }
    }

    private var selectedTemplate: LocalSDRFBundledTemplate? {
        templates.first(where: { $0.id == selectedID }) ?? filtered.first
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Document") {
                    TextField("Document name", text: $documentName)
                        .accessibilityIdentifier("templateSdrfNameField")
                    Stepper("Samples: \(sampleCount)", value: $sampleCount, in: 1...500)
                        .accessibilityIdentifier("templateSdrfSampleStepper")
                }

                Section("sdrf-pipelines Templates (\(filtered.count))") {
                    TextField("Search templates", text: $searchText)
                        .accessibilityIdentifier("templateSdrfSearchField")
                    ForEach(filtered) { template in
                        Button {
                            selectedID = template.id
                        } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(template.name)
                                        .font(.headline)
                                    Text(template.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                    Text("\(template.columns.count) columns · \(template.columns.filter(\.mandatory).count) required")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedTemplate?.id == template.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .accessibilityIdentifier("sdrfTemplateOption_\(template.id)")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New from Template")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard let tpl = selectedTemplate else { return }
                        onCreate(tpl, documentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? tpl.name : documentName, sampleCount)
                        dismiss()
                    }
                    .disabled(selectedTemplate == nil)
                    .accessibilityIdentifier("confirmCreateTemplateSdrfButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 500)
        #endif
    }
}
