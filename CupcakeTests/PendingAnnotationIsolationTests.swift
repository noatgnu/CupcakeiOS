import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PendingAnnotationIsolationTests {
    @Test func deletingAttachmentInOneContextPreservesSameClientIDInAnotherContext() throws {
        let sharedID = UUID()
        let sourceKey = "test-source-\(UUID().uuidString)"
        let restoredKey = "test-restored-\(UUID().uuidString)"
        defer {
            PendingAnnotationFileStorage.removeContext(sourceKey)
            PendingAnnotationFileStorage.removeContext(restoredKey)
        }

        let sourceBytes = Data("source-photo-bytes".utf8)
        let restoredBytes = Data("restored-photo-bytes".utf8)

        let sourceFile = try PendingAnnotationFileStorage.persist(sourceBytes, clientID: sharedID, fileExtension: "jpg", contextKey: sourceKey)
        let restoredFile = try PendingAnnotationFileStorage.persist(restoredBytes, clientID: sharedID, fileExtension: "jpg", contextKey: restoredKey)
        #expect(sourceFile == restoredFile)

        let sourceURL = PendingAnnotationFileStorage.url(forFileName: sourceFile, contextKey: sourceKey, allowLegacyFallback: false)
        let restoredURL = PendingAnnotationFileStorage.url(forFileName: restoredFile, contextKey: restoredKey, allowLegacyFallback: false)
        #expect(sourceURL != restoredURL)
        #expect(try Data(contentsOf: sourceURL) == sourceBytes)
        #expect(try Data(contentsOf: restoredURL) == restoredBytes)

        PendingAnnotationFileStorage.remove(fileName: sourceFile, contextKey: sourceKey, allowLegacyFallback: false)
        #expect(!FileManager.default.fileExists(atPath: sourceURL.path))
        #expect(FileManager.default.fileExists(atPath: restoredURL.path))
        #expect(try Data(contentsOf: restoredURL) == restoredBytes)
    }

    @Test func legacyFallbackCanBeDisabledForRestoredNotebooks() throws {
        let clientID = UUID()
        let legacyBytes = Data("legacy-flat-bytes".utf8)
        let restoredKey = "test-restored-only-\(UUID().uuidString)"
        let legacyFile = try PendingAnnotationFileStorage.persist(legacyBytes, clientID: clientID, fileExtension: "jpg")
        defer {
            PendingAnnotationFileStorage.remove(fileName: legacyFile)
            PendingAnnotationFileStorage.removeContext(restoredKey)
        }

        let withFallback = PendingAnnotationFileStorage.url(forFileName: legacyFile, contextKey: restoredKey, allowLegacyFallback: true)
        #expect(try Data(contentsOf: withFallback) == legacyBytes)

        let withoutFallback = PendingAnnotationFileStorage.url(forFileName: legacyFile, contextKey: restoredKey, allowLegacyFallback: false)
        #expect(!FileManager.default.fileExists(atPath: withoutFallback.path))

        PendingAnnotationFileStorage.remove(fileName: legacyFile, contextKey: restoredKey, allowLegacyFallback: false)
        #expect(FileManager.default.fileExists(atPath: PendingAnnotationFileStorage.url(forFileName: legacyFile).path))
    }
}
