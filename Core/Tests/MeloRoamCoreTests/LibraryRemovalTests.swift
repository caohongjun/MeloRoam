import XCTest
@testable import MeloRoamCore

final class LibraryRemovalTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var music: URL { directory.appendingPathComponent("Music") }
    private let folder = LinkedFolder(id: "linked", name: "External", bookmark: Data(), hidden: ["old.mp3"])

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func track(_ id: String, linked: Bool = false, path: String? = nil) -> LocalTrack {
        LocalTrack(
            id: id, filename: path ?? id + ".mp3", title: id, artist: nil, album: nil,
            folderID: linked ? folder.id : nil)
    }

    func testMixedRemovalPreservesLinkedFileAndUnselectedSongAcrossReload() throws {
        var index = LocalLibraryIndex(tracks: [track("a"), track("b", linked: true), track("c")], folders: [folder])
        for song in index.tracks {
            try Data([1]).write(to: music.appendingPathComponent(song.filename))
            index.setLyrics(LyricsPreferences(embeddedOnly: true), for: song.id)
            index.place(
                trackID: song.id, in: FolderPlacement(sourceID: "root", rootName: "Root", directories: [song.id]))
        }
        let plan = try XCTUnwrap(LibraryRemoval(ids: ["a", "b"], index: index))
        XCTAssertEqual(plan.importedCount, 1)
        XCTAssertEqual(plan.linkedCount, 1)
        let progress = Progress(totalUnitCount: 2)
        let removed = try plan.perform(in: music, index: index, progress: progress)
        XCTAssertEqual(removed, ["a", "b"])
        XCTAssertTrue(progress.isFinished)
        index.removeSelectedTracks(removed)
        let saved = try JSONDecoder().decode(LocalLibraryIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(saved.tracks.map(\.id), ["c"])
        XCTAssertEqual(saved.folderMemberships.map(\.trackID), ["c"])
        XCTAssertEqual(Set(saved.libraryFolders.map(\.name)), ["Root", "c"])
        XCTAssertEqual(Set(saved.lyricsByTrack.keys), ["c"])
        XCTAssertEqual(saved.folder(folder.id)?.hidden, ["old.mp3", "b.mp3"])
        XCTAssertTrue(LinkedFolderChanges(folderID: folder.id, scanned: ["b.mp3"], index: saved).added.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: music.appendingPathComponent("a.mp3").path))
        for name in ["b.mp3", "c.mp3"] {
            XCTAssertEqual(try Data(contentsOf: music.appendingPathComponent(name)), Data([1]))
        }
    }

    func testSelectAllImportedCopiesPrunesSharedParentsWithoutRemovingOtherFolders() throws {
        let songs = [track("a"), track("b", path: "Nested/b.mp3")]
        let unrelated = LibraryFolder(name: "Unrelated")
        var index = LocalLibraryIndex(tracks: songs, libraryFolders: [unrelated])
        try FileManager.default.createDirectory(
            at: music.appendingPathComponent("Nested"), withIntermediateDirectories: true)
        for song in songs {
            try Data([1]).write(to: music.appendingPathComponent(song.filename))
            index.place(
                trackID: song.id,
                in: FolderPlacement(sourceID: "test", rootName: "Test", directories: ["Shared", song.id]))
        }
        let plan = try XCTUnwrap(LibraryRemoval(ids: ["a", "b"], index: index))
        XCTAssertEqual(plan.linkedCount, 0)
        let removed = try plan.perform(in: music, index: index, progress: Progress(totalUnitCount: 2))
        index.removeSelectedTracks(removed)
        XCTAssertEqual(removed, ["a", "b"])
        XCTAssertTrue(index.tracks.isEmpty)
        XCTAssertTrue(index.folderMemberships.isEmpty)
        XCTAssertEqual(index.libraryFolders, [unrelated])
        XCTAssertTrue(FileManager.default.fileExists(atPath: music.appendingPathComponent("Nested").path))
        for song in songs {
            XCTAssertFalse(FileManager.default.fileExists(atPath: music.appendingPathComponent(song.filename).path))
        }
    }

    func testStaleConfirmationDoesNotDeleteFiles() throws {
        var index = LocalLibraryIndex(tracks: [track("a")])
        XCTAssertNil(LibraryRemoval(ids: [], index: index))
        XCTAssertNil(LibraryRemoval(ids: ["a", "unknown"], index: index))
        let file = music.appendingPathComponent("a.mp3")
        try Data([1]).write(to: file)
        let plan = try XCTUnwrap(LibraryRemoval(ids: ["a"], index: index))
        index.append(track("new"))
        XCTAssertThrowsError(try plan.perform(in: music, index: index, progress: Progress(totalUnitCount: 1)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testPartialFailureKeepsUnsafePathsAndDoesNotRecurse() throws {
        let outside = directory.appendingPathComponent("outside.mp3")
        try Data([2]).write(to: outside)
        let subfolder = music.appendingPathComponent("folder.mp3")
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: false)
        let child = subfolder.appendingPathComponent("child")
        try Data([3]).write(to: child)
        try FileManager.default.createSymbolicLink(
            at: music.appendingPathComponent("link.mp3"), withDestinationURL: outside)
        var index = LocalLibraryIndex(tracks: [
            track("missing"), track("folder"), track("link"), track("external", path: "../outside.mp3"),
        ])
        let ids = Set(index.tracks.map(\.id))
        let plan = try XCTUnwrap(LibraryRemoval(ids: ids, index: index))
        let removed = try plan.perform(in: music, index: index, progress: Progress(totalUnitCount: Int64(ids.count)))
        XCTAssertEqual(removed, ["missing"])
        index.removeSelectedTracks(removed)
        XCTAssertEqual(index.tracks.map(\.id), ["folder", "link", "external"])
        XCTAssertEqual(try Data(contentsOf: outside), Data([2]))
        XCTAssertEqual(try Data(contentsOf: child), Data([3]))
    }

    #if canImport(CryptoKit)
        func testReplacedCopyIsKept() throws {
            let file = music.appendingPathComponent("a.mp3")
            try Data([1]).write(to: file)
            var index = LocalLibraryIndex(tracks: [track("a")])
            index.setFingerprint(try FileFingerprint.read(file), for: "a")
            let plan = try XCTUnwrap(LibraryRemoval(ids: ["a"], index: index))
            try Data([2, 3]).write(to: file)
            XCTAssertTrue(try plan.perform(in: music, index: index, progress: Progress(totalUnitCount: 1)).isEmpty)
            XCTAssertEqual(try Data(contentsOf: file), Data([2, 3]))
        }
    #endif

    func testSelectAllInLargeLinkedLibrary() throws {
        let tracks = (0..<5000).map { track(String($0), linked: true) }
        var index = LocalLibraryIndex(tracks: tracks, folders: [folder])
        var lists = PlaylistCollection()
        let ids = tracks.map(\.id)
        lists.setFavorite(true, songIDs: ids)
        lists.create(name: "Mix", songIDs: ids)
        var queue = PlaybackQueue()
        queue.replace(tracks.map(\.song))
        let plan = try XCTUnwrap(LibraryRemoval(ids: Set(ids), index: index))
        XCTAssertEqual(plan.importedCount, 0)
        let progress = Progress(totalUnitCount: Int64(tracks.count))
        let removed = try plan.perform(in: music, index: index, progress: progress)
        index.removeSelectedTracks(removed)
        XCTAssertTrue(progress.isFinished)
        XCTAssertTrue(index.tracks.isEmpty)
        XCTAssertEqual(index.folder(folder.id)?.hidden.count, tracks.count + 1)
        XCTAssertTrue(lists.removeSongs(removed))
        XCTAssertTrue(lists.playlists.allSatisfy { $0.songIDs.isEmpty })
        XCTAssertEqual(queue.remove(removed), .ended)
        XCTAssertNil(queue.current)
    }
}
