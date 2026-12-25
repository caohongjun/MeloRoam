import Foundation
import Observation
import UIKit
import MeloRoamCore

struct WiFiTransferItem: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case uploading(received: Int64)
        case importing
        case imported(format: String)
        case duplicate
        case unsupported
        case quotaReached
        case storageFull
        case failed(String)

        var isTerminal: Bool {
            switch self {
            case .waiting, .uploading, .importing: false
            case .imported, .duplicate, .unsupported, .quotaReached, .storageFull, .failed: true
            }
        }

        var isImported: Bool {
            if case .imported = self { return true }
            return false
        }

        var isFailedOrRejected: Bool {
            switch self {
            case .unsupported, .quotaReached, .storageFull, .failed: true
            default: false
            }
        }
    }

    let id: String
    let filename: String
    let sizeBytes: Int64
    var status: Status

    var progress: Double {
        switch status {
        case .waiting:
            return 0
        case .uploading(let received):
            guard sizeBytes > 0 else { return 0 }
            return min(0.95, Double(received) / Double(sizeBytes))
        case .importing:
            return 0.98
        case .imported, .duplicate, .unsupported, .quotaReached, .storageFull, .failed:
            return 1.0
        }
    }
}

@MainActor
@Observable
final class WiFiTransferViewModel: WiFiTransferServerDelegate {
    enum Phase: Equatable {
        case starting
        case ready(url: String, ip: String, port: UInt16)
        case connected(deviceName: String, clientIP: String)
        case completed(deviceName: String)
        case error(WiFiTransferServerFailure)
    }

    struct PendingApproval: Equatable {
        let sessionID: String
        let deviceName: String
        let clientIP: String
    }

    private(set) var phase: Phase = .starting
    private(set) var pendingApproval: PendingApproval?
    private(set) var items: [WiFiTransferItem] = []
    private(set) var importedSongIDs: [String] = []
    private(set) var quotaReachedHit = false
    private(set) var storageFullHit = false
    var copiedFeedback = false

    @ObservationIgnored private let server = WiFiTransferServer()
    @ObservationIgnored private var sessionGate = WiFiTransferSessionGate()
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var fingerprintTask: Task<Void, Never>?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var resumeOnForeground = false
    @ObservationIgnored private var connectedDeviceName: String = ""
    @ObservationIgnored private var connectedClientIP: String = ""

    init() {
        server.delegate = self
    }

    var overallProgress: Double {
        let snapshots = items.map { item -> WiFiTransferProgressMath.ItemSnapshot in
            let received: Int64
            switch item.status {
            case .waiting: received = 0
            case .uploading(let bytes): received = bytes
            case .importing: received = item.sizeBytes
            default: received = item.sizeBytes
            }
            return WiFiTransferProgressMath.ItemSnapshot(
                totalBytes: item.sizeBytes,
                receivedBytes: received,
                isTerminal: item.status.isTerminal,
                isImported: item.status.isImported
            )
        }
        return WiFiTransferProgressMath.overallProgress(for: snapshots)
    }

    var importedCount: Int { items.filter { $0.status.isImported }.count }
    var duplicateCount: Int { items.filter { $0.status == .duplicate }.count }
    var quotaSkippedCount: Int { items.filter { $0.status == .quotaReached }.count }
    var failedCount: Int {
        items.filter {
            switch $0.status {
            case .unsupported, .storageFull, .failed: true
            default: false
            }
        }.count
    }

    var totalBytesImported: Int64 {
        items.filter { $0.status.isImported }.reduce(0) { $0 + $1.sizeBytes }
    }

    var importedFormatsSummary: String {
        var seen: [String] = []
        for item in items {
            if case .imported(let fmt) = item.status, !fmt.isEmpty, !seen.contains(fmt) {
                seen.append(fmt)
            }
        }
        return seen.joined(separator: " / ")
    }

    var hasActiveTransfers: Bool {
        items.contains { !$0.status.isTerminal }
    }

    var remainingFreeSlots: Int? {
        guard let store else { return nil }
        return FeatureAccessPolicy.remainingTrackSlots(
            existingTrackCount: store.currentTrackCount,
            status: store.pro.status
        )
    }

    func start(store: AppStore) {
        self.store = store
        resumeOnForeground = false
        isActive = true
        connectedDeviceName = ""
        connectedClientIP = ""
        copiedFeedback = false
        fingerprintTask?.cancel()
        fingerprintTask = nil
        quotaReachedHit = false
        storageFullHit = false
        items = []
        importedSongIDs = []
        pendingApproval = nil
        sessionGate.reset()
        phase = .starting
        UIApplication.shared.isIdleTimerDisabled = true
        server.start()
    }

    func stop() {
        resumeOnForeground = false
        guard isActive else { return }
        store?.flushPendingImports()
        batchRevision += 1
        isActive = false
        fingerprintTask?.cancel()
        fingerprintTask = nil
        pendingApproval = nil
        sessionGate.reset()
        server.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func suspend() {
        guard isActive else { return }
        stop()
        // Keep the receipt visible. Transfer Again will start a fresh session.
        if case .completed = phase { return }
        phase = .starting
        resumeOnForeground = true
    }

    func resumeIfNeeded() {
        guard resumeOnForeground else { return }
        restart()
    }

    func restart() {
        guard let store else { return }
        start(store: store)
    }

    func transferAgain() {
        items = []
        importedSongIDs = []
        quotaReachedHit = false
        storageFullHit = false
        if isActive, !connectedDeviceName.isEmpty {
            phase = .connected(deviceName: connectedDeviceName, clientIP: connectedClientIP)
        } else if let store {
            start(store: store)
        }
    }

    func approvePendingConnection() {
        guard let pending = pendingApproval else { return }
        if let approved = sessionGate.approve(sessionID: pending.sessionID) {
            pendingApproval = nil
            connectedDeviceName = approved.deviceName
            connectedClientIP = approved.clientIP
            phase = .connected(deviceName: approved.deviceName, clientIP: approved.clientIP)
            prepareFingerprints()
        }
    }

    private func prepareFingerprints() {
        guard fingerprintTask == nil, let store else { return }
        fingerprintTask = Task { await store.prepareImportBatch() }
    }

    func declinePendingConnection() {
        guard let pending = pendingApproval else { return }
        sessionGate.decline(sessionID: pending.sessionID)
        pendingApproval = nil
    }

    func copyAddress(_ url: String) {
        UIPasteboard.general.string = url
        copiedFeedback = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            self?.copiedFeedback = false
        }
    }

    // MARK: - WiFiTransferServerDelegate

    func currentLanguageForWebPage() -> AppLanguage {
        store?.appLanguage ?? AppLanguage.current
    }

    func currentQuotaSnapshot() -> WiFiTransferQuotaSnapshot {
        guard let store else {
            return WiFiTransferQuotaSnapshot(
                isPro: false, remainingSlots: nil, maxFreeTracks: FeatureAccessPolicy.maxFreeTracks)
        }
        return WiFiTransferQuotaSnapshot(
            isPro: store.pro.isPro,
            remainingSlots: FeatureAccessPolicy.remainingTrackSlots(
                existingTrackCount: store.currentTrackCount, status: store.pro.status),
            maxFreeTracks: FeatureAccessPolicy.maxFreeTracks
        )
    }

    func serverDidStart(ip: String, port: UInt16) {
        guard isActive else { return }
        let url = "http://\(ip):\(port)"
        phase = .ready(url: url, ip: ip, port: port)
    }

    func serverDidFail(_ failure: WiFiTransferServerFailure) {
        guard isActive else { return }
        pendingApproval = nil
        sessionGate.reset()
        store?.flushPendingImports()
        batchRevision += 1
        phase = .error(failure)
    }

    func handleSessionRequest(clientIP: String, deviceName: String) -> WiFiTransferSessionGate.Session {
        let session = sessionGate.requestSession(clientIP: clientIP, deviceName: deviceName)
        if session.status == .pending {
            pendingApproval = PendingApproval(
                sessionID: session.id, deviceName: session.deviceName, clientIP: session.clientIP)
        }
        return session
    }

    func handleSessionStatus(sessionID: String) -> WiFiTransferSessionGate.Session? {
        sessionGate.session(for: sessionID)
    }

    func isSessionAuthorized(token: String?, clientIP: String) -> Bool {
        sessionGate.isAuthorized(token: token, clientIP: clientIP)
    }

    @ObservationIgnored private var batchRevision = 0

    func handleBatchStart(items incoming: [WiFiTransferBatchItemInput]) {
        batchRevision += 1
        if case .completed = phase {
            let incomingIDs = Set(incoming.map(\.id))
            if !items.contains(where: { incomingIDs.contains($0.id) }) {
                items = []
                importedSongIDs = []
            } else {
                for index in items.indices where incomingIDs.contains(items[index].id) {
                    items[index].status = .waiting
                }
            }
            quotaReachedHit = false
            storageFullHit = false
        }
        if !connectedDeviceName.isEmpty {
            phase = .connected(deviceName: connectedDeviceName, clientIP: connectedClientIP)
        }
        for entry in incoming {
            if !self.items.contains(where: { $0.id == entry.id }) {
                self.items.append(
                    WiFiTransferItem(
                        id: entry.id,
                        filename: entry.name,
                        sizeBytes: entry.size,
                        status: entry.supported ? .waiting : .unsupported
                    )
                )
            }
        }
    }

    func handleUploadProgress(itemID: String, receivedBytes: Int64, totalBytes: Int64) {
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            items[idx].status = .uploading(received: receivedBytes)
        }
    }

    func handleUploadImporting(itemID: String) {
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            items[idx].status = .importing
        }
    }

    func handleUploadRejected(itemID: String, statusCode: String, message: String) {
        let status: WiFiTransferItem.Status
        switch statusCode {
        case "unsupported":
            status = .unsupported
        case "quota_reached":
            status = .quotaReached
            quotaReachedHit = true
        case "storage_full":
            status = .storageFull
            storageFullHit = true
        default:
            status = .failed(message)
        }
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            items[idx].status = status
        } else {
            items.append(WiFiTransferItem(id: itemID, filename: itemID, sizeBytes: 0, status: status))
        }
    }

    func handleUploadCompleted(
        itemID: String, tempFileURL: URL, placement: FolderPlacement?, fileSize: Int64
    ) async -> WiFiTransferUploadOutcome {
        let originalFilename = tempFileURL.lastPathComponent
        guard let store else {
            updateItem(
                itemID: itemID, filename: originalFilename, size: fileSize,
                status: .failed("Library unavailable"))
            return WiFiTransferUploadOutcome(
                httpStatus: 500, statusCode: "failed", message: "Library unavailable", remainingSlots: nil)
        }
        prepareFingerprints()
        await fingerprintTask?.value
        do {
            let result = try await store.importDownloadedFile(
                at: tempFileURL, originalFilename: originalFilename, placement: placement)
            if !isActive { store.flushPendingImports() }
            let remaining = FeatureAccessPolicy.remainingTrackSlots(
                existingTrackCount: store.currentTrackCount, status: store.pro.status)
            switch result {
            case .added(let songID):
                importedSongIDs.append(songID)
                let ext = WiFiTransferFormat.normalizedExtension(of: originalFilename).uppercased()
                updateItem(itemID: itemID, filename: originalFilename, size: fileSize, status: .imported(format: ext))
                return WiFiTransferUploadOutcome(
                    httpStatus: 200, statusCode: "imported", message: "Imported", remainingSlots: remaining)
            case .duplicate:
                updateItem(itemID: itemID, filename: originalFilename, size: fileSize, status: .duplicate)
                return WiFiTransferUploadOutcome(
                    httpStatus: 200, statusCode: "duplicate", message: "Duplicate skipped", remainingSlots: remaining)
            case .quotaReached:
                quotaReachedHit = true
                updateItem(itemID: itemID, filename: originalFilename, size: fileSize, status: .quotaReached)
                return WiFiTransferUploadOutcome(
                    httpStatus: 402, statusCode: "quota_reached", message: "Free library limit reached",
                    remainingSlots: 0)
            }
        } catch let libError as LocalLibraryError {
            let remaining = FeatureAccessPolicy.remainingTrackSlots(
                existingTrackCount: store.currentTrackCount, status: store.pro.status)
            if case .unsupported = libError {
                updateItem(itemID: itemID, filename: originalFilename, size: fileSize, status: .unsupported)
                return WiFiTransferUploadOutcome(
                    httpStatus: 415, statusCode: "unsupported", message: libError.localizedDescription,
                    remainingSlots: remaining)
            }
            updateItem(
                itemID: itemID, filename: originalFilename, size: fileSize,
                status: .failed(libError.localizedDescription))
            return WiFiTransferUploadOutcome(
                httpStatus: 500, statusCode: "failed", message: libError.localizedDescription,
                remainingSlots: remaining)
        } catch {
            let remaining = FeatureAccessPolicy.remainingTrackSlots(
                existingTrackCount: store.currentTrackCount, status: store.pro.status)
            updateItem(
                itemID: itemID, filename: originalFilename, size: fileSize,
                status: .failed(error.localizedDescription))
            return WiFiTransferUploadOutcome(
                httpStatus: 500, statusCode: "failed", message: error.localizedDescription,
                remainingSlots: remaining)
        }
    }

    func handleBatchComplete() async {
        let revision = batchRevision
        await store?.finishImportBatch()
        guard isActive, revision == batchRevision, !items.isEmpty else { return }
        if currentQuotaSnapshot().remainingSlots == 0 {
            for index in items.indices where items[index].status == .waiting {
                items[index].status = .quotaReached
                quotaReachedHit = true
            }
        }
        phase = .completed(deviceName: connectedDeviceName)
    }

    private func updateItem(itemID: String, filename: String, size: Int64, status: WiFiTransferItem.Status) {
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            items[idx].status = status
        } else {
            items.append(WiFiTransferItem(id: itemID, filename: filename, sizeBytes: size, status: status))
        }
    }
}
