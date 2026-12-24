import Foundation

public enum FilenameOrder: Sendable {
    case artistFirst, titleFirst

    public func parse(_ originalFilename: String?) -> (artist: String, title: String)? {
        guard let name = originalFilename, !name.isEmpty else { return nil }
        let stem = (name as NSString).lastPathComponent as NSString
        let value = stem.deletingPathExtension
        // Inspect each hyphen separately so overlapping separators ("A - - B") are ambiguous too.
        let separators = value.indices.filter { i in
            value[i] == "-" && i != value.startIndex && value.index(after: i) != value.endIndex
                && value[value.index(before: i)].isWhitespace && value[value.index(after: i)].isWhitespace
        }
        guard separators.count == 1, let i = separators.first else { return nil }
        let left = value[..<i].trimmingCharacters(in: .whitespacesAndNewlines)
        let right = value[value.index(after: i)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !left.isEmpty, !right.isEmpty else { return nil }
        return self == .artistFirst ? (left, right) : (right, left)
    }
}

extension LocalTrack {
    public var missingArtist: Bool {
        guard edits?.artist == nil, edits?.albumArtist != "" else { return false }
        if let metadata { return metadata.artist == nil && metadata.albumArtist == nil && edits?.albumArtist == nil }
        return song.artist == nil || song.artist == "Unknown artist"
    }

    public var missingTitle: Bool {
        guard edits?.title == nil else { return false }
        if let metadata { return metadata.title == nil }
        return song.title == "Untitled" || song.title == originalFilename.map { ($0 as NSString).deletingPathExtension }
    }

    public var needsOrganization: Bool { missingArtist || missingTitle }
}

public struct FolderTags: Equatable, Sendable {
    public var artist = ""
    public var album = ""
    public var year: Int?
    public var overwriteArtist = false
    public var overwriteAlbum = false
    public var overwriteYear = false

    public init() {}

    func apply(to track: LocalTrack, fields: inout TrackFields) {
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let album = album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty && (overwriteArtist || (track.edits?.artist == nil && fields.artist.isEmpty)) {
            fields.artist = artist
        }
        if !album.isEmpty && (overwriteAlbum || (track.edits?.album == nil && fields.album.isEmpty)) {
            fields.album = album
        }
        if let year, (1...9999).contains(year),
            overwriteYear || (track.edits?.year == nil && fields.year == nil)
        {
            fields.year = year
        }
    }
}

public enum BatchAction: Equatable, Sendable {
    case filenames(FilenameOrder)
    case tags(FolderTags)
    case artwork(overwriteCustom: Bool)

    public var requiresPro: Bool {
        if case .filenames = self { return false }
        return true
    }
}

/// An immutable preview. Saving rechecks the source snapshot, including deliberate clears.
public struct TrackProposal: Identifiable, Sendable {
    public enum Issue: Sendable { case ambiguous, conflict, unchanged, customArtwork }
    public let track: LocalTrack
    public let current: TrackFields
    public private(set) var proposed: TrackFields
    public private(set) var issue: Issue?
    public let action: BatchAction
    public var id: String { track.id }

    public init(_ track: LocalTrack, action: BatchAction) {
        self.track = track
        self.action = action
        current = track.fields
        proposed = current
        switch action {
        case .filenames(let order):
            guard track.needsOrganization else { issue = .unchanged; return }
            guard let parsed = order.parse(track.originalFilename) else { issue = .ambiguous; return }
            if track.missingArtist { proposed.artist = parsed.artist }
            if track.missingTitle { proposed.title = parsed.title }
            func conflicts(_ tag: String, _ parsed: String) -> Bool {
                let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                return !value.isEmpty && value.caseInsensitiveCompare(parsed) != .orderedSame
            }
            if (!track.missingArtist && conflicts(current.artist, parsed.artist))
                || (!track.missingTitle && conflicts(current.title, parsed.title))
            {
                issue = .conflict
            }
        case .tags(let tags):
            tags.apply(to: track, fields: &proposed)
        case .artwork(let overwrite):
            if !overwrite && track.edits?.customArtwork == true && !track.hasBatchArtwork { issue = .customArtwork }
            return
        }
        if current == proposed { issue = .unchanged }
    }

    /// Manual corrections in the preview are confined to the suggested fields.
    public func revised(artist: String?, title: String?) -> TrackProposal {
        guard case .filenames = action, issue == nil else { return self }
        var copy = self
        if proposed.artist != current.artist, let artist {
            copy.proposed.artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if proposed.title != current.title, let title {
            copy.proposed.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if (proposed.artist != current.artist && copy.proposed.artist.isEmpty)
            || (proposed.title != current.title && copy.proposed.title.isEmpty) || copy.proposed == current
        {
            copy.issue = .unchanged
        }
        return copy
    }

    public func matches(_ latest: LocalTrack) -> Bool {
        track.added == latest.added && track.originalFilename == latest.originalFilename
            && track.edits == latest.edits && track.artworkFilename == latest.artworkFilename
            && current == latest.fields && track.missingTitle == latest.missingTitle
            && track.missingArtist == latest.missingArtist
    }
}
