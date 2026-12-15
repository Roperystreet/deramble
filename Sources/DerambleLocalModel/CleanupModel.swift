import CryptoKit
import DerambleCore
import Foundation

/// The models that can tidy dictation on this Mac: what they are, where they live, and how to fetch them.
public enum CleanupModel: CaseIterable, Sendable {
    /// Best results, but needs a lot of memory.
    case full
    /// Built only for tidying dictation. Quick and small, with `LightTidy` covering what it can't do.
    case light

    public var name: String {
        switch self {
        case .full: "Gemma 4 E4B"
        case .light: "Cleanup 1 by Spokenly"
        }
    }

    public var downloadSize: String {
        switch self {
        case .full: "5.2 GB"
        case .light: "640 MB"
        }
    }

    /// Measured while tidying, with the model's file counted.
    public var memory: String {
        switch self {
        case .full: "6 GB"
        case .light: "1.3 GB"
        }
    }

    private var fileName: String {
        switch self {
        case .full: "gemma-4-E4B_q4_0-it.gguf"
        case .light: "cleanup-1-q8_0.gguf"
        }
    }

    private var bytes: Int {
        switch self {
        case .full: 5_154_941_280
        case .light: 639_442_784
        }
    }

    private var checksum: String {
        switch self {
        case .full: "676c35070db6dbe52f93e9c864ee0fba4eddea94b9c875d9cb10daff453fbaee"
        case .light: "66509e0fe1578d2ac4b0773c79a6c83e8d6f218618dfe11e4532beacd999b6e8"
        }
    }

    /// Pinned to one revision, so everyone gets the file the cleanup rules were tested with.
    private var source: URL {
        let revision =
            switch self {
            case .full: "google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/4b4a2c1d584be7264f87aac328a1bc739ce81b6c"
            case .light: "spokenly/cleanup-1-gguf/resolve/79936c95e5c0ea9162ae7a435e64cb3127020e36"
            }
        return URL(string: "https://huggingface.co/\(revision)/\(fileName)")!
    }

    private var folder: URL {
        AppPaths.models.appending(path: self == .full ? "gemma" : "cleanup-1", directoryHint: .isDirectory)
    }
    var file: URL { folder.appending(path: fileName) }

    public var isDownloaded: Bool {
        (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == bytes
    }

    /// The best model that is ready to use.
    public static var bestDownloaded: CleanupModel? { allCases.first(where: \.isDownloaded) }

    public struct DamagedDownload: LocalizedError {
        public var errorDescription: String? { "The download was damaged. Please try again" }
    }

    /// Reports progress from 0 to 1.
    public func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        let temporary = try await Download(progress: progress).run(source)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard try Self.sha256(of: temporary) == checksum else { throw DamagedDownload() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }

    public func delete() throws {
        try FileManager.default.removeItem(at: file)
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 8 << 20), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private final class Download: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<URL, any Error>?
    private var result: Result<URL, any Error> = .failure(URLError(.unknown))

    init(progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
    }

    func run(_ url: URL) async throws -> URL {
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                continuation = $0
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData written: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The file disappears when this returns, so move it somewhere that lasts.
        let kept = FileManager.default.temporaryDirectory.appending(path: "deramble-\(UUID()).gguf")
        result = Result {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try FileManager.default.moveItem(at: location, to: kept)
            return kept
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        continuation?.resume(with: error.map { .failure($0) } ?? result)
        continuation = nil
    }
}
