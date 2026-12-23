import Foundation

public actor OntologyReleaseClient {
    private let session: URLSession
    private static let releaseURL = URL(string: "https://api.github.com/repos/noatgnu/cupcake-webgui/releases/latest")!

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchManifest() async throws -> OntologyManifest {
        let assets = try await fetchLatestReleaseAssets()
        guard let manifestAsset = assets.first(where: { $0.name.hasPrefix("manifest-") }) else {
            throw OntologyReleaseError.manifestAssetNotFound
        }
        let (data, response) = try await session.data(from: manifestAsset.browserDownloadURL)
        try Self.validate(response)
        return try JSONDecoder().decode(OntologyManifest.self, from: data)
    }

    public func assetURL(for table: OntologyManifestTable) async throws -> URL {
        let assets = try await fetchLatestReleaseAssets()
        guard let asset = assets.first(where: { $0.name == table.file }) else {
            throw OntologyReleaseError.tableAssetNotFound(table.file)
        }
        return asset.browserDownloadURL
    }

    public func downloadTable(
        _ table: OntologyManifestTable,
        progress: OntologyImportProgressHandler? = nil
    ) async throws -> Data {
        await progress?(.downloading(received: 0, total: table.compressedBytes))
        let assets = try await fetchLatestReleaseAssets()
        guard let asset = assets.first(where: { $0.name == table.file }) else {
            throw OntologyReleaseError.tableAssetNotFound(table.file)
        }

        let data: Data
        if let progress {
            data = try await downloadWithProgress(from: asset.browserDownloadURL, expectedBytes: table.compressedBytes, progress: progress)
        } else {
            let (body, response) = try await session.data(from: asset.browserDownloadURL)
            try Self.validate(response)
            data = body
        }

        await progress?(.preparing)
        guard let decompressed = GzipDecoder.decode(data) else {
            throw OntologyReleaseError.decompressionFailed(table.file)
        }
        return decompressed
    }

    private func downloadWithProgress(
        from url: URL,
        expectedBytes: Int64,
        progress: OntologyImportProgressHandler
    ) async throws -> Data {
        let (events, continuation) = AsyncThrowingStream<OntologyDownloadEvent, Error>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        let delegate = OntologyDownloadDelegate(expectedBytes: expectedBytes, continuation: continuation)
        let downloadSession = URLSession(configuration: session.configuration, delegate: delegate, delegateQueue: nil)
        defer { downloadSession.invalidateAndCancel() }
        downloadSession.downloadTask(with: url).resume()

        for try await event in events {
            switch event {
            case .progress(let received, let total):
                await progress(.downloading(received: received, total: total))
            case .finished(let data):
                let bytes = Int64(data.count)
                await progress(.downloading(received: bytes, total: bytes))
                return data
            }
        }
        throw CancellationError()
    }

    private func fetchLatestReleaseAssets() async throws -> [GitHubReleaseAsset] {
        let (data, response) = try await session.data(from: Self.releaseURL)
        try Self.validate(response)
        return try JSONDecoder().decode(GitHubRelease.self, from: data).assets
    }

    fileprivate static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw OntologyReleaseError.badResponse(response)
        }
    }
}

private struct GitHubRelease: Decodable {
    let assets: [GitHubReleaseAsset]
}

private struct GitHubReleaseAsset: Decodable {
    let name: String
    let browserDownloadURL: URL

    private enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

public enum OntologyReleaseError: Error {
    case manifestAssetNotFound
    case tableAssetNotFound(String)
    case decompressionFailed(String)
    case badResponse(URLResponse)
}

private enum OntologyDownloadEvent: Sendable {
    case progress(received: Int64, total: Int64)
    case finished(Data)
}

private final class OntologyDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    let expectedBytes: Int64
    let continuation: AsyncThrowingStream<OntologyDownloadEvent, Error>.Continuation

    init(expectedBytes: Int64, continuation: AsyncThrowingStream<OntologyDownloadEvent, Error>.Continuation) {
        self.expectedBytes = expectedBytes
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedBytes
        continuation.yield(.progress(received: totalBytesWritten, total: total))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response else {
            continuation.finish(throwing: URLError(.badServerResponse))
            return
        }
        do {
            try OntologyReleaseClient.validate(response)
            continuation.yield(.finished(try Data(contentsOf: location)))
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        continuation.finish(throwing: error)
    }
}
