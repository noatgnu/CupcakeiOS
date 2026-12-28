import Foundation

enum SDRFAnnotationTool {
    static let header = "comment[sdrf annotation tool]"
    static let headers: Set<String> = [header, "comment[tool metadata]"]
    static let preferenceKey = "sdrfExportIncludeAnnotationTool"

    static var appName: String {
        #if os(macOS)
        "cupcake-macos"
        #else
        "cupcake-ios"
        #endif
    }

    static func value(version: String?) -> String {
        let cleaned = (version ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let accepted = cleaned.range(of: #"^\d[\d.]*[\w.-]*$"#, options: .regularExpression) != nil
        return "\(appName) v\(accepted ? cleaned : "0")"
    }

    static var current: String {
        value(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    static func exportValue(defaults: UserDefaults = .standard) -> String? {
        defaults.bool(forKey: preferenceKey) ? current : nil
    }

    static func applied(_ tool: String, to rows: [[String]]) -> [[String]] {
        guard let headerRow = rows.first else { return rows }
        let names = headerRow.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let matches = names.indices.filter { headers.contains(names[$0]) }
        if let first = matches.first {
            let dropped = Set(matches.dropFirst())
            let kept = names.indices.filter { !dropped.contains($0) }
            return rows.enumerated().map { offset, row in
                kept.map { column in
                    if column == first { return offset == 0 ? header : tool }
                    return column < row.count ? row[column] : ""
                }
            }
        }
        let index = names.firstIndex { $0.hasPrefix("factor value[") } ?? names.count
        return rows.enumerated().map { offset, row in
            var updated = row
            let position = min(index, updated.count)
            updated.insert(offset == 0 ? header : tool, at: position)
            return updated
        }
    }
}
