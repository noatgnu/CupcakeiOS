import CBZip2
import Foundation

public enum BenchWakeWordSensitivity: String, CaseIterable, Identifiable, Codable, Sendable {
    case quietRoom
    case normalLab
    case noisyLab

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .quietRoom: "Quiet Room"
        case .normalLab: "Normal Lab"
        case .noisyLab: "Noisy Fume Hood"
        }
    }

    public var keywordsScore: Float {
        switch self {
        case .quietRoom: 2.0
        case .normalLab: 1.5
        case .noisyLab: 1.2
        }
    }

    public var keywordsThreshold: Float {
        switch self {
        case .quietRoom: 0.20
        case .normalLab: 0.25
        case .noisyLab: 0.35
        }
    }
}

public enum BenchWakeWordTokenizer {
    public static func loadVocab(from tokensText: String) -> Set<String> {
        var vocab: Set<String> = []
        for rawLine in tokensText.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if let token = trimmed.split(whereSeparator: \.isWhitespace).first {
                vocab.insert(String(token))
            }
        }
        return vocab
    }

    public static func normalizePhrase(_ phrase: String) -> String {
        let filtered = phrase.uppercased().map { char -> Character in
            if char >= "A" && char <= "Z" {
                return char
            }
            return " "
        }
        return String(filtered)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    public static func tokenize(phrase: String, vocab: Set<String>) -> String {
        let normalized = normalizePhrase(phrase)
        guard !normalized.isEmpty else { return "" }
        var pieces: [String] = []
        for word in normalized.split(separator: " ") {
            let chars = Array("▁" + word)
            var index = 0
            while index < chars.count {
                var matched: String?
                var end = chars.count
                while end > index {
                    let candidate = String(chars[index..<end])
                    if vocab.contains(candidate) {
                        matched = candidate
                        break
                    }
                    end -= 1
                }
                if let matched {
                    pieces.append(matched)
                    index = end
                } else {
                    index += 1
                }
            }
        }
        return pieces.joined(separator: " ")
    }

    public static func buildKeywordsFileContent(
        phrases: [String],
        vocab: Set<String>,
        sensitivity: BenchWakeWordSensitivity
    ) -> String {
        let score = String(format: "%.2f", sensitivity.keywordsScore)
        let threshold = String(format: "%.2f", sensitivity.keywordsThreshold)
        var lines: [String] = []
        for rawPhrase in phrases {
            let normalized = normalizePhrase(rawPhrase)
            guard !normalized.isEmpty else { continue }
            let tokenized = tokenize(phrase: normalized, vocab: vocab)
            guard !tokenized.isEmpty else { continue }
            lines.append("\(tokenized) :\(score) #\(threshold) @\(normalized)")
        }
        return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
    }
}

public enum BenchWakeWordArchiveError: LocalizedError, Sendable {
    case bzip2InitFailed(Int32)
    case bzip2DecompressFailed(Int32)
    case missingExpectedFiles([String])

    public var errorDescription: String? {
        switch self {
        case .bzip2InitFailed(let code):
            "Could not initialize bzip2 decompressor (code \(code))."
        case .bzip2DecompressFailed(let code):
            "Could not decompress wake-word model archive (code \(code))."
        case .missingExpectedFiles(let files):
            "Wake-word archive was missing required files: \(files.joined(separator: ", "))."
        }
    }
}

public enum BenchWakeWordTarBz2Extractor {
    public static func decompressBZip2(data: Data) throws -> Data {
        var stream = bz_stream()
        let initStatus = BZ2_bzDecompressInit(&stream, 0, 0)
        guard initStatus == BZ_OK else {
            throw BenchWakeWordArchiveError.bzip2InitFailed(initStatus)
        }
        defer { BZ2_bzDecompressEnd(&stream) }

        var output = Data()
        let chunkSize = 65_536
        var outBuffer = [UInt8](repeating: 0, count: chunkSize)

        try data.withUnsafeBytes { rawIn in
            guard let baseIn = rawIn.baseAddress?.assumingMemoryBound(to: CChar.self) else {
                return
            }
            stream.next_in = UnsafeMutablePointer(mutating: baseIn)
            stream.avail_in = UInt32(rawIn.count)

            while true {
                let status: Int32 = outBuffer.withUnsafeMutableBytes { rawOut in
                    let baseOut = rawOut.baseAddress!.assumingMemoryBound(to: CChar.self)
                    stream.next_out = baseOut
                    stream.avail_out = UInt32(chunkSize)
                    return BZ2_bzDecompress(&stream)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: outBuffer[0..<produced])
                }
                if status == BZ_STREAM_END {
                    break
                }
                if status != BZ_OK {
                    throw BenchWakeWordArchiveError.bzip2DecompressFailed(status)
                }
            }
        }

        return output
    }

    public static func extractFiles(
        fromTarData tarData: Data,
        matchingBasenames: Set<String>,
        to destinationDirectory: URL
    ) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        var extracted: Set<String> = []
        var offset = 0
        let total = tarData.count
        var pendingLongName: String?

        while offset + 512 <= total {
            let header = tarData[offset..<(offset + 512)]
            if header.allSatisfy({ $0 == 0 }) {
                break
            }
            let name = parseTarString(header, start: 0, length: 100)
            let sizeString = parseTarString(header, start: 124, length: 12)
            let typeFlag = header[header.startIndex + 156]
            let prefix = parseTarString(header, start: 345, length: 155)
            let headerPath = prefix.isEmpty ? name : "\(prefix)/\(name)"
            let fileSize = Int(sizeString.trimmingCharacters(in: .whitespaces), radix: 8) ?? 0
            offset += 512

            if typeFlag == UInt8(ascii: "L") || typeFlag == UInt8(ascii: "x"), fileSize >= 0, offset + fileSize <= total {
                let body = tarData[offset..<(offset + fileSize)]
                pendingLongName = typeFlag == UInt8(ascii: "L") ? longName(from: body) : paxPath(from: body) ?? pendingLongName
                offset += ((fileSize + 511) / 512) * 512
                continue
            }
            let fullPath = pendingLongName ?? headerPath
            pendingLongName = nil

            let isRegularFile = typeFlag == 0 || typeFlag == UInt8(ascii: "0")
            if isRegularFile && fileSize >= 0 && offset + fileSize <= total {
                let basename = URL(fileURLWithPath: fullPath).lastPathComponent
                if matchingBasenames.contains(basename) {
                    let fileData = tarData[offset..<(offset + fileSize)]
                    let targetURL = destinationDirectory.appendingPathComponent(basename)
                    try fileData.write(to: targetURL, options: .atomic)
                    extracted.insert(basename)
                }
            }

            let paddedSize = ((fileSize + 511) / 512) * 512
            offset += paddedSize
        }

        let missing = matchingBasenames.subtracting(extracted)
        if !missing.isEmpty {
            throw BenchWakeWordArchiveError.missingExpectedFiles(missing.sorted())
        }
    }

    static func longName(from body: Data) -> String {
        let bytes = body.prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func paxPath(from body: Data) -> String? {
        let text = String(decoding: body, as: UTF8.self)
        for record in text.split(separator: "\n") {
            guard let space = record.firstIndex(of: " ") else { continue }
            let field = record[record.index(after: space)...]
            if field.hasPrefix("path=") {
                return String(field.dropFirst(5))
            }
        }
        return nil
    }

    public static func extractFiles(
        fromTarBz2 archiveURL: URL,
        matchingBasenames: Set<String>,
        to destinationDirectory: URL
    ) throws {
        let compressed = try Data(contentsOf: archiveURL)
        let tarData = try decompressBZip2(data: compressed)
        try extractFiles(fromTarData: tarData, matchingBasenames: matchingBasenames, to: destinationDirectory)
    }

    private static func parseTarString(_ header: Data, start: Int, length: Int) -> String {
        let slice = header[(header.startIndex + start)..<(header.startIndex + start + length)]
        let bytes = slice.prefix(while: { $0 != 0 })
        return String(decoding: bytes, as: UTF8.self)
    }
}
