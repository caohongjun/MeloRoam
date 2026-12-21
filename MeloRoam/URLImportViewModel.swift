import Foundation
import Observation
import UIKit
import MeloRoamCore

enum DownloadTaskError: LocalizedError {
    case cancelled
    case httpStatus(Int)
    case nonAudioContent
    case missingFile
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            L("Download cancelled.")
        case .httpStatus(let code):
            L("Server returned an error (HTTP \(code)).")
        case .nonAudioContent:
            L("This link doesn’t point to a direct audio file.")
        case .missingFile:
            L("The downloaded file couldn’t be saved.")
        case .transport(let message):
            message
        }
    }
}

struct DownloadedFileResult: Sendable {
    let tempURL: URL
    let response: HTTPURLResponse?
    let fileSize: Int64
}

/// Streams a remote file to disk via `URLSessionDownloadTask`, reporting byte progress and
/// supporting immediate cancellation without holding file data in memory.
final class StreamingFileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var continuation: CheckedContinuation<DownloadedFileResult, Error>?
    private var onProgress: (@Sendable (Int64, Int64, HTTPURLResponse?) -> Void)?
    private var rejectNonAudioContentType = false
    private var rejectedError: Error?
    private var destinationFilenameHint: String?

    func download(
        request: URLRequest,
        filenameHint: String? = nil,
        rejectNonAudioContentType: Bool = false,
        onProgress: @escaping @Sendable (Int64, Int64, HTTPURLResponse?) -> Void
    ) async throws -> DownloadedFileResult {
        cancel()

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.waitsForConnectivity = false

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let newSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
                let newTask = newSession.downloadTask(with: request)

                lock.lock()
                self.session = newSession
                self.task = newTask
                self.continuation = continuation
                self.onProgress = onProgress
                self.rejectNonAudioContentType = rejectNonAudioContentType
                self.rejectedError = nil
                self.destinationFilenameHint = filenameHint
                lock.unlock()

                if Task.isCancelled {
                    cancel()
                } else {
                    newTask.resume()
                }
            }
        } onCancel: { [weak self] in
            self?.cancel()
        }
    }

    func cancel() {
        lock.lock()
        let currentTask = task
        let currentSession = session
        task = nil
        session = nil
        onProgress = nil
        let pending = continuation
        continuation = nil
        lock.unlock()

        currentTask?.cancel()
        currentSession?.invalidateAndCancel()
        pending?.resume(throwing: DownloadTaskError.cancelled)
    }

    private func finish(with result: Result<DownloadedFileResult, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let currentSession = session
        session = nil
        task = nil
        onProgress = nil
        lock.unlock()

        currentSession?.finishTasksAndInvalidate()
        if let pending {
            pending.resume(with: result)
        } else if case .success(let file) = result {
            // Cancellation may have won the race with the final move to temporary storage.
            try? FileManager.default.removeItem(at: file.tempURL)
        }
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let httpResponse = downloadTask.response as? HTTPURLResponse

        lock.lock()
        let checkContentType = rejectNonAudioContentType
        let alreadyRejected = rejectedError != nil
        let progressCallback = onProgress
        lock.unlock()

        if !alreadyRejected, let httpResponse {
            if !(200..<300).contains(httpResponse.statusCode) {
                lock.lock()
                rejectedError = DownloadTaskError.httpStatus(httpResponse.statusCode)
                lock.unlock()
                downloadTask.cancel()
                return
            }
            if checkContentType {
                let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")
                if URLImportHelper.isObviouslyNonAudio(contentType: contentType) {
                    lock.lock()
                    rejectedError = DownloadTaskError.nonAudioContent
                    lock.unlock()
                    downloadTask.cancel()
                    return
                }
            }
        }

        progressCallback?(totalBytesWritten, totalBytesExpectedToWrite, httpResponse)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let httpResponse = downloadTask.response as? HTTPURLResponse
        if let httpResponse, !(200..<300).contains(httpResponse.statusCode) {
            finish(with: .failure(DownloadTaskError.httpStatus(httpResponse.statusCode)))
            return
        }

        lock.lock()
        let checkContentType = rejectNonAudioContentType
        let hint = destinationFilenameHint
        lock.unlock()

        if checkContentType, let httpResponse {
            let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")
            if URLImportHelper.isObviouslyNonAudio(contentType: contentType) {
                finish(with: .failure(DownloadTaskError.nonAudioContent))
                return
            }
        }

        let ext: String = {
            if let hint {
                let hintExt = (hint as NSString).pathExtension.lowercased()
                if !hintExt.isEmpty { return hintExt }
            }
            if let url = downloadTask.originalRequest?.url {
                let resolved = URLImportHelper.resolveFilename(
                    url: url,
                    suggestedFilename: httpResponse?.suggestedFilename,
                    contentDisposition: httpResponse?.value(forHTTPHeaderField: "Content-Disposition"),
                    contentType: httpResponse?.value(forHTTPHeaderField: "Content-Type")
                )
                if !resolved.fileExtension.isEmpty { return resolved.fileExtension }
            }
            return "tmp"
        }()

        let tempName = "meloroam-dl-\(UUID().uuidString).\(ext)"
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(tempName)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
            let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            finish(
                with: .success(DownloadedFileResult(tempURL: destination, response: httpResponse, fileSize: fileSize)))
        } catch {
            try? FileManager.default.removeItem(at: destination)
            finish(with: .failure(DownloadTaskError.missingFile))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }

        lock.lock()
        let customRejection = rejectedError
        lock.unlock()

        if let customRejection {
            finish(with: .failure(customRejection))
            return
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            finish(with: .failure(DownloadTaskError.cancelled))
            return
        }

        finish(with: .failure(DownloadTaskError.transport(error.localizedDescription)))
    }
}

@MainActor
@Observable
final class URLImportViewModel {
    struct CompletedResult: Equatable {
        let filename: String
        let format: String
        let sizeBytes: Int64
        let outcome: URLImportBatch.Outcome
    }

    enum Phase: Equatable {
        case idle
        case downloading(filename: String?, receivedBytes: Int64, totalBytes: Int64)
        case importing(filename: String)
        case completed(CompletedResult)
        case batchCompleted(cancelled: Bool)
        case failed(String)
    }

    var urlInput: String = "" {
        didSet {
            validationError = nil
            if case .failed = phase { phase = .idle }
        }
    }
    private(set) var validationError: String?
    private(set) var phase: Phase = .idle
    private(set) var batch = URLImportBatch("")
    private(set) var importedSongIDs: [String] = []

    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private weak var currentDownload: StreamingFileDownloader?

    var isWorking: Bool {
        switch phase {
        case .downloading, .importing: true
        default: false
        }
    }

    var isRetry: Bool {
        if case .failed = phase { return true }
        return false
    }

    var canStart: Bool {
        !isWorking && !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func pasteFromClipboard() {
        guard let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
            !pasted.isEmpty
        else { return }
        urlInput = pasted
    }

    func startImport(store: AppStore) {
        guard activeTask == nil else { return }
        importedSongIDs = []
        batch = URLImportBatch(urlInput)
        guard batch.next != nil else {
            validationError = L("Enter an HTTPS audio link.")
            return
        }
        validationError = nil
        phase = .downloading(filename: nil, receivedBytes: 0, totalBytes: -1)
        activeTask = Task {
            defer { activeTask = nil }
            await runImport(store: store)
        }
    }

    func resumeAfterUpgrade(store: AppStore) {
        guard activeTask == nil, store.pro.isPro, batch.quotaReached else { return }
        batch.resumeAfterQuota()
        phase = .downloading(filename: nil, receivedBytes: 0, totalBytes: -1)
        activeTask = Task {
            defer { activeTask = nil }
            await runImport(store: store)
        }
    }

    func cancel() {
        activeTask?.cancel()
    }

    func resetForAnother(remainingOnly: Bool = false) {
        urlInput = remainingOnly ? batch.remainingInput : ""
        batch = URLImportBatch("")
        phase = .idle
    }

    private func runImport(store: AppStore) async {
        await store.prepareImportBatch()
        let multiple = batch.links.count > 1
        while let link = batch.next, !Task.isCancelled {
            guard case .valid(let url) = link.validation else {
                let message =
                    link.validation == .httpsRequired
                    ? L("Only HTTPS links are supported.")
                    : L("Enter a valid HTTPS link to an audio file.")
                if !multiple {
                    validationError = message
                    phase = .idle
                    return
                }
                batch.recordFailure(message)
                continue
            }

            if !store.canImportNewTrack {
                batch.record(.quotaReached)
                break
            }

            do {
                let result = try await downloadAndImport(url: url, store: store)
                batch.record(result.outcome)
                if !multiple {
                    await store.finishImportBatch()
                    phase = .completed(result)
                    return
                }
            } catch {
                if Task.isCancelled { break }
                if !multiple {
                    phase = .failed(error.localizedDescription)
                    return
                }
                batch.recordFailure(error.localizedDescription)
            }
        }
        await store.finishImportBatch()
        phase = multiple || batch.quotaReached ? .batchCompleted(cancelled: Task.isCancelled) : .idle
    }

    private func downloadAndImport(url: URL, store: AppStore) async throws -> CompletedResult {
        let initialName = URLImportHelper.resolveFilename(
            url: url, suggestedFilename: nil, contentDisposition: nil, contentType: nil
        ).displayFilename
        phase = .downloading(filename: initialName, receivedBytes: 0, totalBytes: -1)

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData

        // Each download owns its delegate so late callbacks cannot complete the next request.
        let downloader = StreamingFileDownloader()
        currentDownload = downloader
        let downloaded = try await downloader.download(
            request: request, rejectNonAudioContentType: true
        ) { [weak self, weak downloader] received, total, response in
            Task { @MainActor [weak self, weak downloader] in
                guard let self, let downloader, self.currentDownload === downloader,
                    case .downloading = self.phase
                else { return }
                let resolvedName = URLImportHelper.resolveFilename(
                    url: url,
                    suggestedFilename: response?.suggestedFilename,
                    contentDisposition: response?.value(forHTTPHeaderField: "Content-Disposition"),
                    contentType: response?.value(forHTTPHeaderField: "Content-Type")
                ).displayFilename
                self.phase = .downloading(filename: resolvedName, receivedBytes: received, totalBytes: total)
            }
        }

        defer { try? FileManager.default.removeItem(at: downloaded.tempURL) }
        try Task.checkCancellation()
        let resolved = URLImportHelper.resolveFilename(
            url: url,
            suggestedFilename: downloaded.response?.suggestedFilename,
            contentDisposition: downloaded.response?.value(forHTTPHeaderField: "Content-Disposition"),
            contentType: downloaded.response?.value(forHTTPHeaderField: "Content-Type")
        )
        phase = .importing(filename: resolved.displayFilename)
        let result = try await store.importDownloadedFile(
            at: downloaded.tempURL, originalFilename: resolved.displayFilename
        )
        let outcome: URLImportBatch.Outcome
        switch result {
        case .added(let id):
            importedSongIDs.append(id)
            outcome = .added
        case .duplicate: outcome = .duplicate
        case .quotaReached: outcome = .quotaReached
        }
        return CompletedResult(
            filename: resolved.displayFilename, format: resolved.fileExtension.uppercased(),
            sizeBytes: downloaded.fileSize, outcome: outcome
        )
    }
}
