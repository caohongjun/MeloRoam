import CryptoKit
import UIKit
import MeloRoamCore

enum MusicImportResult {
    case added(String)
    /// The song already in the library with the same contents.
    case duplicate(of: String)
    /// The free library track limit has been reached.
    case quotaReached

    /// The library song for the file when committed or already present.
    var trackID: String? {
        switch self {
        case .added(let id): id
        case .duplicate(let id): id
        case .quotaReached: nil
        }
    }
}

struct MetadataRefreshResult {
    var changed = false
    var failures: [String] = []
}

enum TrackArtworkUpdate: Sendable {
    case keep
    case replace(Data)
    case restoreFromFile
}

/// A song the launch-time metadata check may need to reread.
private struct MetadataCheck: Sendable {
    let track: LocalTrack
    let url: URL
    let needsMetadata: Bool
    let artwork: URL?
    var artworkMissing = false
    /// Looks at the files; nil when the song's file is gone or nothing needs doing.
    func checked() -> MetadataCheck? {
        var check = self
        check.artworkMissing = artwork.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
        guard needsMetadata || check.artworkMissing, FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return check
    }
}

struct FolderSyncResult {
    var addedIDs: [String] = []
    var duplicates = 0
    /// Valid new songs left unindexed because the free track quota is full.
    var quotaSkipped = 0
    /// iCloud songs asked to download; they're added by a later scan.
    var downloading = 0
    var removed: [LocalTrack] = []
    var failures: [String] = []
    /// Songs whose files were moved or renamed inside the folder.
    var moved = 0
}

/// Owns imported copies, and indexes linked folders where they are. Imported songs never depend on
/// a provider URL; linked songs need their folder, which is reopened from a bookmark at launch.
@MainActor
final class LocalMusicLibrary {
    private let root: URL
    private var manifest: URL { LibraryLocations.index }
    /// Where a cover saved from a song's tags is. Covers are kept apart from the music, so Files
    /// shows only songs in MeloRoam's folder.
    private func artworkFile(_ name: String) -> URL { LibraryLocations.artwork.appendingPathComponent(name) }
    /// When the index was last written, and whether changes made since are waiting for `flush()`.
    private var lastSaved = Date.distantPast
    private var unsaved = false
    /// The latest write, which runs after the one before it; see `write()`.
    private var writing: Task<Void, Never>?
    private var writeGeneration = 0
    private var revision = 0
    /// Told when writing the index fails. The changes stay in memory and the next save retries.
    var onSaveFailure: (@MainActor (Error) -> Void)?
    /// Live entitlement status checked before committing new tracks.
    var entitlementStatusProvider: (@MainActor () -> ProEntitlementStatus)?
    private var currentEntitlementStatus: ProEntitlementStatus { entitlementStatusProvider?() ?? .free }
    /// Linked folders by ID, with security-scoped access held for as long as the app runs.
    private var folderURLs: [String: URL] = [:]
    private(set) var index: LocalLibraryIndex {
        // Folder changes, such as a rescan's time, leave the songs' lookup tables as they are.
        didSet {
            revision += 1
            if index.tracksVersion != oldValue.tracksVersion {
                trackCache = nil
                fingerprintCache = nil
            }
        }
    }
    private var trackCache: [String: LocalTrack]?
    /// O(1) lookup by "\(size):\(sha256)" so batch imports don't scan the whole library per track.
    private var fingerprintCache: [String: LocalTrack]?
    /// The track for `id`. Looked up per cover and per play, so it's indexed once per change.
    func track(_ id: String) -> LocalTrack? {
        if let trackCache { return trackCache[id] }
        let value = Dictionary(index.tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        trackCache = value
        return value[id]
    }
    /// Artwork content hashes by song ID, so identical covers saved per song compare equal.
    private var artworkKeys: [String: String] = [:]

    /// A saved library as read from disk, before it's opened on the main actor.
    struct Stored: Sendable {
        let index: LocalLibraryIndex
        /// Copies kept by older versions were dropped, so the file should be written again.
        let compacted: Bool
    }
    /// Reads the saved index. Decoding a large library takes a while, so this runs off the main thread.
    /// Call `LibraryLocations.moveSavedData()` first.
    nonisolated static func read() throws -> Stored {
        LibraryLocations.moveSavedArtwork()
        VorbisPlayback.removeAbandonedFiles()
        let manifest = LibraryLocations.index
        guard FileManager.default.fileExists(atPath: manifest.path) else {
            return Stored(index: LocalLibraryIndex(), compacted: false)
        }
        var index = try JSONDecoder().decode(LocalLibraryIndex.self, from: Data(contentsOf: manifest))
        index.cleanBatchFiles(manifest: manifest, artwork: LibraryLocations.artwork)
        let compacted = index.compact()
        let migrated = index.migrateLinkedFolderAssociations()
        return Stored(index: index, compacted: compacted || migrated)
    }
    init(_ stored: Stored) {
        root = LibraryLocations.music
        index = stored.index
        if stored.compacted { write() }
    }

    private enum SaveTiming {
        case now
        /// While adding many songs: at most every few seconds, since each write encodes the whole
        /// library. `flush()` writes what's left.
        case batched
        /// For changes that are cheap to lose, such as when a folder was last scanned: written with
        /// the next save, or by `flush()` when the app leaves the foreground.
        case later
    }
    /// Updates the index and writes it off the main thread.
    private func save(_ value: LocalLibraryIndex, _ timing: SaveTiming = .now) {
        index = value
        unsaved = true
        switch timing {
        case .now: write()
        case .batched: if Date().timeIntervalSince(lastSaved) >= 3 { write() }
        case .later: break
        }
    }
    /// Writes changes left by batched and later saves.
    func flush() {
        if unsaved { write() }
    }
    /// Waits for writes already started, for example before the app is suspended.
    func waitForWrites() async {
        var current = writing
        while let task = current {
            await task.value
            current = writing == task ? nil : writing
        }
    }
    /// Encodes and writes the index on a background thread. Writes run in order, and one that a
    /// newer save replaces before it starts is skipped, since the newer one writes the same changes.
    private func write() {
        unsaved = false
        lastSaved = Date()
        writeGeneration += 1
        let generation = writeGeneration
        let previous = writing
        let manifest = manifest
        writing = Task {
            await previous?.value
            guard generation == writeGeneration else { return }
            let value = index
            do {
                try await Task.detached(priority: .utility) {
                    try JSONEncoder().encode(value).write(to: manifest, options: .atomic)
                }.value
            } catch {
                unsaved = true
                onSaveFailure?(error)
            }
        }
    }

    // MARK: Linked folders

    /// True until the bookmarks have been resolved, so folders don't flash as unavailable at launch.
    func isAvailable(_ folderID: String) -> Bool { !foldersOpened || folderURLs[folderID] != nil }

    /// Where a song's file lives, or nil when its linked folder can't be opened.
    func url(for track: LocalTrack) -> URL? {
        guard let folderID = track.folderID else { return root.appendingPathComponent(track.filename) }
        return folderURLs[folderID]?.appendingPathComponent(track.filename)
    }

    /// "MeloRoam" for imported copies, or the linked folder and path.
    func location(of track: LocalTrack) -> String {
        guard let folderID = track.folderID else { return "MeloRoam" }
        let folderName = index.folder(folderID)?.name ?? L("Linked folder")
        return "\(folderName)/\(track.filename)"
    }

    private(set) var foldersOpened = false
    var allowsLinkedFolderAccess = false
    private var opening: Task<Void, Never>?

    /// Reopens linked folders from their bookmarks. Resolving a bookmark asks the Files provider, which
    /// can block for seconds (iCloud Drive), so it never runs on the main thread or during launch.
    func openLinkedFolders() async {
        guard allowsLinkedFolderAccess, !foldersOpened else { return }
        if let opening {
            await opening.value
            return
        }
        let folders = index.folders
        let task = Task {
            let results = await Task.detached(priority: .userInitiated) { Self.resolve(folders) }.value
            var updated = index
            // A folder unlinked while its bookmark resolved stays closed.
            for result in results where index.folder(result.folder.id) != nil {
                folderURLs[result.folder.id] = result.url
                if let renewed = result.renewed, var current = updated.folder(renewed.id) {
                    // Keep any songs hidden while the file provider was resolving the bookmark.
                    current.bookmark = renewed.bookmark
                    current.name = renewed.name
                    updated.updateFolder(current)
                    updated.renameFolderRoot(
                        sourceID: LibraryFolder.linkedSourceID(renewed.id), name: renewed.name)
                }
            }
            if updated.folders != index.folders || updated.libraryFolders != index.libraryFolders { save(updated) }
            foldersOpened = true
        }
        opening = task
        await task.value
        opening = nil
    }

    private struct ResolvedFolder: Sendable {
        let folder: LinkedFolder
        let url: URL
        let renewed: LinkedFolder?
    }

    private nonisolated static func resolve(_ folders: [LinkedFolder]) -> [ResolvedFolder] {
        var results: [ResolvedFolder] = []
        for folder in folders {
            var stale = false
            guard
                let url = try? URL(
                    resolvingBookmarkData: folder.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            else { continue }
            let access = url.startAccessingSecurityScopedResource()
            guard access || FileManager.default.isReadableFile(atPath: url.path) else { continue }
            var renewed: LinkedFolder?
            // A renamed or moved folder still resolves; refresh its bookmark and name.
            if stale || folder.name != url.lastPathComponent, let bookmark = try? url.bookmarkData() {
                var value = folder
                value.bookmark = bookmark
                value.name = url.lastPathComponent
                renewed = value
            }
            results.append(ResolvedFolder(folder: folder, url: url, renewed: renewed))
        }
        return results
    }

    /// True when `url` matches an already linked folder so re-picking it does not count as a new folder.
    func matchesLinkedFolder(_ url: URL) -> Bool {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        return index.folders.contains { folder in
            folderURLs[folder.id].map { $0.standardizedFileURL.resolvingSymlinksInPath() == target } ?? false
        }
    }

    /// Links a folder the user picked. Picking an already linked folder, or reconnecting one with
    /// `replacing`, keeps its songs.
    func link(_ url: URL, replacing id: String? = nil) throws -> LinkedFolder {
        if url.standardizedFileURL.resolvingSymlinksInPath() == root.standardizedFileURL.resolvingSymlinksInPath()
            || MusicFolderScan.relativePath(of: url, in: root) != nil
        {
            throw LocalLibraryError.ownFolder
        }
        let access = url.startAccessingSecurityScopedResource()
        do {
            let bookmark = try url.bookmarkData()
            let target = url.standardizedFileURL.resolvingSymlinksInPath()
            let existing =
                id.flatMap(index.folder)
                ?? index.folders.first { folder in
                    folderURLs[folder.id].map { $0.standardizedFileURL.resolvingSymlinksInPath() == target } ?? false
                }
            var folder = existing ?? LinkedFolder(name: url.lastPathComponent, bookmark: bookmark)
            folder.bookmark = bookmark
            folder.name = url.lastPathComponent
            var updated = index
            if existing != nil {
                updated.renameFolderRoot(sourceID: LibraryFolder.linkedSourceID(folder.id), name: folder.name)
            }
            updated.addFolder(folder)
            save(updated)
            if let previous = folderURLs[folder.id], previous != url { previous.stopAccessingSecurityScopedResource() }
            folderURLs[folder.id] = url
            return folder
        } catch {
            if access { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    /// Unlinks a folder and forgets its songs. The folder and its files aren't touched.
    func unlink(_ id: String) throws -> [LocalTrack] {
        var updated = index
        let removed = updated.removeFolder(id)
        save(updated)
        folderURLs.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
        deleteArtwork(of: removed)
        return removed
    }

    /// Lets songs removed from MeloRoam come back on the next scan.
    func showHidden(in id: String) throws {
        guard var folder = index.folder(id) else { return }
        folder.hidden = []
        folder.skipped = []
        var updated = index
        updated.updateFolder(folder)
        save(updated)
    }

    /// Brings the index in line with a linked folder: adds new files, follows moved or renamed ones
    /// (matched by content, so playlists keep them), and drops songs whose files are gone.
    func syncFolder(_ id: String, progress: (String) -> Void) async throws -> FolderSyncResult {
        guard let folder = index.folder(id) else { return FolderSyncResult() }
        guard let directory = folderURLs[id] else { throw LocalLibraryError.folderUnavailable(folder.name) }
        progress(L("Scanning \(folder.name)…"))
        let scan = try await Self.coordinatedRead(directory) { try MusicFolderScan.scan($0) }
        var result = FolderSyncResult()
        result.failures = scan.warnings
        for placeholder in scan.placeholders {
            if (try? FileManager.default.startDownloadingUbiquitousItem(at: placeholder)) != nil {
                result.downloading += 1
            }
        }
        let paths = scan.files.compactMap { MusicFolderScan.relativePath(of: $0, in: directory) }
        let changes = LinkedFolderChanges(folderID: id, scanned: paths, index: index)
        let absent = changes.missing
        var missing = await Task.detached(priority: .userInitiated) {
            scan.missingTracks(in: directory, among: absent)
        }.value
        var candidates: [(path: String, file: URL, fingerprint: FileFingerprint)] = []
        for (position, path) in changes.added.enumerated() {
            progress(L("Checking \(position + 1) of \(changes.added.count) in \(folder.name)…"))
            let file = directory.appendingPathComponent(path)
            do {
                let fingerprint = try await Self.fingerprint(file)
                if let source = LinkedFolderChanges.moveSource(for: fingerprint, among: missing) {
                    missing.removeAll { $0.id == source.id }
                    var updated = index
                    updated.replace(source.moved(to: path))
                    updated.moveTrackAssociation(
                        trackID: source.id, sourceID: LibraryFolder.linkedSourceID(id),
                        to: FolderPlacement(
                            sourceID: LibraryFolder.linkedSourceID(id), rootName: folder.name, relativePath: path))
                    save(updated, .batched)
                    result.moved += 1
                    continue
                }
                candidates.append((path, file, fingerprint))
            } catch {
                result.failures.append("\(path): \(error.localizedDescription)")
            }
        }
        // A folder that reads as empty while it still has songs is more likely unreachable than
        // emptied; keep the songs rather than wiping them.
        if paths.isEmpty && scan.placeholders.isEmpty && !index.tracks(inFolder: id).isEmpty {
            result.failures.insert(
                L("\(folder.name) looks empty, so no songs were removed. Unlink it in Settings to remove them."
                ),
                at: 0)
            missing = []
        }
        if !missing.isEmpty {
            var removedUpdated = index
            for track in missing { removedUpdated.remove(track.id) }
            save(removedUpdated, .batched)
            deleteArtwork(of: missing)
        }
        var skipped: [String] = []
        for (position, candidate) in candidates.enumerated() {
            progress(L("Adding \(position + 1) of \(candidates.count) from \(folder.name)…"))
            do {
                // A song from a folder that was unlinked and linked again keeps its old ID.
                let added = try await addTrack(
                    id: index.retiredID(for: candidate.fingerprint) ?? UUID().uuidString,
                    file: candidate.file,
                    filename: candidate.path,
                    originalFilename: candidate.file.lastPathComponent,
                    fingerprint: candidate.fingerprint,
                    folderID: id,
                    placement: FolderPlacement(
                        sourceID: LibraryFolder.linkedSourceID(id), rootName: folder.name,
                        relativePath: candidate.path),
                    associateExisting: false
                )
                switch added {
                case .added(let songID):
                    result.addedIDs.append(songID)
                case .duplicate:
                    result.duplicates += 1
                    skipped.append(candidate.path)
                case .quotaReached:
                    // Leave out of `skipped` so unlocking Pro and rescanning picks it up cleanly.
                    result.quotaSkipped += 1
                }
            } catch {
                result.failures.append("\(candidate.path): \(error.localizedDescription)")
            }
        }
        var updated = index
        if var scanned = updated.folder(id) {
            scanned.lastScan = Date()
            // Removing missing songs above may have cleared the list; paths no longer present are dropped.
            let pending = scan.placeholders.compactMap { MusicFolderScan.relativePath(of: $0, in: directory) }
            let present = Set(paths + pending)
            scanned.skipped = scanned.skipped.filter(present.contains) + skipped
            updated.updateFolder(scanned)
        }
        // A rescan that changed no songs only records when it ran, which needn't be written now.
        let changedSongs = !missing.isEmpty || !result.addedIDs.isEmpty || result.moved > 0
        save(updated, changedSongs ? .now : .later)
        result.removed = missing
        return result
    }

    private func deleteArtwork(of tracks: [LocalTrack]) {
        for artwork in tracks.compactMap(\.artworkFilename) where !artwork.hasPrefix("batch-") {
            try? FileManager.default.removeItem(at: artworkFile(artwork))
        }
    }

    /// Copies a file into MeloRoam's folder. App-owned temporary copies (from the Files picker or
    /// another app's "Open in") are moved. The picker can retain a failed copy for retry.
    func importFile(
        _ source: URL, originalFilename overrideFilename: String? = nil, retainOnFailure: Bool = false,
        placement: FolderPlacement? = nil, scannedSize: Int? = nil
    ) async throws -> MusicImportResult {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let resolvedSource = MusicFolderScan.placeholderTarget(source) ?? source
        // A file opened from MeloRoam's own folder in Files is already in place.
        if MusicFolderScan.relativePath(of: resolvedSource, in: root) != nil {
            return try await addExistingFile(resolvedSource, placement: placement)
        }
        if let placement, !canCommitNewTrack {
            // Once full, compare potential duplicates in place instead of copying the entire
            // remainder of the folder. The commit path below still checks the live allowance.
            if let scannedSize, scannedSize > 0,
                !index.tracks.contains(where: { $0.fingerprint?.size == Int64(scannedSize) })
            {
                return .quotaReached
            }
            let fingerprint = try await Self.fingerprint(resolvedSource)
            if let existing = try await verifiedMatch(for: fingerprint) {
                associateExistingTrack(existing.id, placement)
                return .duplicate(of: existing.id)
            }
            guard canCommitNewTrack else { return .quotaReached }
        }
        let temporary = Self.isAppOwnedTemporary(resolvedSource)
        var completed = false
        defer {
            if temporary && (completed || !retainOnFailure) { try? FileManager.default.removeItem(at: resolvedSource) }
        }
        let id = UUID().uuidString
        let displayFilename = overrideFilename ?? resolvedSource.lastPathComponent
        let ext = resolvedSource.pathExtension.lowercased()
        let filename = ext.isEmpty ? id : "\(id).\(ext)"
        let destination = root.appendingPathComponent(filename)
        var committed = false
        // File providers (including iCloud Drive) may need time to materialize cloud files;
        // keep that work off the UI thread.
        let moved = await Task.detached(priority: .userInitiated) {
            temporary && (try? FileManager.default.moveItem(at: resolvedSource, to: destination)) != nil
        }.value
        defer {
            if moved && !completed && retainOnFailure {
                try? FileManager.default.moveItem(at: destination, to: resolvedSource)
            }
            if !committed { try? FileManager.default.removeItem(at: destination) }
        }
        if !moved {
            let isDirectory = (try? resolvedSource.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                throw LocalLibraryError.unsupported(displayFilename)
            }
            let isUbiquitous = (try? resolvedSource.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) ?? false
            if isUbiquitous {
                let status = try? resolvedSource.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                    .ubiquitousItemDownloadingStatus
                if status != .current {
                    try? FileManager.default.startDownloadingUbiquitousItem(at: resolvedSource)
                }
            }
            do {
                try await Self.coordinatedRead(resolvedSource) {
                    try FileManager.default.copyItem(at: $0, to: destination)
                }
            } catch {
                if isUbiquitous {
                    throw LocalLibraryError.iCloudDownloadFailed(displayFilename)
                }
                throw error
            }
        }
        let result = try await addTrack(
            id: id, file: destination, filename: filename, originalFilename: displayFilename, placement: placement)
        // Return the picker copy to its original temporary path for a session-only retry.
        if case .quotaReached = result, retainOnFailure { return result }
        completed = true
        if case .added = result { committed = true }
        return result
    }

    /// Indexes an audio file the user placed in MeloRoam's folder, where it is, without copying it.
    /// Discovery can report duplicates, but never deletes the user's files.
    func addExistingFile(_ url: URL, placement: FolderPlacement? = nil) async throws -> MusicImportResult {
        guard let filename = MusicFolderScan.relativePath(of: url, in: root) else {
            throw LocalLibraryError.unsupported(url.lastPathComponent)
        }
        if let existing = index.tracks.first(where: { $0.folderID == nil && $0.filename == filename }) {
            associateExistingTrack(existing.id, placement)
            return .duplicate(of: existing.id)
        }
        return try await addTrack(
            id: UUID().uuidString, file: url, filename: filename, originalFilename: url.lastPathComponent,
            placement: placement)
    }

    private var canCommitNewTrack: Bool {
        FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: index.tracks.count, status: currentEntitlementStatus)
    }

    private func addTrack(
        id: String, file: URL, filename: String, originalFilename: String, fingerprint known: FileFingerprint? = nil,
        folderID: String? = nil, placement: FolderPlacement? = nil, associateExisting: Bool = true
    ) async throws -> MusicImportResult {
        let artworkName = id + ".artwork"
        let fingerprint: FileFingerprint
        if let known { fingerprint = known } else { fingerprint = try await Self.fingerprint(file) }
        try Task.checkCancellation()
        if let existing = try await verifiedMatch(for: fingerprint) {
            associateExistingTrack(existing.id, placement, associateExisting)
            return .duplicate(of: existing.id)
        }
        try Task.checkCancellation()
        func rejection() -> MusicImportResult? {
            if let existing = track(matching: fingerprint), url(for: existing) != nil {
                associateExistingTrack(existing.id, placement, associateExisting)
                return .duplicate(of: existing.id)
            }
            guard canCommitNewTrack else { return .quotaReached }
            return nil
        }
        if let result = rejection() { return result }
        let (metadata, artworkData) = try await LocalMetadataReader.readWithArtwork(
            file, validatingImport: originalFilename)
        try Task.checkCancellation()
        // Another importer can commit while metadata is loading. Keep this final check,
        // atomic artwork write and index update together on the main actor without yielding.
        if let result = rejection() { return result }
        var artworkFilename: String?
        if let artworkData {
            try artworkData.write(to: artworkFile(artworkName), options: .atomic)
            artworkFilename = artworkName
        }
        let entry = LocalTrack(
            id: id, filename: filename, title: metadata.title ?? Self.title(fromFilename: originalFilename),
            artist: metadata.artist, album: metadata.album, albumArtist: metadata.albumArtist,
            duration: Self.seconds(metadata.duration), track: metadata.track, disc: metadata.disc,
            artworkFilename: artworkFilename, lyrics: metadata.lyrics, metadata: metadata,
            originalFilename: originalFilename, metadataVersion: LocalMetadataReader.version,
            fingerprint: fingerprint, folderID: folderID
        )
        var updated = index
        updated.append(entry)
        if let placement { updated.place(trackID: id, in: placement) }
        save(updated, .batched)
        return .added(id)
    }

    /// Associates an already imported song with a directory when importing a folder over existing music.
    private func associateExistingTrack(
        _ trackID: String, _ placement: FolderPlacement?, _ enabled: Bool = true
    ) {
        guard enabled, let placement else { return }
        var updated = index
        if updated.place(trackID: trackID, in: placement) { save(updated, .batched) }
    }

    /// A stale index entry must not claim a different file after an in-place replacement.
    private func verifiedMatch(for fingerprint: FileFingerprint) async throws -> LocalTrack? {
        while let existing = track(matching: fingerprint) {
            guard let original = url(for: existing) else { return nil }
            let actual = try await Self.fingerprint(original)
            try Task.checkCancellation()
            guard let current = track(existing.id), current.filename == existing.filename,
                current.fingerprint == existing.fingerprint
            else { continue }
            if actual.sha256 == fingerprint.sha256 && actual.size == fingerprint.size { return current }
            var updated = index
            updated.setFingerprint(actual, for: current.id)
            save(updated, .batched)
        }
        return nil
    }

    private static func fingerprintKey(_ fingerprint: FileFingerprint) -> String {
        "\(fingerprint.size):\(fingerprint.sha256)"
    }

    private func track(matching fingerprint: FileFingerprint) -> LocalTrack? {
        if let fingerprintCache {
            return fingerprintCache[Self.fingerprintKey(fingerprint)]
        }
        var table: [String: LocalTrack] = [:]
        table.reserveCapacity(index.tracks.count)
        for item in index.tracks {
            guard let fp = item.fingerprint else { continue }
            let key = Self.fingerprintKey(fp)
            if table[key] == nil { table[key] = item }
        }
        fingerprintCache = table
        return table[Self.fingerprintKey(fingerprint)]
    }

    func filesForRefresh() async throws -> MusicFolderScan {
        let directory = root
        return try await Task.detached(priority: .userInitiated) { try MusicFolderScan.scan(directory) }.value
    }

    /// Runs `body` off the main thread with coordinated read access, so a file provider such as
    /// iCloud Drive can download or settle the item first.
    private nonisolated static func coordinatedRead<Value: Sendable>(
        _ url: URL, _ body: @escaping @Sendable (URL) throws -> Value
    ) async throws -> Value {
        try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var result: Result<Value, Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result { try body(url) }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw CocoaError(.fileReadUnknown) }
            return try result.get()
        }.value
    }

    func unindexedFiles(_ files: [URL]) -> [URL] {
        let indexed = Set(index.tracks(inFolder: nil).map(\.filename))
        return files.filter { url in
            MusicFolderScan.relativePath(of: url, in: root).map { !indexed.contains($0) } ?? false
        }
    }

    /// Drops songs whose files were deleted from MeloRoam's folder (for example in the Files app).
    func removeMissingFiles(after scan: MusicFolderScan) async -> [LocalTrack] {
        let tracks = index.tracks(inFolder: nil), root = root
        let missing = await Task.detached(priority: .userInitiated) {
            scan.missingTracks(in: root, among: tracks)
        }.value
        // Songs removed while the files were checked are already gone.
        let current = missing.filter { track($0.id) != nil }
        guard !current.isEmpty else { return [] }
        var updated = index
        for track in current { updated.remove(track.id) }
        save(updated)
        deleteArtwork(of: current)
        return current
    }

    /// Computes fingerprints only for legacy tracks that do not have one yet, avoiding a full-library
    /// coordinated scan on every single-song or batch import.
    func ensureMissingFingerprints() async throws -> [String] {
        let missing = index.tracks.filter { $0.fingerprint == nil }
        guard !missing.isEmpty else { return [] }
        var updates: [String: FileFingerprint?] = [:]
        var failures: [String] = []
        for track in missing {
            try Task.checkCancellation()
            guard let url = url(for: track),
                track.folderID == nil || FileManager.default.fileExists(atPath: url.path)
            else { continue }
            do {
                updates[track.id] = try await Self.fingerprint(url, cached: nil)
            } catch {
                failures.append("\(track.originalFilename ?? track.filename): \(error.localizedDescription)")
            }
        }
        if !updates.isEmpty {
            var updated = index
            updated.applyFingerprints(updates)
            save(updated)
        }
        return failures
    }

    /// Updates legacy and changed files without loading their contents into memory.
    func refreshFingerprints(progress: ((Int, Int) -> Void)? = nil) async throws -> [String] {
        var updates: [String: FileFingerprint?] = [:]
        var failures: [String] = []
        let tracks = index.tracks
        progress?(0, tracks.count)
        for (position, track) in tracks.enumerated() {
            defer { progress?(position + 1, tracks.count) }
            // Unreachable or since-removed linked files are left to the folder's next scan.
            guard let url = url(for: track),
                track.folderID == nil || FileManager.default.fileExists(atPath: url.path)
            else { continue }
            do {
                let fingerprint = try await Self.fingerprint(url, cached: track.fingerprint)
                if fingerprint != track.fingerprint {
                    updates[track.id] = fingerprint
                }
            } catch {
                if track.fingerprint != nil { updates[track.id] = .some(nil) }
                failures.append("\(track.originalFilename ?? track.filename): \(error.localizedDescription)")
            }
        }
        if !updates.isEmpty {
            var updated = index
            updated.applyFingerprints(updates)
            save(updated)
        }
        return failures
    }

    private nonisolated static func fingerprint(_ url: URL, cached: FileFingerprint? = nil) async throws
        -> FileFingerprint
    {
        try await coordinatedRead(url) { try FileFingerprint.read($0, cached: cached) }
    }

    /// Files the system hands MeloRoam as private copies: the picker's and "Open in" inboxes.
    nonisolated static func isAppOwnedTemporary(_ url: URL) -> Bool {
        var roots = [FileManager.default.temporaryDirectory]
        if let documents = try? FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        {
            roots.append(documents.appendingPathComponent("Inbox", isDirectory: true))
        }
        return roots.contains { MusicFolderScan.relativePath(of: url, in: $0) != nil }
    }

    private nonisolated static func seconds(_ duration: Double?) -> Int? {
        duration.flatMap { $0.isFinite ? Int(max(0, $0)) : nil }
    }

    private nonisolated static func title(fromFilename name: String) -> String {
        URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
    }

    /// Re-reads tags when forced or when the reader version changes, and restores artwork whose saved
    /// copy has gone missing. Other files are not reopened, so launch-time checks stay cheap.
    /// One unreadable file is reported and skipped; the index is written once at the end.
    func refreshImportedMetadata(force: Bool = false) async throws -> MetadataRefreshResult {
        var result = MetadataRefreshResult()
        var replacements: [String: LocalTrack] = [:]
        let candidates = index.tracks.compactMap { track -> MetadataCheck? in
            let hasCustomArtwork = track.edits?.customArtwork == true
            let needsMetadata = force || track.metadataVersion != LocalMetadataReader.version
            guard needsMetadata || (!hasCustomArtwork && track.artworkFilename != nil), let url = url(for: track)
            else { return nil }
            return MetadataCheck(
                track: track, url: url, needsMetadata: needsMetadata,
                artwork: hasCustomArtwork ? nil : track.artworkFilename.map(artworkFile))
        }
        // Checking thousands of files at launch would stall scrolling, so it's done off the main thread.
        let due = await Task.detached(priority: .utility) { candidates.compactMap { $0.checked() } }.value
        for check in due {
            let track = check.track, url = check.url
            let needsMetadata = check.needsMetadata, artworkMissing = check.artworkMissing
            let hasCustomArtwork = track.edits?.customArtwork == true
            do {
                let (metadata, artworkData) = try await LocalMetadataReader.readWithArtwork(
                    url, includeMetadata: needsMetadata, includeArtwork: !hasCustomArtwork)
                // Missing artwork that can't be recovered is cleared so it isn't retried on every launch.
                var artworkFilename = (!hasCustomArtwork && artworkMissing) ? nil : track.artworkFilename
                if !hasCustomArtwork, let artworkData {
                    let filename = track.id + ".artwork"
                    try artworkData.write(to: artworkFile(filename), options: .atomic)
                    artworkFilename = filename
                }
                let song = track.song
                let refreshed: LocalTrack
                if needsMetadata {
                    // Tags read from the file are authoritative, so removed tags are cleared too.
                    let fallbackTitle = track.originalFilename.map(Self.title(fromFilename:)) ?? song.title
                    refreshed = LocalTrack(
                        id: track.id, filename: track.filename, title: metadata.title ?? fallbackTitle,
                        artist: metadata.artist, album: metadata.album, albumArtist: metadata.albumArtist,
                        duration: Self.seconds(metadata.duration) ?? song.duration,
                        track: metadata.track, disc: metadata.disc, artworkFilename: artworkFilename,
                        lyrics: metadata.lyrics, added: track.added, metadata: metadata,
                        originalFilename: track.originalFilename, metadataVersion: LocalMetadataReader.version,
                        fingerprint: track.fingerprint, edits: track.edits, folderID: track.folderID)
                } else {
                    refreshed = LocalTrack(
                        id: track.id, filename: track.filename, title: song.title, artist: song.artist,
                        album: song.album, albumArtist: song.albumArtist, duration: song.duration,
                        track: song.track, disc: song.discNumber, artworkFilename: artworkFilename,
                        lyrics: track.lyrics, added: track.added, metadata: track.metadata,
                        originalFilename: track.originalFilename, metadataVersion: track.metadataVersion,
                        fingerprint: track.fingerprint, edits: track.edits, folderID: track.folderID)
                }
                replacements[refreshed.id] = refreshed
                result.changed = true
            } catch {
                result.failures.append("\(track.originalFilename ?? track.filename): \(error.localizedDescription)")
            }
        }
        if result.changed {
            var updated = index
            updated.replaceTracks(replacements)
            artworkKeys = [:]
            save(updated)
        }
        return result
    }

    func performBatch(_ operation: BatchOperation) async throws -> BatchResult {
        flush()
        await waitForWrites()
        let snapshot = index, version = revision, generation = writeGeneration
        let url = manifest, status = currentEntitlementStatus
        let prepared = try await Task.detached(priority: .userInitiated) {
            try PreparedBatch(
                operation, index: snapshot, manifest: url, artwork: LibraryLocations.artwork, status: status)
        }.value
        try prepared.commit(
            isCurrent: version == revision && generation == writeGeneration,
            status: currentEntitlementStatus)
        if prepared.index.lastBatch?.id != snapshot.lastBatch?.id {
            index = prepared.index
            unsaved = false
            lastSaved = Date()
            if prepared.result.artworkChanged { artworkKeys.removeAll() }
        }
        return prepared.result
    }

    /// Saves edited tag values in the index; the audio file isn't changed.
    func edit(_ id: String, fields: TrackFields, restoringTags: Bool) throws {
        guard let track = track(id) else { throw LocalLibraryError.missing }
        var updated = index
        updated.replace(track.editing(fields, restoringTags: restoringTags))
        save(updated)
    }

    /// Saves edited tag values and optionally replaces or restores the track's cover art.
    /// Returns true when the saved cover file changed.
    func edit(_ id: String, fields: TrackFields, artwork: TrackArtworkUpdate, restoringTags: Bool) async throws -> Bool
    {
        guard let track = track(id) else { throw LocalLibraryError.missing }
        switch artwork {
        case .keep:
            try edit(id, fields: fields, restoringTags: restoringTags)
            return false
        case .replace(let data):
            let filename = id + ".artwork"
            let destination = artworkFile(filename)
            try await Task.detached(priority: .userInitiated) {
                try data.write(to: destination, options: .atomic)
            }.value
            guard let current = self.track(id) else { throw LocalLibraryError.missing }
            var updated = index
            updated.replace(
                current.editing(
                    fields, artworkFilename: .some(filename), customArtwork: true, restoringTags: restoringTags))
            artworkKeys.removeValue(forKey: id)
            save(updated)
            return true
        case .restoreFromFile:
            let embedded = await originalEmbeddedArtwork(for: id)
            let filename = id + ".artwork"
            let destination = artworkFile(filename)
            let resolvedFilename: String?
            if let embedded {
                try await Task.detached(priority: .userInitiated) {
                    try embedded.write(to: destination, options: .atomic)
                }.value
                resolvedFilename = filename
            } else {
                await Task.detached(priority: .userInitiated) {
                    try? FileManager.default.removeItem(at: destination)
                }.value
                resolvedFilename = nil
            }
            guard let current = self.track(id) else { throw LocalLibraryError.missing }
            var updated = index
            updated.replace(
                current.editing(
                    fields, artworkFilename: .some(resolvedFilename), customArtwork: false, restoringTags: restoringTags
                ))
            artworkKeys.removeValue(forKey: id)
            save(updated)
            return true
        }
    }

    /// Reads the embedded cover image directly from the track's audio file without modifying saved artwork.
    func originalEmbeddedArtwork(for id: String) async -> Data? {
        guard let track = track(id), let fileURL = url(for: track),
            FileManager.default.fileExists(atPath: fileURL.path)
        else { return nil }
        return try? await LocalMetadataReader.readWithArtwork(
            fileURL, includeMetadata: false, includeArtwork: true
        ).artwork
    }

    /// Verify against the reviewed pair while holding coordinated access through deletion.
    /// Linked copies are only hidden, so both URLs need read access in that case.
    func removeReviewedCopy(_ copy: LocalTrack, keeping original: LocalTrack) async throws {
        guard let keptURL = url(for: original), let copyURL = url(for: copy),
            let keptHash = original.fingerprint, let copyHash = copy.fingerprint,
            track(original.id)?.filename == original.filename, track(copy.id)?.filename == copy.filename
        else { throw LocalLibraryError.missing }
        let deleteFile = copy.folderID == nil
        if deleteFile {
            try await Task.detached(priority: .userInitiated) {
                var error: NSError?
                var result: Result<Void, Error>?
                NSFileCoordinator().coordinate(
                    readingItemAt: keptURL, options: [], writingItemAt: copyURL, options: .forDeleting,
                    error: &error
                ) { kept, other in
                    result = Result {
                        try FileFingerprint.verifyPair(
                            keeping: kept, expectedOriginal: keptHash, removing: other, expectedCopy: copyHash)
                        try FileManager.default.removeItem(at: other)
                    }
                }
                if let error { throw error }
                guard let result else { throw CocoaError(.fileReadUnknown) }
                try result.get()
            }.value
        } else {
            guard try await Self.fingerprint(keptURL) == keptHash, try await Self.fingerprint(copyURL) == copyHash
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        guard track(copy.id)?.filename == copy.filename, track(original.id)?.filename == original.filename else {
            throw LocalLibraryError.missing
        }
        var updated = index
        if deleteFile { updated.remove(copy.id) } else { updated.hide(copy.id) }
        save(updated)
        deleteArtwork(of: [copy])
    }

    /// Delete copies in the background, then merge successes into the live index in one write.
    func removeSelected(_ plan: LibraryRemoval, progress: Progress) async throws -> [LocalTrack] {
        let removed = try await Task.detached(priority: .userInitiated) { [root, index] in
            try plan.perform(in: root, index: index, progress: progress)
        }.value
        guard !removed.isEmpty else { return [] }
        let tracks = plan.tracks.filter { removed.contains($0.id) }
        var updated = index
        updated.removeSelectedTracks(removed)
        save(updated)
        let artwork = LibraryLocations.artwork
        await Task.detached(priority: .utility) {
            for track in tracks {
                guard let name = track.artworkFilename, name == track.id + ".artwork",
                    name == (name as NSString).lastPathComponent, !name.hasPrefix("batch-")
                else { continue }
                _ = Darwin.unlink(artwork.appendingPathComponent(name).path)
            }
        }.value
        return tracks
    }

    /// Deletes an imported copy. A linked song is only hidden: its file stays in the folder.
    func remove(_ id: String) throws {
        guard let track = track(id) else { return }
        if track.folderID != nil {
            var updated = index
            updated.hide(id)
            save(updated)
            deleteArtwork(of: [track])
            return
        }
        let previous = index
        var updated = index
        updated.remove(id)
        save(updated)
        let file = root.appendingPathComponent(track.filename)
        do {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        } catch {
            save(previous)
            throw error
        }
        deleteArtwork(of: [track])
    }
    func fileURL(_ id: String) throws -> URL {
        guard let track = track(id) else { throw LocalLibraryError.missing }
        if track.folderID != nil && !allowsLinkedFolderAccess { throw LocalLibraryError.linkedFolderAccessRequired }
        guard let url = url(for: track) else {
            throw LocalLibraryError.folderUnavailable(track.folderID.flatMap(index.folder)?.name ?? "Linked folder")
        }
        if track.folderID != nil {
            // Ask iCloud for songs that aren't on the device. Current files are left alone, and
            // reading a dataless file downloads it on demand.
            let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                .ubiquitousItemDownloadingStatus
            if let status, status != .current { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
            if !FileManager.default.fileExists(atPath: url.path) {
                let placeholder = url.deletingLastPathComponent().appendingPathComponent(
                    ".\(url.lastPathComponent).icloud")
                if FileManager.default.fileExists(atPath: placeholder.path) {
                    throw LocalLibraryError.downloading(track.song.title)
                }
                throw LocalLibraryError.missingFromFolder(index.folder(track.folderID ?? "")?.name ?? "its folder")
            }
        }
        guard FileManager.default.fileExists(atPath: url.path) else { throw LocalLibraryError.missing }
        return url
    }
    /// Where the song's or playlist's saved cover is, or nil when it has none.
    func artworkURL(_ id: String) -> URL? {
        if let filename = track(id)?.artworkFilename {
            return artworkFile(filename)
        }
        if id.hasPrefix("playlist-") {
            let url = artworkFile(id + ".artwork")
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        return nil
    }
    /// Identifies a song's cover by its image data. Songs from one album each save their own copy
    /// of the cover, so their IDs differ while the picture is the same.
    func cachedArtworkKey(_ id: String) -> String? { artworkKeys[id] }
    /// Hashes the cover off the main thread; nil when the song has no cover.
    func loadArtworkKey(_ id: String) async -> String? {
        if let key = artworkKeys[id] { return key }
        guard let filename = track(id)?.artworkFilename else { return nil }
        let url = artworkFile(filename)
        let key = await Task.detached(priority: .utility) {
            (try? Data(contentsOf: url)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        }.value
        guard track(id)?.artworkFilename == filename else { return nil }
        if let key { artworkKeys[id] = key }
        return key
    }

    // MARK: Local lyrics

    func lyrics(for song: Song) async throws -> SongLyrics {
        guard let track = track(song.id) else { throw LocalLibraryError.missing }
        let preferences = index.lyricsByTrack[song.id] ?? LyricsPreferences()
        var matchedText: String?
        if preferences.matchesFiles, track.folderID != nil, allowsLinkedFolderAccess {
            await openLinkedFolders()
            if let audio = url(for: track),
                let file = await Task.detached(
                    priority: .userInitiated,
                    operation: {
                        LyricsFile.match(beside: audio)
                    }
                ).value
            {
                // Unavailable, empty or damaged matches must not hide embedded lyrics.
                matchedText = try? await Self.coordinatedRead(file) { try LyricsFile.read($0) }
            }
        }
        try Task.checkCancellation()
        return await Task.detached(priority: .userInitiated) { [matchedText] in
            SongLyrics(track: track, preferences: preferences, matchedText: matchedText)
        }.value
    }

    nonisolated static func readLyricsFile(_ file: URL) async throws -> String {
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        return try await coordinatedRead(file) { try LyricsFile.read($0) }
    }

    private var pendingLyricsWrite: Task<Void, Never>?

    func setLyrics(_ preferences: LyricsPreferences, for id: String, adjusting: Bool = false) {
        guard track(id) != nil else { return }
        var updated = index
        updated.setLyrics(preferences, for: id)
        pendingLyricsWrite?.cancel()
        save(updated, adjusting ? .later : .now)
        if adjusting {
            // Long presses preview every step but need only one library write.
            pendingLyricsWrite = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                self?.flush()
            }
        }
    }
}

enum LocalLibraryError: LocalizedError {
    case missing, unsupported(String), folderUnavailable(String), downloading(String), ownFolder
    case missingFromFolder(String)
    case linkedFolderAccessRequired
    case iCloudDownloadFailed(String)
    var errorDescription: String? {
        switch self {
        case .missing:
            L("This file is no longer in MeloRoam. Import it again from Files.")
        case .unsupported(let name):
            L("\(name) could not be imported. Choose an audio file supported by your device.")
        case .folderUnavailable(let name):
            L("MeloRoam can’t open “\(name)”. Reconnect it in Settings → Music Folders.")
        case .linkedFolderAccessRequired:
            L("Confirm internet access to play songs from linked folders.")
        case .downloading(let title):
            L("“\(title)” is downloading from iCloud. Try again in a moment.")
        case .missingFromFolder(let name):
            L("This song is no longer in “\(name)”. It was moved or deleted in Files; rescan the folder in Settings → Music Folders."
            )
        case .ownFolder:
            L("That’s MeloRoam’s own music folder. Choose a folder elsewhere, such as in iCloud Drive."
            )
        case .iCloudDownloadFailed(let name):
            L("“\(name)” couldn’t be downloaded from iCloud Drive. Check your connection and try again.")
        }
    }
}
