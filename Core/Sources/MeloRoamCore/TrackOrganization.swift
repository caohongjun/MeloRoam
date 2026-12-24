import Foundation

public enum FilenameOrder: Equatable, Sendable {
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

public struct FilenameSuggestion: Equatable, Sendable {
    public let artist: String
    public let title: String

    public init(artist: String, title: String) {
        self.artist = artist
        self.title = title
    }
}

/// An immutable preview. Saving rechecks the source snapshot, including deliberate clears.
public struct TrackProposal: Identifiable, Sendable {
    public enum Issue: Sendable { case ambiguous, conflict, unchanged, customArtwork }
    public let track: LocalTrack
    public let current: TrackFields
    public private(set) var proposed: TrackFields
    public private(set) var issue: Issue?
    /// The filename guess, even when it conflicts with an existing tag.
    public let suggestion: FilenameSuggestion?
    public let action: BatchAction
    public var id: String { track.id }

    public init(_ track: LocalTrack, action: BatchAction) {
        self.track = track
        self.action = action
        current = track.fields
        proposed = current
        var suggestion: FilenameSuggestion?
        var issue: Issue?
        // True when the only change is confirming the filename stem a missing title already falls back to.
        var confirmsFilenameTitle = false
        switch action {
        case .filenames(let order):
            if track.needsOrganization, let parsed = order.parse(track.originalFilename) {
                let value = FilenameSuggestion(artist: parsed.artist, title: parsed.title)
                suggestion = value
                if track.missingArtist { proposed.artist = value.artist }
                if track.missingTitle { proposed.title = value.title }
                func conflicts(_ tag: String, _ parsed: String) -> Bool {
                    let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !value.isEmpty && value.caseInsensitiveCompare(parsed) != .orderedSame
                }
                if (!track.missingArtist && conflicts(current.artist, value.artist))
                    || (!track.missingTitle && conflicts(current.title, value.title))
                {
                    issue = .conflict
                }
            } else if !track.needsOrganization {
                issue = .unchanged
            } else if let filenameTitle = Self.filenameTitle(track, current: current) {
                // The filename has no "Artist - Title" split, but only the title tag is missing and
                // the UI already shows the filename stem. Saving confirms that stem as the title.
                suggestion = FilenameSuggestion(artist: current.artist, title: filenameTitle)
                proposed.title = filenameTitle
                confirmsFilenameTitle = true
            } else {
                issue = .ambiguous
            }
        case .tags(let tags):
            tags.apply(to: track, fields: &proposed)
        case .artwork(let overwrite):
            if !overwrite && track.edits?.customArtwork == true && !track.hasBatchArtwork { issue = .customArtwork }
            self.suggestion = nil
            self.issue = issue
            return
        }
        if issue == nil && current == proposed && !confirmsFilenameTitle { issue = .unchanged }
        self.suggestion = suggestion
        self.issue = issue
    }

    /// When only the title tag is missing and the filename can't be split, the title shown is the
    /// filename stem. Confirm it only when an artist is already known and the stem is meaningful.
    private static func filenameTitle(_ track: LocalTrack, current: TrackFields) -> String? {
        let title = current.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = current.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard track.missingTitle, !track.missingArtist, !artist.isEmpty, !title.isEmpty,
            title != "Untitled", track.originalFilename != nil
        else { return nil }
        return title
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

    /// An explicit artist/title value typed or adopted by the user. Blank fields keep their current value.
    public func applying(artist: String, title: String) -> TrackProposal {
        guard case .filenames = action else { return self }
        var copy = self
        copy.proposed = current
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty { copy.proposed.artist = artist }
        if !title.isEmpty { copy.proposed.title = title }
        copy.issue = copy.proposed == current ? .unchanged : nil
        return copy
    }

    /// True when applying this proposal replaces a tag that was already present.
    public var overwritesExisting: Bool {
        guard case .filenames = action, issue == nil else { return false }
        if !track.missingArtist, proposed.artist != current.artist { return true }
        if !track.missingTitle, proposed.title != current.title { return true }
        return false
    }

    public func matches(_ latest: LocalTrack) -> Bool {
        track.added == latest.added && track.originalFilename == latest.originalFilename
            && track.edits == latest.edits && track.artworkFilename == latest.artworkFilename
            && current == latest.fields && track.missingTitle == latest.missingTitle
            && track.missingArtist == latest.missingArtist
    }
}
