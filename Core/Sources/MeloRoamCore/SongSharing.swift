import Foundation

/// Snapshot of the library labels, independent of playback and of the embedded file tags.
public struct SongShareInfo: Sendable {
    public let title: String
    public let artist: String?
    public let album: String?
    public let duration: String?

    public init(_ song: Song) {
        title = song.title
        artist = song.artistName == "Unknown artist" ? nil : song.artistName
        album = song.album.flatMap { $0.isEmpty || $0 == "Unknown album" ? nil : $0 }
        duration = song.duration.flatMap { $0 > 0 ? String(format: "%02d:%02d", $0 / 60, $0 % 60) : nil }
    }

    public var subtitle: String {
        [artist, album].compactMap { $0 }.joined(separator: "   /   ")
    }

    public func text(albumLabel: String, useBookTitles: Bool) -> String {
        let track = useBookTitles ? "《\(title)》" : title
        let line = [track, artist].compactMap { $0 }.joined(separator: " — ")
        guard let album else { return line }
        return line + "\n" + albumLabel + (useBookTitles ? "《\(album)》" : ": \(album)")
    }
}

/// Only a disposable, single-file copy ever crosses the app boundary.
public final class SongShareFile: Sendable, Identifiable {
    public let url: URL
    private let directory: URL

    private init(filename: String) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        directory = folder
        url = folder.appendingPathComponent(filename, isDirectory: false)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    public static func card(png: Data, title: String) async throws -> SongShareFile {
        let safe = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let name = safe.isEmpty || safe.hasPrefix(".") || safe.utf8.count > 220 ? "MeloRoam" : safe
        let file = try SongShareFile(filename: name + ".png")
        try png.write(to: file.url)
        return file
    }

    public static func original(source: URL, originalFilename: String?) async throws -> SongShareFile {
        try Task.checkCancellation()
        guard source.isFileURL, try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let name = (originalFilename as NSString?)?.lastPathComponent ?? ""
        let ext = source.pathExtension
        let valid =
            !name.isEmpty && !name.hasPrefix(".") && name != "/"
            && (ext.isEmpty || (name as NSString).pathExtension.lowercased() == ext.lowercased())
        let file = try SongShareFile(filename: valid ? name : source.lastPathComponent)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: file.url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: file.url)
        do {
            while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                try Task.checkCancellation()
                try output.write(contentsOf: chunk)
            }
            try output.close()
        } catch {
            try? output.close()
            throw error
        }
        return file
    }
}
