import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit
import MeloRoamCore

struct AppleMusicTrackCandidate: Identifiable, Equatable, Sendable {
    let id: UInt64
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let assetURL: URL?
    let eligibility: AppleMusicItemEligibility

    var isImportable: Bool {
        eligibility == .importable && assetURL != nil
    }
}

struct AppleMusicImportItem: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case exporting(progress: Double)
        case importing
        case imported(format: String)
        case duplicate
        case quotaReached
        case failed(String)

        var isTerminal: Bool {
            switch self {
            case .waiting, .exporting, .importing: false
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

    let track: AppleMusicTrackCandidate
    var status: Status
    var importedSongID: String? = nil
    var exportedSizeBytes: Int64

    var id: UInt64 { track.id }

    var progress: Double {
        switch status {
        case .waiting: 0
        case .exporting(let p): min(0.92, max(0.05, p * 0.92))
        case .importing: 0.96
        case .imported, .duplicate, .quotaReached, .failed: 1.0
        }
    }
}

enum AppleMusicExportError: LocalizedError {
    case notDownloaded
    case drmProtected
    case unexportable
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .notDownloaded:
            L("This song isn’t downloaded on this iPhone.")
        case .drmProtected:
            L("This song is DRM-protected and can’t be exported.")
        case .unexportable:
            L("This song can’t be exported from your Music library.")
        case .exportFailed(let reason):
            reason
        }
    }
}

@MainActor
@Observable
final class AppleMusicImportViewModel {
    enum ScreenMode: Equatable {
        case permissionPrompt
        case permissionDenied
        case loading
        case browsing
        case importing
        case completed
    }

    private(set) var mode: ScreenMode = .permissionPrompt
    private(set) var tracks: [AppleMusicTrackCandidate] = []
    var searchQuery: String = ""
    private(set) var selectedTrackIDs: Set<UInt64> = []
    private(set) var importItems: [AppleMusicImportItem] = []
    private(set) var quotaReachedHit = false
    private(set) var wasCancelled = false
    private(set) var unavailableNotice: String?

    @ObservationIgnored private var batchID: UUID?
    @ObservationIgnored private weak var batchStore: AppStore?
    @ObservationIgnored private var importTask: Task<Void, Never>?

    var importableTracks: [AppleMusicTrackCandidate] {
        filteredTracks.filter(\.isImportable)
    }

    var unavailableTracks: [AppleMusicTrackCandidate] {
        filteredTracks.filter { !$0.isImportable }
    }

    private var filteredTracks: [AppleMusicTrackCandidate] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.artist.localizedCaseInsensitiveContains(query)
                || $0.album.localizedCaseInsensitiveContains(query)
        }
    }

    var totalImportableCount: Int {
        tracks.filter(\.isImportable).count
    }

    var totalUnavailableCount: Int {
        tracks.filter { !$0.isImportable }.count
    }

    var selectedCount: Int {
        selectedTrackIDs.count
    }

    var allVisibleImportableSelected: Bool {
        let visible = importableTracks
        guard !visible.isEmpty else { return false }
        return visible.allSatisfy { selectedTrackIDs.contains($0.id) }
    }

    var importedSongIDs: [String] { importItems.compactMap(\.importedSongID) }
    var importedCount: Int { importItems.filter { $0.status.isImported }.count }
    var duplicateCount: Int { importItems.filter { $0.status == .duplicate }.count }
    var quotaSkippedCount: Int { importItems.filter { $0.status == .quotaReached }.count }
    var retryableCount: Int { failedCount + quotaSkippedCount }
    var failedCount: Int { importItems.filter { $0.status.isFailed }.count }

    var totalBytesImported: Int64 {
        importItems.filter { $0.status.isImported }.reduce(0) { $0 + $1.exportedSizeBytes }
    }

    var importedFormatsSummary: String {
        var seen: [String] = []
        for item in importItems {
            if case .imported(let fmt) = item.status, !fmt.isEmpty, !seen.contains(fmt) {
                seen.append(fmt)
            }
        }
        return seen.joined(separator: " / ")
    }

    var overallProgress: Double {
        guard !importItems.isEmpty else { return 0 }
        let sum = importItems.reduce(0.0) { $0 + $1.progress }
        return min(1, max(0, sum / Double(importItems.count)))
    }

    // MARK: - Authorization & Loading

    func checkAuthorizationAndLoad() async {
        let status = MPMediaLibrary.authorizationStatus()
        switch status {
        case .authorized:
            if mode != .completed { await loadSongs() }
        case .notDetermined:
            mode = .permissionPrompt
        case .denied, .restricted:
            mode = .permissionDenied
        @unknown default:
            mode = .permissionDenied
        }
    }

    func requestAuthorization() async {
        let status = await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { result in
                continuation.resume(returning: result)
            }
        }
        switch status {
        case .authorized:
            await loadSongs()
        case .denied, .restricted:
            mode = .permissionDenied
        case .notDetermined:
            mode = .permissionPrompt
        @unknown default:
            mode = .permissionDenied
        }
    }

    func loadSongs() async {
        mode = .loading
        unavailableNotice = nil
        let loaded = await Task.detached(priority: .userInitiated) {
            Self.queryLocalMusicLibrary()
        }.value
        tracks = loaded
        // Drop any previously selected IDs no longer present.
        let validIDs = Set(loaded.filter(\.isImportable).map(\.id))
        selectedTrackIDs = selectedTrackIDs.intersection(validIDs)
        mode = .browsing
    }

    private nonisolated static func queryLocalMusicLibrary() -> [AppleMusicTrackCandidate] {
        let query = MPMediaQuery.songs()
        let musicPredicate = MPMediaPropertyPredicate(
            value: MPMediaType.music.rawValue,
            forProperty: MPMediaItemPropertyMediaType
        )
        query.addFilterPredicate(musicPredicate)
        let items = query.items ?? []
        var candidates: [AppleMusicTrackCandidate] = []
        candidates.reserveCapacity(items.count)

        for item in items {
            let assetURL = item.assetURL
            let eligibility = AppleMusicImportHelper.classify(
                hasProtectedAsset: item.hasProtectedAsset,
                isCloudItem: item.isCloudItem,
                hasAssetURL: assetURL != nil
            )
            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let artist = (item.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let album = (item.albumTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            candidates.append(
                AppleMusicTrackCandidate(
                    id: item.persistentID,
                    title: title.isEmpty ? "Untitled" : title,
                    artist: artist,
                    album: album,
                    duration: item.playbackDuration,
                    assetURL: assetURL,
                    eligibility: eligibility
                )
            )
        }

        return candidates.sorted { lhs, rhs in
            if lhs.isImportable != rhs.isImportable {
                return lhs.isImportable
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    // MARK: - Selection

    func isSelected(_ track: AppleMusicTrackCandidate) -> Bool {
        selectedTrackIDs.contains(track.id)
    }

    func toggleSelection(_ track: AppleMusicTrackCandidate) {
        guard track.isImportable else {
            unavailableNotice = reasonText(for: track.eligibility)
            return
        }
        unavailableNotice = nil
        if selectedTrackIDs.contains(track.id) {
            selectedTrackIDs.remove(track.id)
        } else {
            selectedTrackIDs.insert(track.id)
        }
    }

    func toggleSelectAllVisible() {
        let visible = importableTracks
        guard !visible.isEmpty else { return }
        if allVisibleImportableSelected {
            for track in visible {
                selectedTrackIDs.remove(track.id)
            }
        } else {
            for track in visible {
                selectedTrackIDs.insert(track.id)
            }
        }
    }

    func reasonText(for eligibility: AppleMusicItemEligibility) -> String {
        switch eligibility {
        case .importable:
            return ""
        case .drmProtected:
            return L("DRM-protected Apple Music songs can’t be exported.")
        case .notDownloaded:
            return L("Download this song in the Music app first, then refresh.")
        case .unexportable:
            return L("This song can’t be exported from your Music library.")
        }
    }

    // MARK: - Batch Export & Import

    func startImport(store: AppStore) {
        let chosen = tracks.filter { selectedTrackIDs.contains($0.id) && $0.isImportable }
        guard mode == .browsing, !chosen.isEmpty else { return }
        importItems = chosen.map {
            AppleMusicImportItem(track: $0, status: .waiting, exportedSizeBytes: 0)
        }
        quotaReachedHit = false
        wasCancelled = false
        mode = .importing
        runImportLoop(indices: Array(importItems.indices), store: store)
    }

    func retryFailed(store: AppStore, quotaOnly: Bool = false) {
        let failedIndices = importItems.indices.filter {
            (!quotaOnly && importItems[$0].status.isFailed) || importItems[$0].status == .quotaReached
        }
        guard mode == .completed, !failedIndices.isEmpty else { return }
        quotaReachedHit = false
        for idx in failedIndices {
            importItems[idx].status = .waiting
        }
        wasCancelled = false
        mode = .importing
        runImportLoop(indices: failedIndices, store: store)
    }

    func cancelImport() {
        guard mode == .importing else { return }
        batchID = nil
        batchStore?.flushPendingImports()
        batchStore = nil
        wasCancelled = true
        importTask?.cancel()
        importTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
        for idx in importItems.indices where !importItems[idx].status.isTerminal {
            importItems[idx].status = .failed(L("Cancelled"))
        }
        mode = .completed
    }

    func returnToBrowser() {
        cancelImport()
        selectedTrackIDs.removeAll()
        importItems = []
        quotaReachedHit = false
        wasCancelled = false
        mode = .browsing
    }

    private func isCurrent(_ batch: UUID, at index: Int, id: UInt64) -> Bool {
        batchID == batch && importItems.indices.contains(index) && importItems[index].id == id
    }

    private func runImportLoop(indices: [Int], store: AppStore) {
        let batch = UUID()
        batchID = batch
        batchStore = store
        UIApplication.shared.isIdleTimerDisabled = true

        importTask = Task { [weak self] in
            guard let self, self.batchID == batch else { return }
            defer {
                if self.batchID == batch {
                    UIApplication.shared.isIdleTimerDisabled = false
                    self.batchID = nil
                    self.batchStore = nil
                    self.importTask = nil
                    self.mode = .completed
                }
            }

            await store.prepareImportBatch()

            for (offset, idx) in indices.enumerated() {
                guard self.batchID == batch, self.importItems.indices.contains(idx) else { return }
                guard store.canImportNewTrack else {
                    self.pauseForQuota(indices[offset...])
                    break
                }
                let track = self.importItems[idx].track
                self.importItems[idx].status = .exporting(progress: 0.05)

                do {
                    let exported = try await Self.exportTrack(track) { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self, self.isCurrent(batch, at: idx, id: track.id) else { return }
                            if case .exporting = self.importItems[idx].status {
                                self.importItems[idx].status = .exporting(progress: progress)
                            }
                        }
                    }

                    defer { try? FileManager.default.removeItem(at: exported.url) }
                    guard self.isCurrent(batch, at: idx, id: track.id) else { return }

                    self.importItems[idx].exportedSizeBytes = exported.sizeBytes
                    self.importItems[idx].status = .importing

                    let result = try await store.importDownloadedFile(
                        at: exported.url,
                        originalFilename: exported.displayFilename
                    )

                    guard self.isCurrent(batch, at: idx, id: track.id) else { return }
                    switch result {
                    case .added(let songID):
                        self.importItems[idx].importedSongID = songID
                        self.importItems[idx].status = .imported(format: exported.fileExtension.uppercased())
                    case .duplicate:
                        self.importItems[idx].status = .duplicate
                    case .quotaReached:
                        self.pauseForQuota(indices[offset...])
                    }
                } catch is CancellationError {
                    guard self.isCurrent(batch, at: idx, id: track.id) else { return }
                    self.importItems[idx].status = .failed(L("Cancelled"))
                    break
                } catch {
                    guard self.isCurrent(batch, at: idx, id: track.id) else { return }
                    self.importItems[idx].status = .failed(error.localizedDescription)
                }
                if self.quotaReachedHit { break }
            }
            await store.finishImportBatch()
        }
    }

    private func pauseForQuota(_ remaining: ArraySlice<Int>) {
        quotaReachedHit = true
        for index in remaining { importItems[index].status = .quotaReached }
    }

    private struct ExportedAudioFile: Sendable {
        let url: URL
        let displayFilename: String
        let fileExtension: String
        let sizeBytes: Int64
    }

    private nonisolated static func exportTrack(
        _ track: AppleMusicTrackCandidate,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ExportedAudioFile {
        guard let assetURL = track.assetURL else {
            throw AppleMusicExportError.notDownloaded
        }

        let asset = AVURLAsset(url: assetURL)
        let hasProtected = try await asset.load(.hasProtectedContent)
        if hasProtected {
            throw AppleMusicExportError.drmProtected
        }
        let isExportable = try await asset.load(.isExportable)
        if !isExportable {
            throw AppleMusicExportError.unexportable
        }

        // Prefer passthrough to avoid re-encoding; fall back to AppleM4A when needed.
        let (session, outputType) = try await makeExportSession(for: asset)
        let ext = AppleMusicImportHelper.fileExtension(forAVFileTypeIdentifier: outputType.rawValue)
        let displayFilename = AppleMusicImportHelper.suggestedExportFilename(
            title: track.title,
            artist: track.artist.isEmpty ? nil : track.artist,
            fileExtension: ext
        )
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("meloroam-am-\(UUID().uuidString).\(ext)")

        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }

        nonisolated(unsafe) let progressSession = session
        let progressTask = Task {
            for await state in progressSession.states(updateInterval: 0.15) {
                if case .exporting(let progress) = state {
                    onProgress(progress.fractionCompleted)
                }
            }
        }

        do {
            try await session.export(to: destination, as: outputType)
            progressTask.cancel()
        } catch {
            progressTask.cancel()
            try? FileManager.default.removeItem(at: destination)
            if Task.isCancelled {
                throw CancellationError()
            }
            throw AppleMusicExportError.exportFailed(error.localizedDescription)
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            try? FileManager.default.removeItem(at: destination)
            throw AppleMusicExportError.unexportable
        }

        return ExportedAudioFile(
            url: destination,
            displayFilename: displayFilename,
            fileExtension: ext,
            sizeBytes: size
        )
    }

    private nonisolated static func makeExportSession(
        for asset: AVURLAsset
    ) async throws -> (AVAssetExportSession, AVFileType) {
        let preferredTypes: [AVFileType] = [.m4a, .mp4, .wav, .aiff, .caf]

        if let passthrough = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) {
            let compatible = await passthrough.compatibleFileTypes
            if let match = preferredTypes.first(where: compatible.contains) {
                return (passthrough, match)
            }
        }

        if let m4aSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
            let compatible = await m4aSession.compatibleFileTypes
            if compatible.contains(.m4a) {
                return (m4aSession, .m4a)
            }
        }

        throw AppleMusicExportError.unexportable
    }
}
