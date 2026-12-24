import Foundation

public struct TrackBatch: Codable, Sendable {
    enum Field: String, Codable, Sendable { case title, artist, album, year }
    struct Change: Codable, Sendable {
        var protected: Set<Field> = []
        let added: Date
        let before: TrackEdits
        let after: TrackEdits
        let oldCover: String?
    }

    public let id: UUID
    var changes: [String: Change]
    let newCover: String?
    public var count: Int { changes.count }

    // Remember manual edits even if a later edit happens to match the batch value again.
    mutating func protectEdits(from old: LocalTrack, to new: LocalTrack) {
        guard var change = changes[old.id], newCover == nil else { return }
        if old.edits?.title != new.edits?.title { change.protected.insert(.title) }
        if old.edits?.artist != new.edits?.artist { change.protected.insert(.artist) }
        if old.edits?.album != new.edits?.album { change.protected.insert(.album) }
        if old.edits?.year != new.edits?.year { change.protected.insert(.year) }
        changes[old.id] = change
    }
}

public struct BatchResult: Sendable {
    public internal(set) var changed = 0
    public internal(set) var skipped = 0
    public internal(set) var protectedFields = 0
    public internal(set) var artworkChanged = false
}

public enum BatchError: Error {
    case requiresPro, stale, missingArtwork
}

public enum BatchOperation: Sendable {
    case apply([TrackProposal], artwork: Data? = nil)
    case undo(UUID)

    public var requiresPro: Bool {
        if case .apply(let proposals, _) = self { return proposals.contains { $0.action.requiresPro } }
        return false
    }
}

extension LocalLibraryIndex {
    mutating func applyBatch(_ proposals: [TrackProposal], cover: String?) throws -> BatchResult {
        let id = UUID()
        var changes: [String: TrackBatch.Change] = [:]
        var replacements: [String: LocalTrack] = [:]
        let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for proposal in proposals {
            guard proposal.action == proposals.first?.action else { throw BatchError.stale }
            guard proposal.issue == nil, let track = byID[proposal.id], proposal.matches(track),
                replacements[track.id] == nil
            else { continue }
            let updated: LocalTrack
            switch proposal.action {
            case .artwork:
                guard let cover else { throw BatchError.missingArtwork }
                var edits = track.edits ?? TrackEdits()
                edits.customArtwork = true
                updated = track.applying(edits, artwork: cover)
            default:
                guard cover == nil else { throw BatchError.stale }
                // Only touch the fields in the preview, even if a refresh made other overrides redundant.
                var edits = track.edits ?? TrackEdits()
                let new = TrackEdits(tags: track.tagFields, edited: proposal.proposed)
                let title = proposal.proposed.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = proposal.proposed.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                if proposal.current.title != proposal.proposed.title {
                    edits.title = new?.title
                } else if track.missingTitle, !title.isEmpty {
                    // Confirming the filename stem a missing title already displayed writes an edit.
                    edits.title = proposal.proposed.title
                }
                if proposal.current.artist != proposal.proposed.artist {
                    edits.artist = new?.artist
                } else if track.missingArtist, !artist.isEmpty {
                    edits.artist = proposal.proposed.artist
                }
                if proposal.current.album != proposal.proposed.album { edits.album = new?.album }
                if proposal.current.year != proposal.proposed.year { edits.year = new?.year }
                updated = track.applying(edits, artwork: track.artworkFilename)
            }
            guard updated.edits != track.edits || updated.artworkFilename != track.artworkFilename else { continue }
            changes[track.id] = TrackBatch.Change(
                added: track.added, before: track.edits ?? TrackEdits(), after: updated.edits ?? TrackEdits(),
                oldCover: cover == nil ? nil : track.artworkFilename)
            replacements[track.id] = updated
        }
        if !changes.isEmpty {
            replaceTracks(replacements)
            lastBatch = TrackBatch(id: id, changes: changes, newCover: cover)
        }
        return BatchResult(
            changed: changes.count, skipped: proposals.count - changes.count,
            artworkChanged: cover != nil && !changes.isEmpty)
    }

    mutating func undoBatch(_ id: UUID, artwork: URL) throws -> BatchResult {
        guard let batch = lastBatch, batch.id == id else { throw BatchError.stale }
        var replacements: [String: LocalTrack] = [:]
        var result = BatchResult()
        for track in tracks {
            guard let change = batch.changes[track.id], change.added == track.added else { continue }
            var edits = track.edits ?? TrackEdits()
            var filename = track.artworkFilename
            func restore<Value: Equatable>(_ field: TrackBatch.Field, _ key: WritableKeyPath<TrackEdits, Value>) {
                guard change.before[keyPath: key] != change.after[keyPath: key] else { return }
                guard !change.protected.contains(field), edits[keyPath: key] == change.after[keyPath: key] else {
                    result.protectedFields += 1
                    return
                }
                edits[keyPath: key] = change.before[keyPath: key]
            }
            if let cover = batch.newCover {
                guard filename == cover else { result.protectedFields += 1; continue }
                if let old = change.oldCover,
                    !FileManager.default.isReadableFile(atPath: artwork.appendingPathComponent(old).path)
                {
                    throw BatchError.missingArtwork
                }
                filename = change.oldCover
                edits.customArtwork = change.before.customArtwork
                result.artworkChanged = true
            } else {
                restore(.artist, \.artist)
                restore(.title, \.title)
                restore(.album, \.album)
                restore(.year, \.year)
            }
            if filename != track.artworkFilename || edits != (track.edits ?? TrackEdits()) {
                replacements[track.id] = track.applying(edits, artwork: filename)
            }
        }
        replaceTracks(replacements)
        lastBatch = nil
        result.changed = replacements.count
        result.skipped = batch.count - result.changed
        return result
    }
}

/// Encode the entire new snapshot away from the player. Publish it only after a final
/// revision and entitlement check on the library's actor. The previous manifest stays
/// readable until the same-directory rename commits both edits and undo history.
public struct PreparedBatch: Sendable {
    public let index: LocalLibraryIndex
    public let result: BatchResult
    private let staged: URL?
    private let manifest: URL
    private let image: URL?
    private let obsolete: [URL]
    private let requiresPro: Bool

    public init(
        _ operation: BatchOperation, index original: LocalLibraryIndex, manifest: URL, artwork: URL,
        status: ProEntitlementStatus
    ) throws {
        requiresPro = operation.requiresPro
        guard !requiresPro || status.isPro else { throw BatchError.requiresPro }
        self.manifest = manifest
        var updated = original
        var newImage: URL?
        var data: Data?
        switch operation {
        case .apply(let proposals, let bytes):
            if let bytes {
                guard !bytes.isEmpty else { throw BatchError.missingArtwork }
                data = bytes
                newImage = artwork.appendingPathComponent("batch-\(UUID().uuidString).artwork")
            }
            result = try updated.applyBatch(proposals, cover: newImage?.lastPathComponent)
        case .undo(let id):
            result = try updated.undoBatch(id, artwork: artwork)
        }
        index = updated
        guard updated.lastBatch?.id != original.lastBatch?.id else {
            staged = nil
            image = nil
            obsolete = []
            return
        }
        image = newImage
        let temporary = manifest.deletingLastPathComponent().appendingPathComponent(".batch-\(UUID().uuidString).tmp")
        staged = temporary
        let removed = original.referencedCovers.subtracting(updated.referencedCovers)
        obsolete = removed.filter { $0 == ($0 as NSString).lastPathComponent && $0.hasSuffix(".artwork") }
            .map { artwork.appendingPathComponent($0) }
        do {
            if let newImage, let data { try data.write(to: newImage, options: .atomic) }
            try JSONEncoder().encode(updated).write(to: temporary)
        } catch {
            discard()
            throw error
        }
    }

    private func discard() {
        if let staged { try? FileManager.default.removeItem(at: staged) }
        if let image { try? FileManager.default.removeItem(at: image) }
    }

    public func commit(isCurrent: Bool, status: ProEntitlementStatus) throws {
        guard let staged else { return }
        do {
            guard isCurrent else { throw BatchError.stale }
            guard !requiresPro || status.isPro else { throw BatchError.requiresPro }
            guard rename(staged.path, manifest.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            discard()
            throw error
        }
        for url in obsolete { try? FileManager.default.removeItem(at: url) }
    }
}

extension LocalLibraryIndex {
    fileprivate var referencedCovers: Set<String> {
        var names = Set(tracks.compactMap(\.artworkFilename))
        if let lastBatch { names.formUnion(lastBatch.changes.values.compactMap(\.oldCover)) }
        return names
    }

    /// Batch covers are shared. Never remove one while deleting an individual track.
    /// Also reclaim interrupted writes on the next successful library load.
    public func cleanBatchFiles(manifest: URL, artwork: URL) {
        let files = FileManager.default
        let retained = referencedCovers
        for name in (try? files.contentsOfDirectory(atPath: artwork.path)) ?? []
        where name.hasPrefix("batch-") && name.hasSuffix(".artwork") && !retained.contains(name) {
            try? files.removeItem(at: artwork.appendingPathComponent(name))
        }
        let parent = manifest.deletingLastPathComponent()
        for name in (try? files.contentsOfDirectory(atPath: parent.path)) ?? []
        where name.hasPrefix(".batch-") && name.hasSuffix(".tmp") {
            try? files.removeItem(at: parent.appendingPathComponent(name))
        }
    }
}
