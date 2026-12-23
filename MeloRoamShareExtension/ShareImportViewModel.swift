import Foundation
import Observation
import UniformTypeIdentifiers
import MeloRoamCore

struct ShareReceiveRow: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case receiving(Double)
        case received
        case duplicate
        case failed(String)
    }

    let id: UUID
    var filename: String
    var fileSize: Int64?
    var status: Status
}

enum ShareReceivePhase: Equatable {
    case receiving
    case completed
    case partial
    case failed(String?)
}

/// Shared between the main actor and `NSItemProvider` callbacks so a cancelled share stops staging.
/// Registering a staged item and cancelling take the same lock, closing the race where a file is
/// staged just as the user cancels.
private final class ShareStageCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var stagedIDs: [String] = []

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Returns true when the share was already cancelled, so the caller should remove the file.
    func registerStaged(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { return true }
        stagedIDs.append(id)
        return false
    }

    func cancel() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        let ids = stagedIDs
        stagedIDs.removeAll()
        return ids
    }
}

@MainActor
@Observable
final class ShareImportViewModel {
    private(set) var rows: [ShareReceiveRow] = []
    private(set) var phase: ShareReceivePhase = .receiving
    /// For a single file that finishes quickly, avoid flashing the progress screen.
    private(set) var showsProgressScreen = false
    private(set) var completedCount = 0

    @ObservationIgnored private var receiveTask: Task<Void, Never>?
    @ObservationIgnored private var progressRevealTask: Task<Void, Never>?
    @ObservationIgnored private var activeProgressObservation: NSKeyValueObservation?
    @ObservationIgnored private let cancellation = ShareStageCancellation()
    @ObservationIgnored private var activeQueue: ShareImportQueue?

    var totalCount: Int { rows.count }

    var receivedRows: [ShareReceiveRow] {
        rows.filter { $0.status == .received }
    }

    var duplicateRows: [ShareReceiveRow] {
        rows.filter { $0.status == .duplicate }
    }

    var failedRows: [ShareReceiveRow] {
        rows.filter {
            if case .failed = $0.status { return true }
            return false
        }
    }

    var overallProgress: Double {
        guard !rows.isEmpty else { return 0 }
        let sum = rows.reduce(0.0) { partial, row in
            switch row.status {
            case .waiting:
                return partial
            case .receiving(let value):
                return partial + min(max(value, 0.05), 0.95)
            case .received, .duplicate, .failed:
                return partial + 1.0
            }
        }
        return min(max(sum / Double(rows.count), 0), 1)
    }

    func start(providers: [NSItemProvider]) {
        guard receiveTask == nil else { return }

        guard !providers.isEmpty else {
            phase = .failed(SL("No audio files were shared."))
            showsProgressScreen = true
            return
        }

        guard let queue = ShareImportQueue.appGroupQueue() else {
            phase = .failed(SL("MeloRoam’s shared storage couldn’t be opened."))
            showsProgressScreen = true
            return
        }

        activeQueue = queue
        rows = providers.enumerated().map { index, provider in
            let placeholder = Self.initialDisplayName(for: provider, index: index)
            return ShareReceiveRow(id: UUID(), filename: placeholder, fileSize: nil, status: .waiting)
        }

        if providers.count > 1 {
            showsProgressScreen = true
        } else {
            showsProgressScreen = false
            progressRevealTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.phase == .receiving else { return }
                self.showsProgressScreen = true
            }
        }

        receiveTask = Task { [weak self] in
            guard let self else { return }
            await self.runImport(providers: providers, queue: queue)
        }
    }

    func cancel() {
        progressRevealTask?.cancel()
        let ids = cancellation.cancel()
        receiveTask?.cancel()
        guard let queue = activeQueue else { return }
        for id in ids {
            queue.removeItem(id: id)
        }
    }

    private func runImport(providers: [NSItemProvider], queue: ShareImportQueue) async {
        await Task.detached(priority: .utility) {
            queue.cleanupOrphans()
        }.value

        for (index, provider) in providers.enumerated() {
            guard !Task.isCancelled else { return }
            let rowID = rows[index].id
            updateRow(rowID) { $0.status = .receiving(0.1) }

            let outcome = await stageProvider(provider, rowID: rowID, queue: queue)
            guard !Task.isCancelled, !cancellation.isCancelled else {
                if case .staged(let item) = outcome {
                    queue.removeItem(id: item.id)
                }
                return
            }

            switch outcome {
            case .staged(let item):
                updateRow(rowID) {
                    $0.filename = item.originalFilename
                    $0.fileSize = item.fileSize
                    $0.status = .received
                }
            case .duplicate(let filename, let size):
                updateRow(rowID) {
                    $0.filename = filename
                    if let size { $0.fileSize = size }
                    $0.status = .duplicate
                }
            case .failed(let filename, let reason):
                updateRow(rowID) {
                    if let filename, !filename.isEmpty { $0.filename = filename }
                    $0.status = .failed(reason)
                }
            case .cancelled:
                return
            }
            completedCount = index + 1
        }

        progressRevealTask?.cancel()
        finalizePhase()
    }

    private func finalizePhase() {
        let received = receivedRows.count
        let duplicates = duplicateRows.count
        let failed = failedRows.count

        if received > 0 && failed == 0 && duplicates == 0 {
            phase = .completed
        } else if received > 0 {
            phase = .partial
        } else if duplicates > 0 && failed == 0 {
            phase = .partial
        } else {
            let reason: String?
            if failedRows.count == 1, case .failed(let msg) = failedRows[0].status {
                reason = msg
            } else {
                reason = nil
            }
            phase = .failed(reason)
        }
    }

    private func updateRow(_ id: UUID, mutate: (inout ShareReceiveRow) -> Void) {
        guard let idx = rows.firstIndex(where: { $0.id == id }) else { return }
        mutate(&rows[idx])
    }

    private enum ProviderStageResult: Sendable {
        case staged(ShareImportItem)
        case duplicate(filename: String, size: Int64?)
        case failed(filename: String?, reason: String)
        case cancelled
    }

    private func stageProvider(
        _ provider: NSItemProvider, rowID: UUID, queue: ShareImportQueue
    ) async -> ProviderStageResult {
        guard let typeIdentifier = Self.preferredTypeIdentifier(for: provider) else {
            return .failed(
                filename: provider.suggestedName,
                reason: SL("Unsupported format. Supported: MP3, AAC, M4A, ALAC, FLAC, WAV, AIFF, Ogg Vorbis / Opus."))
        }

        let suggestedName = provider.suggestedName
        let cancellation = self.cancellation
        defer {
            activeProgressObservation?.invalidate()
            activeProgressObservation = nil
        }
        return await withCheckedContinuation { continuation in
            let progress = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                if cancellation.isCancelled {
                    continuation.resume(returning: .cancelled)
                    return
                }
                if let error {
                    continuation.resume(
                        returning: .failed(filename: suggestedName, reason: error.localizedDescription))
                    return
                }
                guard let url else {
                    continuation.resume(
                        returning: .failed(filename: suggestedName, reason: SL("The shared file couldn’t be read.")))
                    return
                }

                let resolvedName = Self.resolveFilename(
                    suggestedName: suggestedName,
                    url: url,
                    typeIdentifier: typeIdentifier
                )
                if cancellation.isCancelled {
                    continuation.resume(returning: .cancelled)
                    return
                }

                do {
                    let result = try queue.stageFile(from: url, originalFilename: resolvedName)
                    switch result {
                    case .staged(let item):
                        if cancellation.registerStaged(item.id) {
                            queue.removeItem(id: item.id)
                            continuation.resume(returning: .cancelled)
                        } else {
                            continuation.resume(returning: .staged(item))
                        }
                    case .duplicateInQueue(let existing):
                        let size =
                            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?
                            .int64Value
                        let outcome: ProviderStageResult =
                            cancellation.isCancelled
                            ? .cancelled : .duplicate(filename: existing, size: size)
                        continuation.resume(returning: outcome)
                    }
                } catch let queueError as ShareImportQueueError {
                    continuation.resume(
                        returning: .failed(filename: resolvedName, reason: Self.errorMessage(for: queueError)))
                } catch {
                    continuation.resume(
                        returning: .failed(filename: resolvedName, reason: error.localizedDescription))
                }
            }

            activeProgressObservation = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] prog, _ in
                let fraction = prog.fractionCompleted
                Task { @MainActor [weak self] in
                    self?.updateRow(rowID) { row in
                        if case .receiving = row.status {
                            row.status = .receiving(fraction)
                        }
                    }
                }
            }
        }
    }

    private nonisolated static func preferredTypeIdentifier(for provider: NSItemProvider) -> String? {
        let identifiers = provider.registeredTypeIdentifiers
        if let specificAudio = identifiers.first(where: { id in
            guard let ut = UTType(id) else { return false }
            return ut.conforms(to: .audio) && ut != .audio
        }) {
            return specificAudio
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.audio.identifier) {
            return UTType.audio.identifier
        }
        if let known = identifiers.first(where: { ShareImportFormat.inferredExtension(fromUTTypeIdentifier: $0) != nil }) {
            return known
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return UTType.fileURL.identifier
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) {
            return UTType.data.identifier
        }
        return nil
    }

    private nonisolated static func initialDisplayName(for provider: NSItemProvider, index: Int) -> String {
        if let name = provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return SL("Audio file \(index + 1)")
    }

    private nonisolated static func resolveFilename(
        suggestedName: String?, url: URL, typeIdentifier: String
    ) -> String {
        let urlName = url.lastPathComponent
        let urlExt = ShareImportFormat.normalizedExtension(of: urlName)

        if let suggested = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines), !suggested.isEmpty {
            let suggestedExt = ShareImportFormat.normalizedExtension(of: suggested)
            if !suggestedExt.isEmpty {
                return suggested
            }
            if !urlExt.isEmpty {
                return "\(suggested).\(urlExt)"
            }
            if let inferred = ShareImportFormat.inferredExtension(fromUTTypeIdentifier: typeIdentifier) {
                return "\(suggested).\(inferred)"
            }
            return suggested
        }

        if !urlExt.isEmpty {
            return urlName
        }
        if let inferred = ShareImportFormat.inferredExtension(fromUTTypeIdentifier: typeIdentifier) {
            return "\(urlName).\(inferred)"
        }
        return urlName
    }

    private nonisolated static func errorMessage(for error: ShareImportQueueError) -> String {
        switch error {
        case .containerUnavailable:
            return SL("MeloRoam’s shared storage couldn’t be opened.")
        case .unsupportedFormat:
            return SL("Unsupported format. Supported: MP3, AAC, M4A, ALAC, FLAC, WAV, AIFF, Ogg Vorbis / Opus.")
        case .insufficientStorage:
            return SL("Not enough storage space on this iPhone.")
        case .emptyFile:
            return SL("This file is empty and can’t be imported.")
        case .readFailed:
            return SL("This file couldn’t be read.")
        case .manifestCorrupted:
            return SL("MeloRoam’s shared storage couldn’t be opened.")
        }
    }
}
