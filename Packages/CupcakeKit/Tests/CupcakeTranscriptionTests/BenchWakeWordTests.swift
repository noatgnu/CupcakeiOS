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
}
