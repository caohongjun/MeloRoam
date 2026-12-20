import XCTest
@testable import MeloRoamCore

final class ListeningTests: XCTestCase {
    let tracks = (1...4).map { n in
        LocalTrack(
            id: String(n), filename: "歌单/歌曲 \(n).wav", title: "歌曲 \(n)", artist: "Artist \(n)",
            album: "Live \(n)", duration: 100, added: Date(timeIntervalSince1970: Double(n)))
    }
    var songs: [Song] { tracks.map(\.song) }
    var library: [String: Song] { Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) }) }

    func testMoveAndRestoreWithoutRestarting() throws {
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1, source: .allSongs)
        queue.moveUpcoming(from: 3, to: 2)
        queue.moveUpcoming(from: 2, to: 1)
        XCTAssertNil(queue.source)
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.automaticNext?.id, "4")
        queue.repeatMode = .one
        let snapshot = try JSONDecoder().decode(PlaybackQueue.Snapshot.self, from: JSONEncoder().encode(queue.snapshot))
        var limited = library
        limited["1"] = nil
        var restored = try XCTUnwrap(snapshot.resolve(in: limited))
        XCTAssertEqual(restored.index, 0)
        XCTAssertEqual(restored.automaticNext?.id, "2")
        XCTAssertTrue(restored.advance())
        XCTAssertEqual(restored.current?.id, "4")
        limited["2"] = nil
        XCTAssertNil(snapshot.resolve(in: limited))
    }

    func testRestoresShuffleAndPlayNextOccurrences() throws {
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 2, shuffle: true, source: .playlist("a"))
        queue.append(songs[1], next: true)
        var restored = try XCTUnwrap(queue.snapshot.resolve(in: library))
        XCTAssertEqual(restored.songs.map(\.id), queue.songs.map(\.id))
        XCTAssertTrue(restored.shuffled)
        restored.removeUpcoming(at: [1])
        restored.toggleShuffle()
        XCTAssertEqual(restored.songs.map(\.id), songs.map(\.id))
        XCTAssertEqual(restored.current?.id, "3")
    }

    func testShuffleExitsRepeatOneEvenForOldSnapshots() throws {
        var queue = PlaybackQueue()
        queue.repeatMode = .one
        queue.replace(songs, shuffle: true)
        XCTAssertEqual(queue.repeatMode, .all)
        let first = queue.current
        XCTAssertTrue(queue.advance(automatic: true))
        XCTAssertNotEqual(queue.current, first)
        queue.repeatMode = .one
        let restored = try XCTUnwrap(queue.snapshot.resolve(in: library))
        XCTAssertEqual(restored.repeatMode, .all)
        XCTAssertTrue(restored.shuffled)
        queue.replace(songs)
        XCTAssertEqual(queue.repeatMode, .one)
        queue.toggleShuffle()
        XCTAssertEqual(queue.repeatMode, .all)
    }

    func testM3U() {
        let list = M3U.export([tracks[3], tracks[1]]) + "不存在.mp3\n歌曲 4.wav\nhttps://example.org/歌曲 1.wav"
        let result = M3U.match("\u{feff}" + list.replacingOccurrences(of: "\n", with: "\r\n"), tracks: tracks)
        XCTAssertEqual(result.ids, ["4", "2"])
        XCTAssertEqual(result.missing.count, 2)
        let paths = "C:\\Music\\歌曲 2.wav\nfile:///音乐/歌曲%201.wav"
        XCTAssertEqual(M3U.match(paths, tracks: tracks).ids, ["2", "1"])
        let other = LocalTrack(id: "5", filename: "b/歌曲 2.wav", title: "a", artist: nil, album: nil, duration: nil)
        XCTAssertEqual(M3U.match("歌曲 2.wav\n歌单/歌曲 2.wav", tracks: tracks + [other]).missing, ["歌曲 2.wav"])
    }

    func testSameRelativePathInDifferentLinkedFolders() {
        let linked = ["a", "b"].map {
            LocalTrack(
                id: $0, filename: "live/合唱 1.wav", title: "t", artist: nil, album: nil, duration: 1, folderID: $0)
        }
        XCTAssertEqual(M3U.match(M3U.export(linked), tracks: linked).ids, ["a", "b"])
        XCTAssertEqual(M3U.match("live/合唱 1.wav", tracks: linked).missing.count, 1)
        let missing = M3U.match(M3U.export([linked[0]]), tracks: [linked[1]])
        XCTAssertEqual(missing.missing.count, 1)
        XCTAssertTrue(missing.ids.isEmpty)
    }

    func testEncodedUppercaseFilename() {
        let track = LocalTrack(id: "a", filename: "AB.wav", title: "T", artist: nil, album: nil, duration: 1)
        XCTAssertEqual(M3U.match("file:///music/%41%42.wav", tracks: [track]).ids, ["a"])
    }

    func testSearchIgnoresPlaceholderTags() {
        let track = LocalTrack(id: "a", filename: "A.wav", title: "A", artist: nil, album: nil, duration: 1)
        let row = PlaylistEntry(position: 0, song: track.song)
        XCTAssertTrue(row.matches("a"))
        XCTAssertFalse(row.matches("B"))
        XCTAssertFalse(row.matches("artist"))
        let index = LocalLibraryIndex(tracks: [track])
        XCTAssertTrue(index.search("B").isEmpty)
        let catalog = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        XCTAssertTrue(catalog.search("B").isEmpty)
        XCTAssertTrue(catalog.search("artist").isEmpty)
        let picker = PlaylistPickerResults(songs: [track.song], query: "B", existingIDs: [], selection: [])
        XCTAssertTrue(picker.songs.isEmpty)
    }

    func testDuplicateCleanupMovesCountsOnlyOnce() {
        var counts = PlayCounts()
        for id in ["1", "2", "2"] { counts.record(id) }
        counts.remove("2", replacingWith: "1")
        counts.remove("2", replacingWith: "1")
        XCTAssertEqual(counts["1"], 3)
        XCTAssertEqual(counts["2"], 0)
        counts.remove("1")
        XCTAssertTrue(counts.ranked(in: library).isEmpty)
    }

    func testPlaylistFilteringAndBatchRemoval() {
        var lists = PlaylistCollection()
        let list = lists.create(name: "a", songIDs: ["2", "1"])
        lists.add(["2", "3", "3"], to: list.id)
        let rows = PlaylistCollection.entries(in: lists.playlists[0], songs: library)
        for term in ["live 2", "歌曲 2", "ARTIST 2"] {
            XCTAssertEqual(rows.filter { $0.matches(term) }.map(\.position), [1])
        }
        XCTAssertEqual(rows.filter { $0.matches("") }.map(\.song.id), ["3", "2", "1"])
        XCTAssertEqual(lists.removeSongs(["3", "2", "4"], from: list.id), 2)
        XCTAssertEqual(lists.playlists[0].songIDs, ["1"])
        XCTAssertEqual(library.count, 4)
    }

    func testRankAndRecentAreIndependentOfLibraryOrder() {
        var counts = PlayCounts()
        for id in ["2", "4", "1", "4", "unknown"] { counts.record(id) }
        XCTAssertEqual(counts.ranked(in: library).map(\.id), ["4", "1", "2"])
        let catalog = LibraryCatalog(index: .init(tracks: tracks), songOrder: .title, reversed: false)
        XCTAssertEqual(catalog.recentlyAdded.map(\.id), ["4", "3", "2", "1"])
    }

    func testCountsOnceAcrossResume() throws {
        var session = ListeningSession()
        XCTAssertFalse(session.listen(seconds: 29, duration: 200))
        XCTAssertTrue(session.listen(seconds: 1, duration: 200))
        var restored = try JSONDecoder().decode(ListeningSession.self, from: JSONEncoder().encode(session))
        XCTAssertFalse(restored.listen(seconds: 31, duration: 200))
        var short = ListeningSession()
        XCTAssertTrue(short.listen(seconds: 0.5, duration: 1))
    }

    func testAttenuationAndNonOverlappingRamps() {
        XCTAssertEqual(Loudness.gain(rms: 0.05), 1)
        XCTAssertEqual(Loudness.gain(rms: 0.5), 0.2, accuracy: 0.0001)
        XCTAssertEqual(PlaybackTransition.rampDuration(1), 0.25)
        XCTAssertEqual(PlaybackTransition.rampDuration(.nan), 0)
        XCTAssertEqual(PlaybackTransition.rampDuration(500), 2)
    }
}
