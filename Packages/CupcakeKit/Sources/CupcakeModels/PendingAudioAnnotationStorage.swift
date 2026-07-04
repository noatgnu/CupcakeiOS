import Foundation

public enum PendingAnnotationFileStorage {
    private static let lock = NSRecursiveLock()

    private static var legacyDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PendingAnnotationFiles", isDirectory: true)
    }

    public static func contextKey(forStoreFileName storeFileName: String) -> String {
        let base = URL(fileURLWithPath: storeFileName).deletingPathExtension().lastPathComponent
        let sanitized = base.unicodeScalars.map { scalar -> Character in
            let valid = (scalar >= "A" && scalar <= "Z")
                || (scalar >= "a" && scalar <= "z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "." || scalar == "_" || scalar == "-"
            return valid ? Character(scalar) : "_"
        }
        let result = String(sanitized)
        if result.isEmpty || result == "." || result == ".." {
            return "default"
        }
        return result
    }

    public static func directory(forContextKey contextKey: String? = nil) -> URL {
        guard let contextKey, !contextKey.isEmpty else {
            return legacyDirectory
        }
        let safeKey = self.contextKey(forStoreFileName: contextKey)
        return legacyDirectory
            .appendingPathComponent("Contexts", isDirectory: true)
            .appendingPathComponent(safeKey, isDirectory: true)
    }

    public static func persist(
        _ sourceURL: URL,
        clientID: UUID,
        fileExtension: String,
        contextKey: String? = nil
    ) throws -> String {
        try lock.withLock {
            let targetDirectory = directory(forContextKey: contextKey)
            try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
            let fileName = "\(clientID.uuidString).\(fileExtension)"
            let destinationURL = targetDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            return fileName
        }
    }

    public static func persist(
        _ data: Data,
        clientID: UUID,
        fileExtension: String,
        contextKey: String? = nil
    ) throws -> String {
        try lock.withLock {
            let targetDirectory = directory(forContextKey: contextKey)
            try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
            let fileName = "\(clientID.uuidString).\(fileExtension)"
            let destinationURL = targetDirectory.appendingPathComponent(fileName)
            try data.write(to: destinationURL, options: .atomic)
            return fileName
        }
    }

    public static func withStableFiles<T>(_ action: () throws -> T) rethrows -> T {
        try lock.withLock(action)
    }

    @discardableResult
    public static func copyForRecovery(
        fileNames: Set<String>,
        to destination: URL,
        contextKey: String? = nil,
        allowLegacyFallback: Bool = true,
        allowMissing: Bool = false
    ) throws -> Set<String> {
        guard !fileNames.isEmpty else { return [] }
        return try lock.withLock {
            let files = FileManager.default
            var missing: Set<String> = []
            for name in fileNames {
                guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
                    if allowMissing {
                        missing.insert(name)
                        continue
                    }
                    throw CocoaError(.fileReadInvalidFileName)
                }
                let source = url(forFileName: name, contextKey: contextKey, allowLegacyFallback: allowLegacyFallback)
                if allowMissing && !files.fileExists(atPath: source.path) {
                    missing.insert(name)
                    continue
                }
                let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else {
                    if allowMissing {
                        missing.insert(name)
                        continue
                    }
                    throw CocoaError(.fileReadInvalidFileName)
                }
                try files.createDirectory(at: destination, withIntermediateDirectories: true)
                try files.copyItem(at: source, to: destination.appendingPathComponent(name))
            }
            return missing
        }
    }

    public static func url(
        forFileName fileName: String,
        contextKey: String? = nil,
        allowLegacyFallback: Bool = true
    ) -> URL {
        guard let contextKey, !contextKey.isEmpty else {
            return legacyDirectory.appendingPathComponent(fileName)
        }
        let scoped = directory(forContextKey: contextKey).appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: scoped.path) || !allowLegacyFallback {
            return scoped
        }
        let legacy = legacyDirectory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: legacy.path) {
            return legacy
        }
        return scoped
    }

    public static func remove(
        fileName: String,
        contextKey: String? = nil,
        allowLegacyFallback: Bool = true
    ) {
        lock.withLock {
            let files = FileManager.default
            guard let contextKey, !contextKey.isEmpty else {
                try? files.removeItem(at: legacyDirectory.appendingPathComponent(fileName))
                return
            }
            let scoped = directory(forContextKey: contextKey).appendingPathComponent(fileName)
            if files.fileExists(atPath: scoped.path) {
                try? files.removeItem(at: scoped)
                return
            }
            if allowLegacyFallback {
                let legacy = legacyDirectory.appendingPathComponent(fileName)
                if files.fileExists(atPath: legacy.path) {
                    try? files.removeItem(at: legacy)
                }
            }
        }
    }

    public static func removeContext(_ contextKey: String) {
        lock.withLock {
            let dir = directory(forContextKey: contextKey)
            try? FileManager.default.removeItem(at: dir)
        }
    }
}
