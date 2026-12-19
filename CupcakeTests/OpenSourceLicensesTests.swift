import Foundation
import Testing
@testable import Cupcake

struct OpenSourceLicensesTests {
    @Test
    func bundledCatalogListsEveryLinkedComponentWithLicenseText() {
        let catalog = OpenSourceLibraryCatalog.load()
        let names = catalog.libraries.map(\.name)
        #expect(names.contains("WhisperKit"))
        #expect(names.contains("sherpa-onnx"))
        #expect(names.contains("ONNX Runtime"))
        #expect(!names.contains("swift-argument-parser"))
        for library in catalog.libraries {
            #expect(!library.licenses.isEmpty)
            for key in library.licenses {
                #expect(catalog.licenses[key]?.content?.isEmpty == false)
            }
        }
    }

    @Test
    func decodeSortsLibrariesByName() throws {
        let json = """
        {"libraries": [
          {"uniqueId": "b", "name": "zeta", "licenses": ["MIT"]},
          {"uniqueId": "a", "name": "Alpha", "licenses": ["MIT"], "organization": {"name": "Jane Doe"}}
        ], "licenses": {"MIT": {"name": "MIT License", "content": "text"}}}
        """
        let catalog = try OpenSourceLibraryCatalog.decode(Data(json.utf8))
        #expect(catalog.libraries.map(\.name) == ["Alpha", "zeta"])
        #expect(catalog.licenseNames(for: catalog.libraries[0]) == "MIT License")
    }

    @Test
    func reflowJoinsWrappedLinesAndKeepsParagraphs() {
        let text = "MIT License\n\nPermission is granted\n  to any person\nobtaining a copy.\n\n\nTHE SOFTWARE\nIS PROVIDED"
        #expect(OpenSourceLicense.reflow(text) == "MIT License\n\nPermission is granted to any person obtaining a copy.\n\nTHE SOFTWARE IS PROVIDED")
    }
}
