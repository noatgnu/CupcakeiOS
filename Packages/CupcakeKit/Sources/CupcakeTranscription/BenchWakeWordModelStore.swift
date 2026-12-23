import Foundation

public struct BenchWakeWordModelPaths: Sendable, Equatable {
    public let encoder: URL
    public let decoder: URL
    public let joiner: URL
    public let tokens: URL
    public let keywordsFile: URL
}

public enum BenchWakeWordModelStore {
    public static let modelArchiveURL = URL(
        string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01-mobile.tar.bz2"
    )!
    public static let modelID = "sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01-mobile"
    public static let encoderFileName = "encoder-epoch-12-avg-2-chunk-16-left-64.int8.onnx"
    public static let decoderFileName = "decoder-epoch-12-avg-2-chunk-16-left-64.onnx"
    public static let joinerFileName = "joiner-epoch-12-avg-2-chunk-16-left-64.int8.onnx"
    public static let tokensFileName = "tokens.txt"
    public static let keywordsFileName = "cupcake_keywords.txt"
    public static let defaultPhrase = "Hey Cupcake"

    public static let enabledDefaultsKey = "cupcake.benchWakeWordEnabled"
    public static let phraseDefaultsKey = "cupcake.benchWakeWordPhrase"
    public static let sensitivityDefaultsKey = "cupcake.benchWakeWordSensitivity"

    public static var requiredFiles: Set<String> {
        [encoderFileName, decoderFileName, joinerFileName, tokensFileName]
    }

    public static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledDefaultsKey) }
    }

    public static var phrase: String {
        get {
            let stored = UserDefaults.standard.string(forKey: phraseDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (stored?.isEmpty == false ? stored! : defaultPhrase)
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed.isEmpty ? defaultPhrase : trimmed, forKey: phraseDefaultsKey)
        }
    }

    public static var sensitivity: BenchWakeWordSensitivity {
        get {
            let raw = UserDefaults.standard.string(forKey: sensitivityDefaultsKey) ?? BenchWakeWordSensitivity.normalLab.rawValue
            return BenchWakeWordSensitivity(rawValue: raw) ?? .normalLab
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: sensitivityDefaultsKey)
        }
    }

    public static func modelDirectory(baseDirectory: URL? = nil) -> URL {
        let root = baseDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return root
            .appendingPathComponent("CupcakeWakeWord", isDirectory: true)
            .appendingPathComponent(modelID, isDirectory: true)
    }

    public static func isDownloaded(baseDirectory: URL? = nil) -> Bool {
        let dir = modelDirectory(baseDirectory: baseDirectory)
        let fm = FileManager.default
        return requiredFiles.allSatisfy { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
    }

    public static func prepareModelPaths(
        phrase: String? = nil,
        sensitivity: BenchWakeWordSensitivity? = nil,
        baseDirectory: URL? = nil
    ) throws -> BenchWakeWordModelPaths? {
        guard isDownloaded(baseDirectory: baseDirectory) else { return nil }
        let dir = modelDirectory(baseDirectory: baseDirectory)
        let tokensURL = dir.appendingPathComponent(tokensFileName)
        let tokensText = try String(contentsOf: tokensURL, encoding: .utf8)
        let vocab = BenchWakeWordTokenizer.loadVocab(from: tokensText)
        let chosenPhrase = phrase ?? Self.phrase
        let chosenSensitivity = sensitivity ?? Self.sensitivity
        let phrases = chosenPhrase
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { String($0) }
        var content = BenchWakeWordTokenizer.buildKeywordsFileContent(
            phrases: phrases,
            vocab: vocab,
            sensitivity: chosenSensitivity
        )
        if content.isEmpty {
            content = BenchWakeWordTokenizer.buildKeywordsFileContent(
                phrases: [defaultPhrase],
                vocab: vocab,
                sensitivity: chosenSensitivity
            )
        }
        let keywordsURL = dir.appendingPathComponent(keywordsFileName)
        try content.write(to: keywordsURL, atomically: true, encoding: .utf8)
        return BenchWakeWordModelPaths(
            encoder: dir.appendingPathComponent(encoderFileName),
            decoder: dir.appendingPathComponent(decoderFileName),
            joiner: dir.appendingPathComponent(joinerFileName),
            tokens: tokensURL,
            keywordsFile: keywordsURL
        )
    }

    public static func download(
        baseDirectory: URL? = nil,
        progressCallback: @escaping @Sendable (Double) -> Void
    ) async throws {
        progressCallback(0.01)
        let (bytes, response) = try await URLSession.shared.bytes(from: modelArchiveURL)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let expectedLength = response.expectedContentLength > 0 ? response.expectedContentLength : 15_700_000
        let tempArchive = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake_kws_\(UUID().uuidString).tar.bz2")
        FileManager.default.createFile(atPath: tempArchive.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: tempArchive) }

        let handle = try FileHandle(forWritingTo: tempArchive)
        var received: Int64 = 0
        var chunk = Data()
        chunk.reserveCapacity(65_536)

        do {
            for try await byte in bytes {
                chunk.append(byte)
                if chunk.count >= 65_536 {
                    try handle.write(contentsOf: chunk)
                    received += Int64(chunk.count)
                    chunk.removeAll(keepingCapacity: true)
                    let fraction = min(0.85, Double(received) / Double(expectedLength) * 0.85)
                    progressCallback(fraction)
                }
            }
            if !chunk.isEmpty {
                try handle.write(contentsOf: chunk)
                received += Int64(chunk.count)
            }
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        progressCallback(0.90)
        try install(archive: tempArchive, baseDirectory: baseDirectory)
        progressCallback(1.0)
    }

    public static func install(archive: URL, baseDirectory: URL? = nil) throws {
        let destination = modelDirectory(baseDirectory: baseDirectory)
        try BenchWakeWordTarBz2Extractor.extractFiles(
            fromTarBz2: archive,
            matchingBasenames: requiredFiles,
            to: destination
        )
        _ = try prepareModelPaths(baseDirectory: baseDirectory)
    }

    public static func deleteModel(baseDirectory: URL? = nil) throws {
        let dir = modelDirectory(baseDirectory: baseDirectory)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }
}
