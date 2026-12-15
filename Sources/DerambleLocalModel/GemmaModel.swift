import CryptoKit
import DerambleCore
import Foundation

/// The cleanup model file: where it lives, and how to fetch it.
public enum GemmaModel {
    public static let name = "Gemma 4 E4B"
    public static let downloadSize = "5.2 GB"

    private static let fileName = "gemma-4-E4B_q4_0-it.gguf"
    private static let bytes = 5_154_941_280
    private static let checksum = "676c35070db6dbe52f93e9c864ee0fba4eddea94b9c875d9cb10daff453fbaee"
    /// Pinned to one revision, so everyone gets the file the cleanup rules were tested with.
    private static let source = URL(
        string: "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/4b4a2c1d584be7264f87aac328a1bc739ce81b6c/\(fileName)")!

    static let folder = AppPaths.models.appending(path: "gemma", directoryHint: .isDirectory)
    static let file = folder.appending(path: fileName)

    public static var isDownloaded: Bool {
        (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == bytes
    }

    public struct DamagedDownload: LocalizedError {
        public var errorDescription: String? { "The download was damaged. Please try again" }
    }

    /// Reports progress from 0 to 1.
    public static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        let temporary = try await Download(progress: progress).run(source)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard try sha256(of: temporary) == checksum else { throw DamagedDownload() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }

    public static func delete() throws {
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
