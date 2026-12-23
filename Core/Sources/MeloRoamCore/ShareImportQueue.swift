import Foundation

/// Shared constants for communication between MeloRoam and its Share Extension via App Groups.
public enum ShareImportConstants {
    public static let appGroupID = "group.app.hojun.meloroam"
    public static let queueDirectoryName = "PendingShareImports"
    public static let manifestFilename = "manifest.json"
    public static let manifestBackupPrefix = "manifest.corrupt-"
    public static let partialFileExtension = "part"

    /// Minimum headroom preserved on disk when staging incoming shared files (32 MB).
    public static let minimumStorageHeadroomBytes: Int64 = 32 * 1024 * 1024

    /// Keys mirrored into the App Group `UserDefaults` so the Share Extension matches main-app preferences.
    public enum SharedDefaultsKey {
        public static let colorTheme = "colorTheme"
        public static let appearance = "appearance"
        public static let appLanguage = "appLanguage"
    }

    public static func defaultQueueDirectory(fileManager: FileManager = .default) -> URL? {
        fileManager
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent(queueDirectoryName, isDirectory: true)
    }
}

/// Supported audio formats for Share Extension import.
public enum ShareImportFormat {
    /// Canonical formats displayed in documentation and UI.
    public static let canonicalExtensions: [String] = [
        "mp3", "aac", "m4a", "alac", "flac", "wav", "aiff",
    ] + OggAudio.extensions

    /// Accepted file extensions (includes `.aif` alias for AIFF).
    public static let supportedExtensionsSet: Set<String> = Set(canonicalExtensions + ["aif"])

    public static func normalizedExtension(of filename: String) -> String {
        (filename as NSString).pathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    public static func isSupported(filename: String) -> Bool {
        let ext = normalizedExtension(of: filename)
        guard !ext.isEmpty else { return false }
        return supportedExtensionsSet.contains(ext)
    }

    public static func isSupported(url: URL) -> Bool {
        isSupported(filename: url.lastPathComponent)
    }

    /// Maps common audio UTType identifiers to a file extension when a shared item lacks one.
    public static func inferredExtension(fromUTTypeIdentifier identifier: String) -> String? {
        switch identifier.lowercased() {
        case "public.mp3":
            return "mp3"
        case "public.aac-audio":
            return "aac"
        case "public.mpeg-4-audio":
            return "m4a"
        case "org.xiph.opus", "org.xiph.ogg-opus", "public.opus-audio":
            return "opus"
        case "org.xiph.ogg", "org.xiph.ogg-audio", "org.xiph.vorbis", "org.xiph.ogg-vorbis":
            return "ogg"
        case "org.xiph.flac":
            return "flac"
        case "com.microsoft.waveform-audio":
            return "wav"
        case "public.aiff-audio", "public.aifc-audio":
            return "aiff"
        default:
            return nil
        }
    }
}

/// A single audio file staged in the App Group container waiting for the main app to import.
public struct ShareImportItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let stagedFilename: String
    public let originalFilename: String
    public let fileSize: Int64
    public let sha256: String?
    public let createdAt: Date

    public init(
        id: String,
        stagedFilename: String,
        originalFilename: String,
        fileSize: Int64,
        sha256: String?,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.stagedFilename = stagedFilename
        self.originalFilename = originalFilename
        self.fileSize = fileSize
        self.sha256 = sha256
        self.createdAt = createdAt
    }
}

public enum ShareImportStageOutcome: Equatable, Sendable {
    case staged(ShareImportItem)
    case duplicateInQueue(existingFilename: String)
}

public enum ShareImportQueueError: Error, Equatable, Sendable {
    case containerUnavailable
    case unsupportedFormat(String)
    case insufficientStorage
    case emptyFile(String)
    case readFailed(String)
    case manifestCorrupted
}

private struct ShareImportManifest: Codable {
    var version: Int = 1
    var items: [ShareImportItem] = []
}

/// Crash-safe, file-coordinated staging queue stored inside the shared App Group container.
/// The Share Extension stages audio files here; the main app consumes them on launch / foreground.
public struct ShareImportQueue: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static func appGroupQueue(fileManager: FileManager = .default) -> ShareImportQueue? {
        guard let dir = ShareImportConstants.defaultQueueDirectory(fileManager: fileManager) else {
            return nil
        }
        return ShareImportQueue(directory: dir)
    }

    public var manifestURL: URL {
        directory.appendingPathComponent(ShareImportConstants.manifestFilename)
    }

    public func fileURL(for item: ShareImportItem) -> URL {
        directory.appendingPathComponent(item.stagedFilename)
    }

    /// Ensures the staging directory exists.
    public func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Copies a source file into the staging directory atomically (`.part` -> final filename) and records it in the manifest.
    public func stageFile(
        from sourceURL: URL,
        originalFilename rawFilename: String? = nil,
        availableCapacityBytes: Int64? = nil
    ) throws -> ShareImportStageOutcome {
        let candidateName = rawFilename?.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalFilename = WiFiTransferFilename.sanitize(
            (candidateName?.isEmpty == false ? candidateName! : sourceURL.lastPathComponent),
            fallbackExtension: sourceURL.pathExtension.isEmpty ? "bin" : sourceURL.pathExtension
        )

        guard ShareImportFormat.isSupported(filename: originalFilename) else {
            throw ShareImportQueueError.unsupportedFormat(originalFilename)
        }

        let fm = FileManager.default
        let sourceSize: Int64
        do {
            let attrs = try fm.attributesOfItem(atPath: sourceURL.path)
            sourceSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        } catch {
            throw ShareImportQueueError.readFailed(originalFilename)
        }

        guard sourceSize > 0 else {
            throw ShareImportQueueError.emptyFile(originalFilename)
        }

        let ext = ShareImportFormat.normalizedExtension(of: originalFilename)
        if OggAudio.extensions.contains(ext), try OggAudio.codec(of: sourceURL, forExtension: ext) == nil {
            throw ShareImportQueueError.unsupportedFormat(originalFilename)
        }
        try ensureDirectory()

        let available = availableCapacityBytes ?? Self.volumeAvailableCapacity(at: directory)
        if let available, available < sourceSize + ShareImportConstants.minimumStorageHeadroomBytes {
            throw ShareImportQueueError.insufficientStorage
        }

        let id = UUID().uuidString
        let finalFilename = "\(id).\(ext)"
        let partialURL = directory.appendingPathComponent("\(id).\(ShareImportConstants.partialFileExtension)")
        let finalURL = directory.appendingPathComponent(finalFilename)

        defer {
            if fm.fileExists(atPath: partialURL.path) {
                try? fm.removeItem(at: partialURL)
            }
        }

        do {
            try fm.copyItem(at: sourceURL, to: partialURL)
        } catch let error as NSError
            where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError
        {
            throw ShareImportQueueError.insufficientStorage
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC) {
            throw ShareImportQueueError.insufficientStorage
        } catch {
            throw ShareImportQueueError.readFailed(originalFilename)
        }

        #if canImport(CryptoKit)
            let digest = (try? FileFingerprint.read(partialURL))?.sha256
        #else
            let digest: String? = nil
        #endif

        var outcome: ShareImportStageOutcome?
        try coordinateManifest { manifest in
            if let digest,
                let existing = manifest.items.first(where: {
                    $0.fileSize == sourceSize && $0.sha256 == digest
                        && fm.fileExists(atPath: fileURL(for: $0).path)
                })
            {
                outcome = .duplicateInQueue(existingFilename: existing.originalFilename)
                return false
            }

            try fm.moveItem(at: partialURL, to: finalURL)
            let item = ShareImportItem(
                id: id,
                stagedFilename: finalFilename,
                originalFilename: originalFilename,
                fileSize: sourceSize,
                sha256: digest
            )
            manifest.items.append(item)
            outcome = .staged(item)
            return true
        }

        guard let outcome else {
            throw ShareImportQueueError.readFailed(originalFilename)
        }
        return outcome
    }

    /// Returns all currently staged items whose files still exist on disk, pruning stale manifest entries.
    public func pendingItems() -> [ShareImportItem] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }
        var valid: [ShareImportItem] = []
        _ = try? coordinateManifest { manifest in
            let beforeCount = manifest.items.count
            manifest.items = manifest.items.filter { fm.fileExists(atPath: fileURL(for: $0).path) }
            valid = manifest.items
            return manifest.items.count != beforeCount
        }
        return valid
    }

    /// Removes a processed item from both the manifest and disk.
    public func removeItem(id: String) {
        let fm = FileManager.default
        var removedFilename: String?
        _ = try? coordinateManifest { manifest in
            guard let index = manifest.items.firstIndex(where: { $0.id == id }) else { return false }
            removedFilename = manifest.items.remove(at: index).stagedFilename
            return true
        }
        if let removedFilename {
            let url = directory.appendingPathComponent(removedFilename)
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
            }
        }
    }

    /// Removes orphaned `.part` files left behind by interrupted transfers and unreferenced files
    /// older than `orphanAgeSeconds`.
    public func cleanupOrphans(orphanAgeSeconds: TimeInterval = 300) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return }
        // Keep publication of new files and cleanup under the same coordination lock.
        // A failed manifest read must never be interpreted as an empty queue.
        try? coordinateManifest { manifest in
            let referenced = Set(manifest.items.map(\.stagedFilename))
            let now = Date()
            let entries = try fm.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
            for url in entries {
                let name = url.lastPathComponent
                guard name != ShareImportConstants.manifestFilename,
                    !name.hasPrefix(ShareImportConstants.manifestBackupPrefix),
                    !referenced.contains(name),
                    let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                    values.isRegularFile == true, let modified = values.contentModificationDate,
                    now.timeIntervalSince(modified) >= orphanAgeSeconds
                else { continue }
                try? fm.removeItem(at: url)
            }
            return false
        }
    }

    private func coordinateManifest(_ mutate: (inout ShareImportManifest) throws -> Bool) throws {
        var coordinationError: NSError?
        var bodyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: manifestURL, options: .forMerging, error: &coordinationError) { url in
            do {
                let fm = FileManager.default
                var manifest = ShareImportManifest()
                var needsWrite = false
                let data: Data?
                do {
                    data = try Data(contentsOf: url)
                } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
                    data = nil
                } catch {
                    throw ShareImportQueueError.manifestCorrupted
                }
                if let data {
                    if let decoded = try? JSONDecoder().decode(ShareImportManifest.self, from: data) {
                        manifest = decoded
                    } else {
                        // Preserve the unreadable manifest, then recover items from the staged files
                        // instead of silently overwriting the queue with an empty list.
                        let backupName =
                            "\(ShareImportConstants.manifestBackupPrefix)\(UUID().uuidString).json"
                        let backupURL = directory.appendingPathComponent(backupName)
                        do {
                            try fm.copyItem(at: url, to: backupURL)
                        } catch {
                            throw ShareImportQueueError.manifestCorrupted
                        }
                        manifest = try recoveredManifest(fileManager: fm)
                        needsWrite = true
                    }
                } else {
                    // A crash can leave completed files without a manifest.
                    manifest = try recoveredManifest(fileManager: fm)
                    needsWrite = !manifest.items.isEmpty
                }
                let changed = try mutate(&manifest)
                if changed || needsWrite {
                    let encoded = try JSONEncoder().encode(manifest)
                    try encoded.write(to: url, options: .atomic)
                }
            } catch {
                bodyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let bodyError { throw bodyError }
    }

    /// Rebuilds queue entries from staged files when the manifest can no longer be decoded.
    private func recoveredManifest(fileManager fm: FileManager) throws -> ShareImportManifest {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        var items: [ShareImportItem] = []
        for url in urls {
            let name = url.lastPathComponent
            guard name != ShareImportConstants.manifestFilename,
                !name.hasPrefix(ShareImportConstants.manifestBackupPrefix),
                ShareImportFormat.isSupported(filename: name)
            else { continue }
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true,
                let size = values.fileSize, size > 0
            else { continue }
            #if canImport(CryptoKit)
                let digest = (try? FileFingerprint.read(url))?.sha256
            #else
                let digest: String? = nil
            #endif
            items.append(
                ShareImportItem(
                    id: UUID().uuidString,
                    stagedFilename: name,
                    originalFilename: name,
                    fileSize: Int64(size),
                    sha256: digest,
                    createdAt: values.contentModificationDate ?? Date()
                )
            )
        }
        items.sort { $0.stagedFilename < $1.stagedFilename }
        var manifest = ShareImportManifest()
        manifest.items = items
        return manifest
    }

    private static func volumeAvailableCapacity(at url: URL) -> Int64? {
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
            let important = values.volumeAvailableCapacityForImportantUsage,
            important > 0
        {
            return important
        }
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
            let capacity = values.volumeAvailableCapacity
        {
            return Int64(capacity)
        }
        return nil
    }
}
