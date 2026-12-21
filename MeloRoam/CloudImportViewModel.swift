import Foundation
import Observation
import UIKit
import MeloRoamCore

struct CloudDownloadItem: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case downloading(received: Int64, total: Int64)
        case importing
        case imported(format: String)
        case duplicate
        case quotaReached
        case failed(String)

        var isTerminal: Bool {
            switch self {
            case .waiting, .downloading, .importing: false
            case .imported, .duplicate, .quotaReached, .failed: true
            }
        }

        var isImported: Bool {
            if case .imported = self { return true }
            return false
        }

        var isFailed: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    let entry: CloudEntry
    var status: Status
    var importedSongID: String? = nil
    var downloadedSizeBytes: Int64

    var id: String { entry.id }

    var effectiveTotalBytes: Int64 {
        if case .downloading(_, let total) = status, total > 0 {
            return total
        }
        return entry.sizeBytes ?? downloadedSizeBytes
    }

    var progress: Double {
        switch status {
        case .waiting:
            return 0
        case .downloading(let received, let total):
            let denom = total > 0 ? total : (entry.sizeBytes ?? 0)
            guard denom > 0 else { return 0.1 }
            return min(0.95, Double(received) / Double(denom))
        case .importing:
            return 0.98
        case .imported, .duplicate, .quotaReached, .failed:
            return 1.0
        }
    }
}

@MainActor
@Observable
final class CloudImportViewModel {
    struct FolderNode: Identifiable, Equatable {
        let id: String
        let apiIdentifier: String?
        let name: String
    }

    enum ScreenMode: Equatable {
        case disconnected
        case browsing
        case transferring
        case completed
    }

    let provider: CloudProvider
    private(set) var mode: ScreenMode = .disconnected
    private(set) var accountLabel: String?
    private(set) var authenticating = false
    private(set) var authError: String?

    private(set) var folderStack: [FolderNode] = []
    private let contents = CloudFolderContents()
    var entries: [CloudEntry] { contents.entries }
    var nextPageToken: String? { contents.nextPageToken }
    var loadingFolder: Bool { contents.loadingFolder }
    var loadingMore: Bool { contents.loadingMore }
    private(set) var browseError: String?

    private(set) var selectedEntries: [String: CloudEntry] = [:]
    private(set) var downloadItems: [CloudDownloadItem] = []
    private(set) var quotaReachedHit = false
    private(set) var wasCancelled = false

    @ObservationIgnored private let service = CloudImportService.shared
    @ObservationIgnored private var batchID: UUID?
    @ObservationIgnored private weak var batchStore: AppStore?
    @ObservationIgnored private var transferTask: Task<Void, Never>?

    init(provider: CloudProvider) {
        self.provider = provider
        self.folderStack = [Self.rootNode(for: provider)]
        refreshAuthState()
    }

    private static func rootNode(for provider: CloudProvider) -> FolderNode {
        switch provider {
        case .googleDrive:
            FolderNode(id: "root", apiIdentifier: nil, name: L("My Drive"))
        case .dropbox:
            FolderNode(id: "root", apiIdentifier: "", name: "Dropbox")
        }
    }

    var currentFolder: FolderNode {
        folderStack.last ?? Self.rootNode(for: provider)
    }

    var canNavigateUp: Bool {
        folderStack.count > 1
    }

    var audioEntriesInCurrentFolder: [CloudEntry] {
        entries.filter { !$0.isFolder }
    }

    var selectedCount: Int {
        selectedEntries.count
    }

    var allCurrentFolderAudioSelected: Bool {
        let audio = audioEntriesInCurrentFolder
        guard !audio.isEmpty else { return false }
        return audio.allSatisfy { selectedEntries[$0.id] != nil }
    }

    var importedSongIDs: [String] { downloadItems.compactMap(\.importedSongID) }
    var importedCount: Int { downloadItems.filter { $0.status.isImported }.count }
    var duplicateCount: Int { downloadItems.filter { $0.status == .duplicate }.count }
    var quotaSkippedCount: Int { downloadItems.filter { $0.status == .quotaReached }.count }
    var retryableCount: Int { failedCount + quotaSkippedCount }
    var failedCount: Int { downloadItems.filter { $0.status.isFailed }.count }

    var totalBytesImported: Int64 {
        downloadItems.filter { $0.status.isImported }.reduce(0) { $0 + $1.downloadedSizeBytes }
    }

    var importedFormatsSummary: String {
        var seen: [String] = []
        for item in downloadItems {
            if case .imported(let fmt) = item.status, !fmt.isEmpty, !seen.contains(fmt) {
                seen.append(fmt)
            }
        }
        return seen.joined(separator: " / ")
    }

    var overallProgress: Double {
        let snapshots = downloadItems.map { item -> WiFiTransferProgressMath.ItemSnapshot in
            let total = max(0, item.effectiveTotalBytes)
            let received: Int64
            switch item.status {
            case .waiting: received = 0
            case .downloading(let bytes, _): received = bytes
            case .importing: received = total
            default: received = total
            }
            return WiFiTransferProgressMath.ItemSnapshot(
                totalBytes: total,
                receivedBytes: received,
                isTerminal: item.status.isTerminal,
                isImported: item.status.isImported
            )
        }
        return WiFiTransferProgressMath.overallProgress(for: snapshots)
    }

    // MARK: - Auth Lifecycle

    func refreshAuthState() {
        if let token = service.savedToken(for: provider) {
            accountLabel = token.displayAccountLabel
            if mode == .disconnected {
                mode = .browsing
            }
        } else {
            accountLabel = nil
            mode = .disconnected
        }
    }

    func onAppear() async {
        refreshAuthState()
        if mode == .browsing && entries.isEmpty && !loadingFolder {
            await loadCurrentFolder()
        }
    }

    func connect() async {
        guard !authenticating else { return }
        authenticating = true
        authError = nil
        defer { authenticating = false }

        do {
            let token = try await service.authorize(provider: provider)
            accountLabel = token.displayAccountLabel
            folderStack = [Self.rootNode(for: provider)]
            selectedEntries = [:]
            contents.reset()
            mode = .browsing
            await loadCurrentFolder()
        } catch CloudImportError.userCancelled {
            // Silent on user cancel.
        } catch {
            authError = error.localizedDescription
        }
    }

    func disconnect() async {
        cancelTransfer()
        contents.reset()
        accountLabel = nil
        selectedEntries = [:]
        downloadItems = []
        folderStack = [Self.rootNode(for: provider)]
        authError = nil
        browseError = nil
        mode = .disconnected
        await service.disconnect(provider: provider)
    }

    // MARK: - Folder Browsing

    func cancelBrowsing() { contents.cancel() }

    func loadCurrentFolder() async { await loadFolder(more: false) }
    func loadNextPage() async { await loadFolder(more: true) }

    private func loadFolder(more: Bool) async {
        guard mode == .browsing else { return }
        browseError = nil
        do {
            try await contents.load(folderID: currentFolder.apiIdentifier, more: more) {
                [service, provider] folder, token in
                try await service.listFolder(provider: provider, folderID: folder, pageToken: token)
            }
        } catch CloudImportError.sessionExpired {
            accountLabel = nil
            authError = CloudImportError.sessionExpired.localizedDescription
            mode = .disconnected
        } catch CloudImportError.notAuthenticated {
            accountLabel = nil
            mode = .disconnected
        } catch {
            browseError = error.localizedDescription
        }
    }

    func openFolder(_ entry: CloudEntry) async {
        guard mode == .browsing, entry.isFolder, entries.contains(entry) else { return }
        let apiID = provider == .dropbox ? (entry.path ?? entry.id) : entry.id
        folderStack.append(FolderNode(id: entry.id, apiIdentifier: apiID, name: entry.name))
        await loadCurrentFolder()
    }

    func navigateToBreadcrumb(_ node: FolderNode) async {
        guard let index = folderStack.firstIndex(where: { $0.id == node.id }),
            index < folderStack.count - 1
        else { return }
        folderStack = Array(folderStack.prefix(index + 1))
        await loadCurrentFolder()
    }

    func navigateUp() async {
        guard folderStack.count > 1 else { return }
        folderStack.removeLast()
        await loadCurrentFolder()
    }

    // MARK: - Selection

    func isSelected(_ entry: CloudEntry) -> Bool {
        selectedEntries[entry.id] != nil
    }

    func toggleSelection(_ entry: CloudEntry) {
        guard !entry.isFolder else { return }
        if selectedEntries[entry.id] != nil {
            selectedEntries.removeValue(forKey: entry.id)
        } else {
            selectedEntries[entry.id] = entry
        }
    }

    func toggleSelectAllInCurrentFolder() {
        let audio = audioEntriesInCurrentFolder
        guard !audio.isEmpty else { return }
        if allCurrentFolderAudioSelected {
            for entry in audio {
                selectedEntries.removeValue(forKey: entry.id)
            }
        } else {
            for entry in audio {
                selectedEntries[entry.id] = entry
            }
        }
    }

    func clearSelection() {
        selectedEntries.removeAll()
    }

    // MARK: - Batch Download & Import

    func startSelectedImport(store: AppStore) {
        let chosen = selectedEntries.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        guard mode == .browsing, !chosen.isEmpty else { return }
        contents.cancel()
        downloadItems = chosen.map {
            CloudDownloadItem(entry: $0, status: .waiting, downloadedSizeBytes: $0.sizeBytes ?? 0)
        }
        quotaReachedHit = false
        wasCancelled = false
        mode = .transferring
        runTransferLoop(indices: Array(downloadItems.indices), store: store)
    }

    func retryFailed(store: AppStore, quotaOnly: Bool = false) {
        let failedIndices = downloadItems.indices.filter {
            (!quotaOnly && downloadItems[$0].status.isFailed) || downloadItems[$0].status == .quotaReached
        }
        guard mode == .completed, !failedIndices.isEmpty else { return }
        quotaReachedHit = false
        for idx in failedIndices {
            downloadItems[idx].status = .waiting
        }
        wasCancelled = false
        mode = .transferring
        runTransferLoop(indices: failedIndices, store: store)
    }

    func cancelTransfer() {
        guard mode == .transferring else { return }
        batchID = nil
        batchStore?.flushPendingImports()
        batchStore = nil
        wasCancelled = true
        transferTask?.cancel()
        transferTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
        for idx in downloadItems.indices where !downloadItems[idx].status.isTerminal {
            downloadItems[idx].status = .failed(L("Cancelled"))
        }
        mode = .completed
    }

    func returnToBrowser() {
        cancelTransfer()
        selectedEntries.removeAll()
        downloadItems = []
        quotaReachedHit = false
        wasCancelled = false
        mode = .browsing
        if entries.isEmpty { Task { await loadCurrentFolder() } }
    }

    private func isCurrent(_ batch: UUID, at index: Int, id: String) -> Bool {
        batchID == batch && downloadItems.indices.contains(index) && downloadItems[index].id == id
    }

    private func runTransferLoop(indices: [Int], store: AppStore) {
        let batch = UUID()
        batchID = batch
        batchStore = store
        UIApplication.shared.isIdleTimerDisabled = true

        transferTask = Task { [weak self] in
            guard let self, self.batchID == batch else { return }
            defer {
                if self.batchID == batch {
                    UIApplication.shared.isIdleTimerDisabled = false
                    self.batchID = nil
                    self.batchStore = nil
                    self.transferTask = nil
                    self.mode = .completed
                }
            }

            await store.prepareImportBatch()

            for (offset, idx) in indices.enumerated() {
                guard self.batchID == batch, self.downloadItems.indices.contains(idx) else { return }
                guard store.canImportNewTrack else {
                    self.pauseForQuota(indices[offset...])
                    break
                }
                let entry = self.downloadItems[idx].entry
                self.downloadItems[idx].status = .downloading(received: 0, total: entry.sizeBytes ?? -1)

                do {
                    let request = try await self.service.makeDownloadRequest(provider: self.provider, entry: entry)
                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }
                    guard store.canImportNewTrack else {
                        self.pauseForQuota(indices[offset...])
                        break
                    }
                    // Delegate callbacks from a cancelled request must never reach a new continuation.
                    let downloaded = try await StreamingFileDownloader().download(
                        request: request,
                        filenameHint: entry.name,
                        rejectNonAudioContentType: false
                    ) { [weak self] received, total, _ in
                        Task { @MainActor [weak self] in
                            guard let self, self.isCurrent(batch, at: idx, id: entry.id) else { return }
                            if case .downloading = self.downloadItems[idx].status {
                                self.downloadItems[idx].status = .downloading(
                                    received: received,
                                    total: total > 0 ? total : (entry.sizeBytes ?? -1)
                                )
                            }
                        }
                    }

                    defer { try? FileManager.default.removeItem(at: downloaded.tempURL) }
                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }

                    self.downloadItems[idx].downloadedSizeBytes = downloaded.fileSize
                    self.downloadItems[idx].status = .importing

                    let result = try await store.importDownloadedFile(
                        at: downloaded.tempURL,
                        originalFilename: entry.name
                    )

                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }
                    switch result {
                    case .added(let songID):
                        self.downloadItems[idx].importedSongID = songID
                        let fmt = entry.fileExtension.uppercased()
                        self.downloadItems[idx].status = .imported(format: fmt)
                    case .duplicate:
                        self.downloadItems[idx].status = .duplicate
                    case .quotaReached:
                        self.pauseForQuota(indices[offset...])
                    }
                } catch CloudImportError.sessionExpired {
                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }
                    self.downloadItems[idx].status = .failed(CloudImportError.sessionExpired.localizedDescription)
                    self.accountLabel = nil
                    break
                } catch DownloadTaskError.cancelled {
                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }
                    self.downloadItems[idx].status = .failed(L("Cancelled"))
                    break
                } catch is CancellationError {
                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }
                    self.downloadItems[idx].status = .failed(L("Cancelled"))
                    break
                } catch {
                    guard self.isCurrent(batch, at: idx, id: entry.id) else { return }
                    self.downloadItems[idx].status = .failed(error.localizedDescription)
                }
                if self.quotaReachedHit { break }
            }
            await store.finishImportBatch()
        }
    }

    private func pauseForQuota(_ remaining: ArraySlice<Int>) {
        quotaReachedHit = true
        for index in remaining { downloadItems[index].status = .quotaReached }
    }
}
