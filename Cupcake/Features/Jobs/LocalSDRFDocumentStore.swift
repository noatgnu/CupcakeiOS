import Foundation
import Observation

@MainActor
@Observable
final class LocalSDRFDocumentStore {
    static let shared = LocalSDRFDocumentStore(directoryURL: uiTestingDirectoryURL())

    private static func uiTestingDirectoryURL() -> URL? {
        guard ProcessInfo.processInfo.arguments.contains("--ui-testing-reset-state") else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SDRFDocuments-UITesting", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        return url
    }

    private let directoryURL: URL
    private let templates: [LocalSDRFBundledTemplate]
    private(set) var documents: [LocalSDRFDocument] = []
    private(set) var externalWriteFailures: Set<UUID> = []

    init(
        directoryURL: URL? = nil,
        templates: [LocalSDRFBundledTemplate]? = nil
    ) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directoryURL = base.appendingPathComponent("SDRFDocuments", isDirectory: true)
        }
        self.templates = templates ?? LocalSDRFTemplateCatalog.loadBundledTemplates()
        try? FileManager.default.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
        reload()
    }

    var bundledTemplates: [LocalSDRFBundledTemplate] {
        templates
    }

    func reload() {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            documents = []
            return
        }
        let decoder = JSONDecoder()
        var loaded: [LocalSDRFDocument] = []
        for url in entries where url.lastPathComponent.hasSuffix(".meta.json") {
            guard let data = try? Data(contentsOf: url),
                  var doc = try? decoder.decode(LocalSDRFDocument.self, from: data) else {
                continue
            }
            if let repaired = doc.repairingDoubledChEBIAccessions() {
                doc = repaired
                let tsv = LocalSDRFTSVCodec.write(document: doc)
                try? tsv.write(to: tsvURL(for: doc.id), atomically: true, encoding: .utf8)
                if let meta = try? JSONEncoder().encode(doc) {
                    try? meta.write(to: url, options: .atomic)
                }
            }
            loaded.append(doc)
        }
        documents = loaded.sorted { $0.updatedAt > $1.updatedAt }
    }

    func document(id: UUID) -> LocalSDRFDocument? {
        if let cached = documents.first(where: { $0.id == id }) {
            return cached
        }
        let url = metadataURL(for: id)
        guard let data = try? Data(contentsOf: url),
              let doc = try? JSONDecoder().decode(LocalSDRFDocument.self, from: data) else {
            return nil
        }
        return doc
    }

    func pendingDocument(forJobClientID jobClientID: UUID) -> LocalSDRFDocument? {
        documents.first { doc in
            if case .waitingToAttach(let pendingJobID, _, _, _) = doc.attachmentState {
                return pendingJobID == jobClientID
            }
            return false
        }
    }

    @discardableResult
    func createFromTemplate(
        _ template: LocalSDRFBundledTemplate,
        name: String,
        sampleCount: Int
    ) throws -> LocalSDRFDocument {
        let doc = LocalSDRFTSVCodec.createFromTemplate(template, name: name, sampleCount: sampleCount)
        try save(doc, bumpVersion: false, writeExternal: false)
        return doc
    }

    @discardableResult
    func createBlank(name: String, sampleCount: Int) throws -> LocalSDRFDocument {
        let clamped = max(1, sampleCount)
        let sourceChanges = clamped > 1
            ? (2...clamped).map { MetadataSampleCellChange(sampleIndex: $0, value: "sample \($0)") }
            : []
        let assayChanges = clamped > 1
            ? (2...clamped).map { MetadataSampleCellChange(sampleIndex: $0, value: "run \($0)") }
            : []
        let doc = LocalSDRFDocument(
            name: name,
            templateName: nil,
            sampleCount: clamped,
            columns: [
                LocalSDRFColumn(
                    name: "source name",
                    displayName: "source name",
                    type: "special",
                    columnPosition: 0,
                    value: "sample 1",
                    mandatory: true,
                    modifiers: MetadataSpreadsheetEngine.applyChangesToModifiers(existing: [], changes: sourceChanges)
                ),
                LocalSDRFColumn(
                    name: "characteristics[organism]",
                    displayName: "organism",
                    type: "characteristics",
                    columnPosition: 1,
                    value: nil,
                    mandatory: true,
                    ontologyType: "ncbitaxon",
                    ontologyOptions: ["ncbitaxon"]
                ),
                LocalSDRFColumn(
                    name: "assay name",
                    displayName: "assay name",
                    type: "special",
                    columnPosition: 2,
                    value: "run 1",
                    mandatory: true,
                    modifiers: MetadataSpreadsheetEngine.applyChangesToModifiers(existing: [], changes: assayChanges)
                ),
                LocalSDRFColumn(
                    name: "comment[data file]",
                    displayName: "data file",
                    type: "comment",
                    columnPosition: 3,
                    value: nil,
                    mandatory: true
                ),
            ]
        )
        try save(doc, bumpVersion: false, writeExternal: false)
        return doc
    }

    @discardableResult
    func importFromURL(_ url: URL) throws -> LocalSDRFDocument {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw NSError(
                domain: "LocalSDRFDocumentStore",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The selected file is not valid UTF-8 text."]
            )
        }
        let bookmark = try? makeBookmark(for: url)
        let baseName = url.deletingPathExtension().lastPathComponent
        var doc = LocalSDRFTSVCodec.parse(tsv: text, name: baseName, templates: templates)
        doc.externalBookmarkData = bookmark
        doc.externalPathDisplay = url.lastPathComponent
        try save(doc, bumpVersion: false, writeExternal: false)
        return doc
    }

    @discardableResult
    func importFromTSV(_ tsv: String, name: String) throws -> LocalSDRFDocument {
        let doc = LocalSDRFTSVCodec.parse(tsv: tsv, name: name, templates: templates)
        try save(doc, bumpVersion: false, writeExternal: false)
        return doc
    }

    @discardableResult
    func save(
        _ document: LocalSDRFDocument,
        bumpVersion: Bool = true,
        writeExternal: Bool = true
    ) throws -> LocalSDRFDocument {
        var updated = document
        if bumpVersion {
            updated.localVersion += 1
        }
        updated.updatedAt = Date()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let tsv = LocalSDRFTSVCodec.write(document: updated)
        try tsv.write(to: tsvURL(for: updated.id), atomically: true, encoding: .utf8)
        let metaData = try JSONEncoder().encode(updated)
        try metaData.write(to: metadataURL(for: updated.id), options: .atomic)
        if writeExternal, let bookmark = updated.externalBookmarkData {
            if let refreshed = writeToBookmarkedURL(bookmark: bookmark, tsv: tsv) {
                externalWriteFailures.remove(updated.id)
                if refreshed != bookmark {
                    updated.externalBookmarkData = refreshed
                    let refreshedMeta = try JSONEncoder().encode(updated)
                    try refreshedMeta.write(to: metadataURL(for: updated.id), options: .atomic)
                }
            } else {
                externalWriteFailures.insert(updated.id)
            }
        }
        upsertInMemory(updated)
        return updated
    }

    func setAttachmentState(_ state: LocalSDRFAttachmentState, for documentID: UUID) {
        guard var doc = document(id: documentID) else { return }
        doc.attachmentState = state
        _ = try? save(doc, bumpVersion: false, writeExternal: false)
    }

    func exportTSV(documentID: UUID, to destinationURL: URL, annotationTool: String? = SDRFAnnotationTool.exportValue()) throws {
        guard var doc = document(id: documentID) else { return }
        let didAccess = destinationURL.startAccessingSecurityScopedResource()
        defer { if didAccess { destinationURL.stopAccessingSecurityScopedResource() } }
        let tsv = LocalSDRFTSVCodec.write(document: doc, annotationTool: annotationTool)
        try tsv.write(to: destinationURL, atomically: true, encoding: .utf8)
        if let bookmark = try? makeBookmark(for: destinationURL) {
            doc.externalBookmarkData = bookmark
            doc.externalPathDisplay = destinationURL.lastPathComponent
            _ = try? save(doc, bumpVersion: false, writeExternal: false)
            externalWriteFailures.remove(doc.id)
        }
    }

    func delete(id: UUID) {
        try? FileManager.default.removeItem(at: tsvURL(for: id))
        try? FileManager.default.removeItem(at: metadataURL(for: id))
        documents.removeAll { $0.id == id }
        externalWriteFailures.remove(id)
    }

    func tsvURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).sdrf.tsv")
    }

    private func metadataURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).meta.json")
    }

    private func upsertInMemory(_ doc: LocalSDRFDocument) {
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx] = doc
        } else {
            documents.append(doc)
        }
        documents.sort { $0.updatedAt > $1.updatedAt }
    }

    private func makeBookmark(for url: URL) throws -> Data {
        #if os(macOS)
        return try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        return try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    private func writeToBookmarkedURL(bookmark: Data, tsv: String) -> Data? {
        var isStale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = .withSecurityScope
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path), !url.pathComponents.contains(".Trash") else { return nil }
        do {
            try tsv.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        guard isStale else { return bookmark }
        return (try? makeBookmark(for: url)) ?? bookmark
    }
}
