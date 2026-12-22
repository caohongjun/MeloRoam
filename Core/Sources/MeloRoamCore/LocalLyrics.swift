import Foundation

public struct LyricsPreferences: Codable, Equatable, Sendable {
    /// A private copy of a manual import. Automatic matches are always read from the linked folder.
    public let importedText: String?
    public let embeddedOnly: Bool
    public var adjustmentMS: Int = 0

    public init(importedText: String? = nil, embeddedOnly: Bool = false) {
        self.importedText = importedText
        self.embeddedOnly = embeddedOnly
    }

    public var matchesFiles: Bool { importedText == nil && !embeddedOnly }
}

public struct SongLyrics: Sendable {
    public enum Source: Sendable { case embedded, matched, imported }
    public let source: Source
    public let versions: [StructuredLyrics]

    public init(track: LocalTrack, preferences: LyricsPreferences, matchedText: String?) {
        if let text = preferences.importedText {
            source = .imported
            versions = [EmbeddedLyrics.parse(text).groupedForDisplay()]
        } else if !preferences.embeddedOnly, track.folderID != nil, let matchedText {
            source = .matched
            versions = [EmbeddedLyrics.parse(matchedText).groupedForDisplay()]
        } else {
            source = .embedded
            var texts: [String] = []
            for key in ["SYNCEDLYRICS", "LYRICS", "UNSYNCEDLYRICS", "UNSYNCHRONIZEDLYRICS"] {
                for text in track.metadata?.values(key) ?? [] where !texts.contains(text) { texts.append(text) }
            }
            if texts.isEmpty, let text = track.lyrics { texts = [text] }
            versions = texts.map { EmbeddedLyrics.parse($0).groupedForDisplay() }.filter(\.hasContent)
        }
    }
}

extension StructuredLyrics {
    /// Positive adjustments advance both the highlight and seek target, just like an LRC offset.
    public func adjusted(by milliseconds: Int) -> Self {
        guard synced, milliseconds != 0 else { return self }
        return Self(synced: true, offset: (offset ?? 0) + Double(milliseconds), line: line)
    }
}

public enum LyricsFile {
    public enum ReadError: Error { case unsupported, invalid, tooLarge }

    /// Probe only siblings of the current song, even in very large linked folders.
    public static func match(beside audio: URL) -> URL? {
        let base = audio.deletingPathExtension()
        for ext in ["lrc", "LRC", "Lrc", "lRc", "lrC", "LRc", "lRC", "LrC"] {
            let file = base.appendingPathExtension(ext)
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                values.isRegularFile == true, values.isSymbolicLink != true
            else { continue }
            return file
        }
        return nil
    }

    public static func read(_ file: URL) throws -> String {
        guard ["lrc", "txt"].contains(file.pathExtension.lowercased()) else { throw ReadError.unsupported }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ReadError.invalid }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let limit = 512 * 1024
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ReadError.tooLarge }
        let utf16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard var text = String(data: data, encoding: utf16 ? .utf16 : .utf8), !text.contains("\0") else {
            throw ReadError.invalid
        }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        let parsed = EmbeddedLyrics.parse(text)
        guard parsed.hasContent else { throw ReadError.invalid }
        guard parsed.line.count <= 5000 else { throw ReadError.tooLarge }
        return text
    }
}
