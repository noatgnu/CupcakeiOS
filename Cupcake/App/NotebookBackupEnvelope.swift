import CommonCrypto
import CryptoKit
import Foundation
import Security

nonisolated enum NotebookBackupEnvelope {
    private static let magic = Data("CUPCAKEB".utf8)
    private static let version: UInt8 = 1
    private static let rounds: UInt32 = 600_000
    private static let allowedRounds: ClosedRange<UInt32> = 600_000...2_000_000
    private static let chunkSize = 1_048_576
    private static let tagSize = 16
    static let maximumPayloadBytes: UInt64 = 64 * 1024 * 1024 * 1024

    enum Failure: Error, Equatable {
        case invalidPassphrase
        case randomGenerationFailed
        case keyDerivationFailed
        case unsupportedFormat
        case malformedFile
        case authenticationFailed
        case sizeLimitExceeded
    }

    static func encrypt(from source: URL, to destination: URL, passphrase: String) throws {
        let header = try Header(bytes: magic + Data([version]) + encode(rounds) + randomBytes(24))
        let key = try header.key(passphrase: passphrase)
        try transform(from: source, to: destination) { input, output in
            try output.write(contentsOf: header.bytes)
            var index: UInt32 = 0
            var remaining = maximumPayloadBytes
            while true {
                try Task.checkCancellation()
                let plaintext = try read(input, count: chunkSize)
                guard UInt64(plaintext.count) <= remaining else { throw Failure.sizeLimitExceeded }
                remaining -= UInt64(plaintext.count)
                let length = encode(UInt32(plaintext.count))
                let frame = try AES.GCM.seal(
                    plaintext, using: key, nonce: header.nonce(index),
                    authenticating: header.bytes + encode(index) + length
                )
                try output.write(contentsOf: length + frame.ciphertext + frame.tag)
                if plaintext.isEmpty { return }
                guard index < UInt32.max else { throw Failure.sizeLimitExceeded }
                index += 1
            }
        }
    }

    static func decrypt(
        from source: URL, to destination: URL, passphrase: String, maximumPlaintextBytes: UInt64
    ) throws {
        try transform(from: source, to: destination) { input, output in
            let header = try Header(bytes: readExactly(input, count: Header.size))
            let key = try header.key(passphrase: passphrase)
            var index: UInt32 = 0
            var remaining = min(maximumPlaintextBytes, maximumPayloadBytes)
            var sawShortChunk = false
            while true {
                try Task.checkCancellation()
                let encodedLength = try readExactly(input, count: 4)
                let length = Int(decode(encodedLength))
                guard length <= chunkSize, !sawShortChunk || length == 0 else { throw Failure.malformedFile }
                guard UInt64(length) <= remaining else { throw Failure.sizeLimitExceeded }
                let ciphertext = try readExactly(input, count: length)
                let tag = try readExactly(input, count: tagSize)
                let nonce = try header.nonce(index)
                let frame = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
                let plaintext: Data
                do {
                    plaintext = try AES.GCM.open(frame, using: key, authenticating: header.bytes + encode(index) + encodedLength)
                } catch {
                    throw Failure.authenticationFailed
                }
                if length == 0 {
                    guard try read(input, count: 1).isEmpty else { throw Failure.malformedFile }
                    return
                }
                try output.write(contentsOf: plaintext)
                remaining -= UInt64(length)
                sawShortChunk = length < chunkSize
                guard index < UInt32.max else { throw Failure.sizeLimitExceeded }
                index += 1
            }
        }
    }

    private struct Header {
        static let size = 37
        let bytes: Data
        let rounds: UInt32

        init(bytes: Data) throws {
            guard bytes.count == Self.size, bytes.prefix(8) == magic, bytes[8] == version else {
                throw Failure.unsupportedFormat
            }
            let rounds = decode(bytes[9..<13])
            guard allowedRounds.contains(rounds) else { throw Failure.unsupportedFormat }
            self.bytes = bytes
            self.rounds = rounds
        }

        func nonce(_ index: UInt32) throws -> AES.GCM.Nonce {
            try AES.GCM.Nonce(data: bytes.suffix(8) + encode(index))
        }

        func key(passphrase: String) throws -> SymmetricKey {
            let password = Data(passphrase.precomposedStringWithCanonicalMapping.utf8)
            guard (1...1024).contains(password.count) else { throw Failure.invalidPassphrase }
            let salt = Data(bytes[13..<29])
            var derived = Data(count: 32)
            let status = password.withUnsafeBytes { passwordBytes in
                salt.withUnsafeBytes { saltBytes in
                    derived.withUnsafeMutableBytes { keyBytes in
                        CCKeyDerivationPBKDF(
                            CCPBKDFAlgorithm(kCCPBKDF2),
                            passwordBytes.baseAddress?.assumingMemoryBound(to: Int8.self), passwordBytes.count,
                            saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), saltBytes.count,
                            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                            keyBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), keyBytes.count
                        )
                    }
                }
            }
            defer { derived.resetBytes(in: 0..<derived.count) }
            guard status == kCCSuccess else { throw Failure.keyDerivationFailed }
            return HKDF<SHA256>.deriveKey(
                inputKeyMaterial: SymmetricKey(data: derived),
                info: Data("Cupcake notebook backup v1".utf8),
                outputByteCount: 32
            )
        }
    }

    private static func randomBytes(_ count: Int) throws -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { buffer in
            guard let address = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, address)
        }
        guard status == errSecSuccess else { throw Failure.randomGenerationFailed }
        return bytes
    }

    private static func read(_ file: FileHandle, count: Int) throws -> Data {
        var bytes = Data()
        while bytes.count < count,
              let next = try file.read(upToCount: count - bytes.count), !next.isEmpty {
            bytes.append(next)
        }
        return bytes
    }

    private static func readExactly(_ file: FileHandle, count: Int) throws -> Data {
        let bytes = try read(file, count: count)
        guard bytes.count == count else { throw Failure.malformedFile }
        return bytes
    }

    private static func encode(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static func decode(_ bytes: Data) -> UInt32 {
        bytes.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func transform(
        from source: URL, to destination: URL, _ work: (FileHandle, FileHandle) throws -> Void
    ) throws {
        let files = FileManager.default
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".cupcake-\(UUID().uuidString)")
        guard files.createFile(atPath: staging.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? files.removeItem(at: staging) }

        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: staging)
        defer { try? output.close() }
        try work(input, output)
        try Task.checkCancellation()
        try output.synchronize()
        try output.close()
        try files.moveItem(at: staging, to: destination)
    }
}
