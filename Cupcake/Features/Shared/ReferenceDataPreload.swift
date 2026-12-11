import CupcakeOntology
import SwiftData
import SwiftUI

@Observable
@MainActor
final class ReferenceDataPreload {
    let service: OntologyImportService
    private(set) var isRunning = false
    private(set) var currentTable: OntologyManifestTable?
    private(set) var progress: OntologyImportProgress?
    private(set) var completedTables = 0
    private(set) var totalTables = 0
    private(set) var importedStates: [String: OntologyImportStateSnapshot] = [:]

    init(modelContainer: ModelContainer) {
        service = OntologyImportService(modelContainer: modelContainer)
    }

    func run(tables: [OntologyManifestTable]? = nil) async throws -> [String] {
        guard !isRunning else { return [] }
        completedTables = 0
        totalTables = 0
        isRunning = true
        defer {
            currentTable = nil
            progress = nil
            isRunning = false
        }

        let selectedTables: [OntologyManifestTable]
        if let tables {
            selectedTables = tables
        } else {
            selectedTables = try await service.fetchManifest().tables
        }
        totalTables = selectedTables.count
        var failed: [String] = []
        for table in selectedTables {
            progress = nil
            currentTable = table
            do {
                try await OntologyRegistry.importTable(table, using: service) { update in
                    await self.updateProgress(update, tableName: table.name)
                }
                importedStates[table.name] = try await service.importState(typeKey: table.name)
            } catch {
                failed.append(OntologyRegistry.displayNames[table.name] ?? table.name)
            }
            completedTables += 1
        }
        return failed
    }

    private func updateProgress(_ update: OntologyImportProgress, tableName: String) {
        guard currentTable?.name == tableName else { return }
        progress = update
    }
}

struct ReferenceDataPreloadProgressView: View {
    enum Presentation {
        case banner, overall, table
    }

    let preload: ReferenceDataPreload
    var presentation: Presentation = .banner

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if presentation != .table, preload.totalTables > 1 {
                ProgressView(value: Double(preload.completedTables), total: Double(preload.totalTables)) {
                    Text("\(preload.completedTables.formatted()) of \(preload.totalTables.formatted()) data sets processed")
                }
                .accessibilityIdentifier("referenceDataOverallProgress")
            }
            if presentation != .overall {
                if let table = preload.currentTable {
                    if presentation == .banner {
                        Text(OntologyRegistry.displayNames[table.name] ?? table.name)
                            .fontWeight(.semibold)
                    }
                    phaseProgress
                        .accessibilityIdentifier("referenceDataTableProgress_\(table.name)")
                } else {
                    ProgressView("Loading available reference data…")
                }
            }
        }
        .font(.footnote)
    }

    @ViewBuilder
    private var phaseProgress: some View {
        switch preload.progress {
        case .downloading(let received, let total) where total > 0:
            let downloaded = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
            let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            ProgressView(value: Double(min(received, total)), total: Double(total)) {
                Text("Downloading · \(downloaded) of \(size)")
            }
        case .downloading, nil:
            ProgressView("Downloading…")
        case .preparing:
            ProgressView("Preparing data…")
        case .importing(let processed, let total) where total > 0:
            ProgressView(value: Double(processed), total: Double(total)) {
                Text("Importing · \(processed.formatted()) of \(total.formatted()) rows processed")
            }
        case .importing:
            ProgressView("Importing…")
        }
    }
}
