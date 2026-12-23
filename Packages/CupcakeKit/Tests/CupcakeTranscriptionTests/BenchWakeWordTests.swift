import CupcakeTranscription
import Foundation
import Testing

struct BenchWakeWordTests {
    @Test
    func tokenizesHeyCupcakeAgainstGigaSpeechVocab() {
        let sampleTokens = """
        <blk> 0
        ▁HE 49
        Y 12
        ▁C 30
        U 31
        P 32
        CA 33
        KE 214
        ▁WORLD 99
        """
        let vocab = BenchWakeWordTokenizer.loadVocab(from: sampleTokens)
        let tokenized = BenchWakeWordTokenizer.tokenize(phrase: "Hey, Cupcake!", vocab: vocab)
        #expect(tokenized == "▁HE Y ▁C U P CA KE")
    }

    @Test
    func buildsKeywordsFileWithSensitivityThresholds() {
        let vocab: Set<String> = ["▁HE", "Y", "▁C", "U", "P", "CA", "KE"]
        let content = BenchWakeWordTokenizer.buildKeywordsFileContent(
            phrases: ["Hey Cupcake"],
            vocab: vocab,
            sensitivity: .noisyLab
        )
        #expect(content == "▁HE Y ▁C U P CA KE :1.20 #0.35 @HEY CUPCAKE\n")
    }

    @Test
    func extractsRequestedFilesFromPosixTarData() throws {
        let payload = Data("hello tokens\n".utf8)
        var tar = Data(count: 512)
        let nameBytes = Array("model-dir/tokens.txt".utf8)
        tar.replaceSubrange(0..<nameBytes.count, with: nameBytes)
        let octalSize = String(format: "%011o", payload.count)
        let sizeBytes = Array(octalSize.utf8)
        tar.replaceSubrange(124..<(124 + sizeBytes.count), with: sizeBytes)
        tar[156] = UInt8(ascii: "0")
        tar.append(payload)
        let padding = (512 - (payload.count % 512)) % 512
        tar.append(Data(count: padding))
        tar.append(Data(count: 1024))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake_tar_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try BenchWakeWordTarBz2Extractor.extractFiles(
            fromTarData: tar,
            matchingBasenames: ["tokens.txt"],
            to: tempDir
        )
        let extracted = try String(contentsOf: tempDir.appendingPathComponent("tokens.txt"), encoding: .utf8)
        #expect(extracted == "hello tokens\n")
    }

    private func tarEntry(name: String, type: Character, payload: Data) -> Data {
        var header = Data(count: 512)
        let nameBytes = Array(name.utf8.prefix(100))
        header.replaceSubrange(0..<nameBytes.count, with: nameBytes)
        let sizeBytes = Array(String(format: "%011o", payload.count).utf8)
        header.replaceSubrange(124..<(124 + sizeBytes.count), with: sizeBytes)
        header[156] = type.asciiValue!
        var entry = header + payload
        entry.append(Data(count: (512 - (payload.count % 512)) % 512))
        return entry
    }

    @Test
    func extractsFilesWhosePathsAreLongerThanTheTarNameField() throws {
        let directory = String(repeating: "d", count: 60)
        let longPath = "\(directory)/encoder-epoch-12-avg-2-chunk-16-left-64.int8.onnx"
        let paxPath = "\(directory)/joiner-epoch-12-avg-2-chunk-16-left-64.int8.onnx"
        let paxRecord = "path=\(paxPath)\n"
        let paxLine = "\(paxRecord.utf8.count + 4) \(paxRecord)"
        var tar = tarEntry(name: "././@LongLink", type: "L", payload: Data((longPath + "\0").utf8))
        tar += tarEntry(name: String(longPath.prefix(100)), type: "0", payload: Data("encoder".utf8))
        tar += tarEntry(name: "PaxHeader", type: "x", payload: Data(paxLine.utf8))
        tar += tarEntry(name: String(paxPath.prefix(100)), type: "0", payload: Data("joiner".utf8))
        tar += tarEntry(name: "\(directory)/tokens.txt", type: "0", payload: Data("tokens".utf8))
        tar.append(Data(count: 1024))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake_tar_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try BenchWakeWordTarBz2Extractor.extractFiles(
            fromTarData: tar,
            matchingBasenames: [
                "encoder-epoch-12-avg-2-chunk-16-left-64.int8.onnx",
                "joiner-epoch-12-avg-2-chunk-16-left-64.int8.onnx",
                "tokens.txt",
            ],
            to: tempDir
        )
        let encoder = try String(contentsOf: tempDir.appendingPathComponent("encoder-epoch-12-avg-2-chunk-16-left-64.int8.onnx"), encoding: .utf8)
        let joiner = try String(contentsOf: tempDir.appendingPathComponent("joiner-epoch-12-avg-2-chunk-16-left-64.int8.onnx"), encoding: .utf8)
        #expect(encoder == "encoder")
        #expect(joiner == "joiner")
    }
}
