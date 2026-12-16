import FluidAudio
import Foundation
import DerambleCore

/// Runs Parakeet Ultra on the Neural Engine. Loads on first use and unloads after a spell of inactivity.
public actor Transcriber {
    public enum Status: Equatable, Sendable {
        case unloaded
        case downloading(Double)
        case loading
        case ready
        case failed(String)
    }

    /// Enough to recover most names. Any more and "let that sink in" starts to come out as "sync".
    private static let vocabularyWeight: Float = 4

    private let modelDirectory: URL
    private let idleLimit: Duration
    private let onStatus: @Sendable (Status) -> Void

    private var loading: Task<AsrManager, any Error>?
    private var unloadTimer: Task<Void, Never>?
    private var activeUses = 0

    public init(
        modelsDirectory: URL = AppPaths.models,
        idleLimit: Duration = .seconds(600),
        onStatus: @escaping @Sendable (Status) -> Void = { _ in }
    ) {
        // FluidAudio names the final folder itself, so this has to match its name.
        self.modelDirectory = modelsDirectory.appending(path: "parakeet-ultra", directoryHint: .isDirectory)
        self.idleLimit = idleLimit
        self.onStatus = onStatus
    }

    public nonisolated var isDownloaded: Bool {
        AsrModels.modelsExist(at: modelDirectory, version: .ultra)
    }

    /// Loads the model if needed, downloading it the first time.
    public func prepare() async throws {
        beginUse()
        defer { endUse() }
        _ = try await loadedManager()
    }

    /// Transcribes 16 kHz mono samples. When a sound is unclear, the model leans towards words in `vocabulary`.
    public func transcribe(_ samples: [Float], vocabulary: [String] = []) async throws -> String {
        beginUse()
        defer { endUse() }
        let manager = try await loadedManager()
        await manager.setCustomVocabulary(vocabulary.map { CustomVocabularyTerm(text: $0, weight: Self.vocabularyWeight) })
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(Self.padded(Loudness.prepared(samples)), decoderState: &state, language: .english)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parakeet rejects very short clips, so a quick "yep" is padded with silence to one second.
    private static func padded(_ samples: [Float]) -> [Float] {
        samples.count >= 16_000 ? samples : samples + [Float](repeating: 0, count: 16_000 - samples.count)
    }

    private func loadedManager() async throws -> AsrManager {
        if let loading { return try await loading.value }
        let directory = modelDirectory
        let report = onStatus
        report(.loading)
        let task = Task {
            let alreadyDownloaded = isDownloaded
            let models = try await AsrModels.downloadAndLoad(to: directory, version: .ultra) { progress in
                if !alreadyDownloaded, case .downloading = progress.phase {
                    report(.downloading(progress.fractionCompleted))
                }
            }
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            return manager
        }
        loading = task
        do {
            let manager = try await task.value
            report(.ready)
            return manager
        } catch {
            loading = nil
            report(.failed(error.localizedDescription))
            throw error
        }
    }

    private func beginUse() {
        activeUses += 1
        unloadTimer?.cancel()
        unloadTimer = nil
    }

    private func endUse() {
        activeUses -= 1
        guard activeUses == 0, loading != nil else { return }
        let limit = idleLimit
        unloadTimer = Task { [weak self] in
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            await self?.unloadIfIdle()
        }
    }

    private func unloadIfIdle() async {
        guard activeUses == 0, let task = loading else { return }
        loading = nil
        if let manager = try? await task.value { await manager.cleanup() }
        onStatus(.unloaded)
    }
}
