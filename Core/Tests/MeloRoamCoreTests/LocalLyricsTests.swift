import XCTest
@testable import MeloRoamCore

final class LocalLyricsTests: XCTestCase {
    private let track = LocalTrack(
        id: "one", filename: "Album/Song.live.flac", title: "Title", artist: nil, album: nil,
        lyrics: "[00:03]Embedded", folderID: "folder")

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testOnlyMatchingSiblingIsUsedAndOriginalsStayUnchanged() throws {
        let directory = try temporaryFolder()
        let audio = directory.appendingPathComponent(track.filename)
        try FileManager.default.createDirectory(
            at: audio.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data([1, 2, 3])
        try data.write(to: audio)
        let text = Data("\u{FEFF}[00:02]Words\r\n[00:02]歌词".utf8)
        try text.write(to: directory.appendingPathComponent("Song.live.lrc"))
        try text.write(to: audio.deletingPathExtension().appendingPathExtension("txt"))
        try text.write(to: audio.deletingLastPathComponent().appendingPathComponent("Title.lrc"))
        XCTAssertNil(LyricsFile.match(beside: audio))
        let sidecar = audio.deletingPathExtension().appendingPathExtension("LRC")
        try text.write(to: sidecar)
        let file = try XCTUnwrap(LyricsFile.match(beside: audio))
        let result = SongLyrics(track: track, preferences: .init(), matchedText: try LyricsFile.read(file))
        XCTAssertEqual(result.source, .matched)
        XCTAssertEqual(result.versions.first?.line.first?.value, "Words\n歌词")
        XCTAssertEqual(try MusicFolderScan.scan(directory).files.map(\.lastPathComponent), [audio.lastPathComponent])
        XCTAssertEqual(try Data(contentsOf: sidecar), text)
        XCTAssertEqual(try Data(contentsOf: audio), data)
        try FileManager.default.removeItem(at: sidecar)
        XCTAssertNil(LyricsFile.match(beside: audio))
    }

    func testManualCopyWinsAndRestoreSuppressesMatchingAcrossLaunches() throws {
        let file = try temporaryFolder().appendingPathComponent("words.TXT")
        try "手动导入\nWords".write(to: file, atomically: true, encoding: .utf16)
        let manual = LyricsPreferences(importedText: try LyricsFile.read(file))
        var library = LocalLibraryIndex(tracks: [track])
        library.setLyrics(manual, for: track.id)
        try FileManager.default.removeItem(at: file)
        library.replace(track.editing(track.fields).moved(to: "New/file.mp3"))
        func load() throws -> SongLyrics {
            let saved = try JSONDecoder().decode(LocalLibraryIndex.self, from: JSONEncoder().encode(library))
            let settings = try XCTUnwrap(saved.lyricsByTrack[track.id])
            return SongLyrics(track: saved.tracks[0], preferences: settings, matchedText: "[00:01]Sibling")
        }
        let imported = try load()
        XCTAssertEqual(imported.source, .imported)
        XCTAssertFalse(try XCTUnwrap(imported.versions.first).synced)
        XCTAssertEqual(imported.versions.first?.preview(at: nil)?.primary, "手动导入")
        library.setLyrics(.init(embeddedOnly: true), for: track.id)
        let restored = try load()
        XCTAssertEqual(restored.source, .embedded)
        XCTAssertEqual(restored.versions.first?.line.first?.value, "Embedded")
        library.setLyrics(.init(), for: track.id)
        XCTAssertTrue(library.lyricsByTrack.isEmpty)
    }

    func testAdjustmentCombinesWithLRCOffsetAndStaysWithOneSong() throws {
        let other = LocalTrack(filename: "Song.live.mp3", title: "Title", artist: nil, album: nil)
        var library = LocalLibraryIndex(tracks: [track, other])
        var preferences = LyricsPreferences(importedText: "[offset:200]\n[00:02]Verse\n[00:04]Next")
        preferences.adjustmentMS = 300
        library.setLyrics(preferences, for: track.id)
        let decoded = try JSONDecoder().decode(LocalLibraryIndex.self, from: JSONEncoder().encode(library))
        XCTAssertNil(decoded.lyricsByTrack[other.id])
        let saved = try XCTUnwrap(decoded.lyricsByTrack[track.id])
        let song = SongLyrics(track: track, preferences: saved, matchedText: nil)
        let base = try XCTUnwrap(song.versions.first)
        let early = base.adjusted(by: saved.adjustmentMS)
        XCTAssertEqual(early.seekTime(for: 0), 1.5)
        XCTAssertNil(early.activeLineIndex(at: 1.49))
        XCTAssertEqual(early.activeLineIndex(at: 1.5), 0)
        XCTAssertEqual(early.preview(at: early.activeLineIndex(at: 3.5))?.primary, "Next")
        XCTAssertEqual(base.adjusted(by: -300).seekTime(for: 0), 2.1)
        XCTAssertEqual(base.adjusted(by: 3000).seekTime(for: 0), 0)
        XCTAssertEqual(base.adjusted(by: 0).seekTime(for: 0), 1.8)
        XCTAssertNil(EmbeddedLyrics.parse("Plain").adjusted(by: 500).offset)
        library.remove(track.id)
        XCTAssertTrue(library.lyricsByTrack.isEmpty)
    }

    func testInvalidFilesFallBackAndSymlinksAreIgnored() throws {
        let folder = try temporaryFolder()
        let file = folder.appendingPathComponent("Song.lrc")
        for data in [Data(), Data("[ti:Title]\n[00:00] ".utf8), Data([0, 1]), Data(repeating: 65, count: 524289)] {
            try data.write(to: file)
            XCTAssertThrowsError(try LyricsFile.read(file))
            let song = SongLyrics(track: track, preferences: .init(), matchedText: try? LyricsFile.read(file))
            XCTAssertEqual(song.source, .embedded)
        }
        let wrong = folder.appendingPathComponent("other.srt")
        try Data("Words".utf8).write(to: wrong)
        XCTAssertThrowsError(try LyricsFile.read(wrong))
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: wrong)
        XCTAssertNil(LyricsFile.match(beside: folder.appendingPathComponent("Song.mp3")))
    }

    func testLegacyLibraryAndCopiedTracksDoNotRequireExternalFiles() throws {
        let legacy = Data(#"{"tracks":[]}"#.utf8)
        let library = try JSONDecoder().decode(LocalLibraryIndex.self, from: legacy)
        XCTAssertTrue(library.lyricsByTrack.isEmpty)
        let copy = LocalTrack(filename: "song.mp3", title: "Title", artist: nil, album: nil)
        let song = SongLyrics(track: copy, preferences: .init(), matchedText: "Unrelated")
        XCTAssertTrue(song.versions.isEmpty)
        var linked = LocalLibraryIndex(tracks: [track])
        linked.setLyrics(.init(importedText: "Copy"), for: track.id)
        _ = linked.removeFolder("folder")
        XCTAssertTrue(linked.lyricsByTrack.isEmpty)
    }
}
