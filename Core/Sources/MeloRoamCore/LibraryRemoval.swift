import Foundation

/// Captures exactly the tracks and file sources shown in the confirmation.
public struct LibraryRemoval: Sendable {
    public let tracks: [LocalTrack]
    public let importedCount: Int
    public var linkedCount: Int { tracks.count - importedCount }
    private let version: UUID

    public init?(ids: Set<String>, index: LocalLibraryIndex) {
        guard !ids.isEmpty else { return nil }
        let selected = index.tracks.filter { ids.contains($0.id) }
        guard selected.count == ids.count else { return nil }
        tracks = selected
        importedCount = selected.count { $0.folderID == nil }
        version = index.tracksVersion
    }

    /// Run off the main thread. Reject stale confirmations before touching the first file.
    public func perform(in directory: URL, index: LocalLibraryIndex, progress: Progress) throws -> Set<String> {
        guard index.tracksVersion == version else { throw BatchError.stale }
        let linkedFolders = Set(index.folders.map(\.id))
        var removed = Set<String>()
        for (offset, track) in tracks.enumerated() {
            if let folderID = track.folderID {
                // Linked paths are never opened. Hiding works even when the folder is offline.
                if linkedFolders.contains(folderID) { removed.insert(track.id) }
            } else if Self.deleteCopy(track, in: directory) {
                removed.insert(track.id)
            }
            if (offset + 1).isMultiple(of: 20) || offset + 1 == tracks.count {
                progress.completedUnitCount = Int64(offset + 1)
            }
        }
        return removed
    }

    private static func deleteCopy(_ track: LocalTrack, in directory: URL) -> Bool {
        let file = directory.appendingPathComponent(track.filename, isDirectory: false)
        guard MusicFolderScan.relativePath(of: file, in: directory) == track.filename else { return false }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { return false }
            #if canImport(CryptoKit)
                // Files can replace a library copy while the selection sheet is open.
                if let expected = track.fingerprint,
                    try FileFingerprint.read(file, cached: expected).sha256 != expected.sha256
                {
                    return false
                }
            #endif
            // Never recursively remove a directory, even if the file was swapped after the check.
            return unlink(file.path) == 0 || errno == ENOENT
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            // Match single-song removal when the copy was already deleted in Files.
            return true
        } catch {
            return false
        }
    }
}
