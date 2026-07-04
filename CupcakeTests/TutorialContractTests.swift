import Foundation
import Testing

struct TutorialContractTests {
    @Test func contractMatchesAppleRegistrationsAndEvaluator() throws {
        let testFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let app = testFolder.deletingLastPathComponent().appendingPathComponent("Cupcake")
        let sources = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        let files = try sources.compactMap { entry -> String? in
            guard let url = entry as? URL, url.pathExtension == "swift" else { return nil }
            return try String(contentsOf: url, encoding: .utf8)
        }
        let lines = files.flatMap { $0.split(separator: "\n") }
        let screens = try contract("screens", in: testFolder)
        for (screen, reference) in screens {
            let literal = reference is NSNull ? "\"\(screen)\"" : "\"\(screen):"
            #expect(lines.contains { $0.contains(".tutorialScreen(") && $0.contains(literal) }, "Missing screen \(screen)")
        }

        let anchors = try #require(try contract("anchors", in: testFolder)["apple"] as? [String: Any])
        for (anchor, reference) in anchors {
            let prefix = anchor.split(separator: "{")[0]
            let literal = reference is NSNull ? "\"\(anchor)\"" : "\"\(prefix)"
            let declared = lines.contains { $0.contains(".tutorialAnchor(") && $0.contains(literal) }
            let declaredTab = anchor.hasPrefix("tab.") &&
                lines.contains { $0.contains(".tutorialAnchor(tab.tutorialAnchorID,") } &&
                lines.contains { $0.contains("case .") && $0.contains(literal) }
            #expect(declared || declaredTab, "Missing anchor \(anchor)")
        }

        let evaluator = try #require(files.first { $0.contains("enum TutorialCompletionEvaluator") })
        let supported = evaluator.components(separatedBy: "        case \"")
        for (entity, rawFields) in try contract("fields", in: testFolder) {
            let branch = try #require(supported.first { $0.hasPrefix("\(entity)\":") }, "Missing entity \(entity)")
            let fields = try #require(rawFields as? [String: Any])
            for field in fields.keys {
                #expect(branch.contains("\"\(field)\""), "Missing field \(entity).\(field)")
            }
        }
    }

    private func contract(_ name: String, in testFolder: URL) throws -> [String: Any] {
        let url = testFolder.appendingPathComponent("Resources/tutorial-contract-\(name).json")
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }
}
