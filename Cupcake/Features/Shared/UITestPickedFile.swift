import Foundation

enum UITestPickedFile {
    static func url() -> URL? {
        guard let path = ProcessInfo.processInfo.environment["CUPCAKE_UI_TEST_PICK_FILE"], !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
}
