import XCTest
@testable import MeloRoamCore

final class QueueAndLyricsTests: XCTestCase {
    func testQueueReadDistinguishesMissingUnreadableAndCorruptData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Queue.json")
        guard case .missing = PlaybackQueue.Snapshot.read(from: file) else { return XCTFail() }
        guard case .unreadable = PlaybackQueue.Snapshot.read(from: directory) else { return XCTFail() }
        try Data("invalid".utf8).write(to: file)
        guard case .corrupted = PlaybackQueue.Snapshot.read(from: file) else { return XCTFail() }
        try JSONEncoder().encode(PlaybackQueue().snapshot).write(to: file)
        guard case .value = PlaybackQueue.Snapshot.read(from: file) else { return XCTFail() }
    }

    func testSynchronizedLyricsOffsetsAndSeekPositions() {
        let lines = [LyricLine(start: 1000, value: "First"), LyricLine(start: 2000, value: "Second")]
        let early = StructuredLyrics(synced: true, offset: 100, line: lines)
        XCTAssertNil(early.activeLineIndex(at: 0.8))
        XCTAssertEqual(early.activeLineIndex(at: 0.9), 0)
        XCTAssertEqual(early.activeLineIndex(at: 1.9), 1)
        XCTAssertEqual(early.seekTime(for: 0)!, 0.9, accuracy: 0.001)
        XCTAssertEqual(early.seekTime(for: 1)!, 1.9, accuracy: 0.001)
        let late = StructuredLyrics(synced: true, offset: -100, line: lines)
        XCTAssertNil(late.activeLineIndex(at: 1))
        XCTAssertEqual(late.activeLineIndex(at: 1.1), 0)
        XCTAssertEqual(late.seekTime(for: 0)!, 1.1, accuracy: 0.001)
        XCTAssertNil(late.seekTime(for: -1))
        XCTAssertNil(late.seekTime(for: 2))
        XCTAssertNil(late.activeLineIndex(at: .nan))
        let plain = StructuredLyrics(line: [LyricLine(value: "Text")])
        XCTAssertNil(plain.activeLineIndex(at: 10))
        XCTAssertNil(plain.seekTime(for: 0))
    }

    func testQueueBoundariesRepeatAndPlayNext() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1)
        XCTAssertEqual(queue.current?.id, "2")
        queue.repeatMode = .one
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "2")
        XCTAssertTrue(queue.advance()); XCTAssertEqual(queue.current?.id, "3")
        queue.repeatMode = .off
        XCTAssertFalse(queue.advance())
        queue.repeatMode = .all; XCTAssertTrue(queue.advance()); XCTAssertEqual(queue.current?.id, "1")
        queue.append(songs[2], next: true)
        XCTAssertTrue(queue.advance()); XCTAssertEqual(queue.current?.id, "3")
        queue.replace([])
        XCTAssertNil(queue.current)
        XCTAssertFalse(queue.advance())
    }

    func testShuffleRetainsCurrentTrackAndRestoresOrder() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1)
        queue.toggleShuffle()
        XCTAssertTrue(queue.shuffled); XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(Set(queue.songs.map(\.id)), Set(songs.map(\.id)))
        queue.toggleShuffle()
        XCTAssertFalse(queue.shuffled)
        XCTAssertEqual(queue.songs, songs)
        XCTAssertEqual(queue.index, 1)
    }

    func testPlayNextKeepsItsPlaceWhenShuffleToggles() throws {
        let songs = try decodeSongs()
        let extra = try JSONDecoder().decode(Song.self, from: Data(#"{"id":"4","title":"Four"}"#.utf8))
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 0)
        queue.append(extra, next: true)
        XCTAssertEqual(queue.songs.map(\.id), ["1", "4", "2", "3"])
        queue.toggleShuffle()
        queue.toggleShuffle()
        XCTAssertEqual(queue.songs.map(\.id), ["1", "4", "2", "3"])

        queue.replace(songs, startingAt: 1)
        queue.toggleShuffle()
        queue.append(extra, next: true)
        XCTAssertEqual(queue.songs[1].id, "4")
        queue.toggleShuffle()
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "4", "3"])
        XCTAssertEqual(queue.current?.id, "2")

        queue.toggleShuffle()
        queue.append(extra, next: false)
        queue.toggleShuffle()
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "4", "3", "4"])
    }

    func testRemovingSongsKeepsPlaybackPosition() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1)
        XCTAssertEqual(queue.remove(["1"]), .unchanged)
        XCTAssertEqual(queue.songs.map(\.id), ["2", "3"])
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.remove(["2"]), .advanced)
        XCTAssertEqual(queue.current?.id, "3")
        XCTAssertEqual(queue.remove(["3"]), .ended)
        XCTAssertNil(queue.current)
        XCTAssertEqual(queue.remove(["3"]), .unchanged)

        queue.replace(songs, startingAt: 2)
        queue.repeatMode = .all
        XCTAssertEqual(queue.remove(["3"]), .advanced)
        XCTAssertEqual(queue.current?.id, "1")

        queue.replace(songs, startingAt: 2)
        queue.repeatMode = .off
        XCTAssertEqual(queue.remove(["3"]), .ended)
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2"])
    }

    func testRemovalReplacesCopiesInPlace() throws {
        let songs = try decodeSongs()
        let kept = try JSONDecoder().decode(Song.self, from: Data(#"{"id":"k","title":"Kept"}"#.utf8))
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1)
        XCTAssertEqual(queue.remove([], replacements: ["2": kept]), .replaced)
        XCTAssertEqual(queue.songs.map(\.id), ["1", "k", "3"])
        XCTAssertEqual(queue.current?.id, "k")
        XCTAssertEqual(queue.remove([], replacements: ["3": kept]), .unchanged)
        XCTAssertEqual(queue.songs.map(\.id), ["1", "k", "k"])
        // The unshuffled order follows the same replacements.
        queue.toggleShuffle()
        queue.toggleShuffle()
        XCTAssertEqual(queue.songs.map(\.id), ["1", "k", "k"])
    }

    func testQueueStartsRepeatingTheList() {
        // The play-mode button reads "in order, cycling at the end" until the user changes it.
        XCTAssertEqual(PlaybackQueue().repeatMode, .all)
    }

    func testPreviousWrapsOnlyWithRepeatAll() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.repeatMode = .off
        queue.replace(songs)
        XCTAssertFalse(queue.previous())
        XCTAssertEqual(queue.current?.id, "1")
        queue.repeatMode = .all
        XCTAssertTrue(queue.previous())
        XCTAssertEqual(queue.current?.id, "3")
        XCTAssertTrue(queue.previous())
        XCTAssertEqual(queue.current?.id, "2")
        queue.replace(Array(songs.prefix(1)))
        queue.repeatMode = .all
        XCTAssertFalse(queue.previous())
    }

    func testPlayNextKeepsTheOrderOfSeveralSongs() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(songs)
        queue.append(Array(songs.suffix(2)), next: true)
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "3", "2", "3"])
        XCTAssertEqual(queue.upcoming.map(\.id), ["2", "3", "2", "3"])
        queue.append([], next: false)
        XCTAssertEqual(queue.songs.count, 5)
    }

    func testEditingUpNextDoesNotMutateOrRefillFromSource() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1, source: .playlist("Mix"))
        queue.append(songs[2], next: true)
        queue.removeUpcoming(at: [2])
        XCTAssertEqual(queue.source, .playlist("Mix"))
        XCTAssertEqual(queue.songs, songs)
        queue.clearUpcoming()
        XCTAssertNil(queue.source)
        XCTAssertEqual(queue.current, songs[1])
        XCTAssertEqual(queue.songs, Array(songs.prefix(2)))
        XCTAssertEqual(songs.count, 3)
    }

    func testRemovingUpcomingSongsKeepsTheCurrentOne() throws {
        let songs = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1)
        // Earlier songs and the current one can't be removed this way.
        queue.removeUpcoming(at: [0, 1, 7])
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "3"])
        queue.removeUpcoming(at: [2])
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2"])
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertTrue(queue.upcoming.isEmpty)

        // Shuffled: cleared songs don't come back when shuffle is turned off.
        queue.replace(songs, startingAt: 0, shuffle: true)
        XCTAssertEqual(queue.current?.id, "1")
        queue.clearUpcoming()
        XCTAssertEqual(queue.songs.map(\.id), ["1"])
        queue.toggleShuffle()
        XCTAssertEqual(queue.songs.map(\.id), ["1"])
        XCTAssertEqual(queue.current?.id, "1")
    }

    func testSyncAppendsNewSongsInSequentialModeAndLoopsThroughLatestList() throws {
        let initial = try decodeSongs()
        let extra = try decodeSongs(#"[{"id":"4","title":"Four"},{"id":"5","title":"Five"}]"#)
        let updated = initial + extra
        var queue = PlaybackQueue()
        queue.replace(initial, startingAt: 1, source: .playlist("p1"))
        XCTAssertEqual(queue.source, .playlist("p1"))
        XCTAssertEqual(queue.current?.id, "2")

        // Identical list is a no-op.
        XCTAssertFalse(queue.sync(with: initial))

        // Appending newly imported songs keeps current song and advances through them before looping.
        XCTAssertTrue(queue.sync(with: updated))
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "3", "4", "5"])
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.index, 1)

        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "3")
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "4")
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "5")
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "1")
    }

    func testSyncInShuffleModeAddsNewSongsToUpcomingAndUpdatesOriginalOrder() throws {
        let initial = try decodeSongs()
        let extra = try decodeSongs(#"[{"id":"4","title":"Four"},{"id":"5","title":"Five"}]"#)
        let updated = initial + extra
        var queue = PlaybackQueue()
        queue.replace(initial, startingAt: 1, shuffle: true, source: .allSongs)
        XCTAssertEqual(queue.source, .allSongs)
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.index, 0)

        // Advance to the last song in the shuffled queue, then import new songs.
        XCTAssertTrue(queue.advance()); XCTAssertTrue(queue.advance())
        let lastBeforeSync = try XCTUnwrap(queue.current)
        let prefixBeforeSync = queue.songs.map(\.id)

        XCTAssertTrue(queue.sync(with: updated))
        XCTAssertEqual(queue.current?.id, lastBeforeSync.id)
        XCTAssertEqual(queue.index, 2)
        XCTAssertEqual(Array(queue.songs.prefix(3).map(\.id)), prefixBeforeSync)
        XCTAssertEqual(Set(queue.upcoming.map(\.id)), Set(["4", "5"]))
        XCTAssertEqual(Set(queue.songs.map(\.id)), Set(updated.map(\.id)))

        // Turning shuffle off restores the latest list order while keeping the current song.
        queue.toggleShuffle()
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "3", "4", "5"])
        XCTAssertEqual(queue.current?.id, lastBeforeSync.id)
    }

    func testSyncInRepeatOneKeepsRepeatingCurrentWhileUpdatingUnderlyingList() throws {
        let initial = try decodeSongs()
        let extra = try decodeSongs(#"[{"id":"4","title":"Four"}]"#)
        var queue = PlaybackQueue()
        queue.replace(initial, startingAt: 1, source: .album("alb1"))
        queue.repeatMode = .one
        XCTAssertEqual(queue.source, .album("alb1"))

        XCTAssertTrue(queue.sync(with: initial + extra))
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "3", "4"])
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertTrue(queue.advance(automatic: true))
        XCTAssertEqual(queue.current?.id, "2")

        // Switching back to repeat-all immediately loops through the updated list including the new song.
        queue.repeatMode = .all
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "3")
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "4")
        XCTAssertTrue(queue.advance(automatic: true)); XCTAssertEqual(queue.current?.id, "1")
    }

    func testSyncHandlesReordersRemovalsAndMissingCurrentSong() throws {
        let initial = try decodeSongs()
        var queue = PlaybackQueue()
        queue.replace(initial, startingAt: 1, source: .artist("art1"))
        XCTAssertEqual(queue.source, .artist("art1"))

        // Reordering moves current song's index without interrupting it.
        let reordered = [initial[2], initial[0], initial[1]]
        XCTAssertTrue(queue.sync(with: reordered))
        XCTAssertEqual(queue.songs.map(\.id), ["3", "1", "2"])
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.index, 2)

        // Removing another song shrinks the queue around the current song.
        XCTAssertTrue(queue.sync(with: [initial[2], initial[1]]))
        XCTAssertEqual(queue.songs.map(\.id), ["3", "2"])
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.index, 1)

        // If the currently playing song is absent from the updated list, playback is not disrupted.
        XCTAssertFalse(queue.sync(with: [initial[0], initial[2]]))
        XCTAssertEqual(queue.current?.id, "2")
    }

    private func decodeSongs(_ json: String = #"[{"id":"1","title":"One"},{"id":"2","title":"Two"},{"id":"3","title":"Three"}]"#) throws -> [Song] {
        try JSONDecoder().decode([Song].self, from: Data(json.utf8))
    }
}

extension QueueAndLyricsTests {
    func testPlayNextSurvivesSourceSyncAndShuffleWithoutDuplicatingRequests() throws {
        let songs = try decodeSongs()
        let extra = try decodeSongs(#"[{"id":"x","title":"X"},{"id":"y","title":"Y"}]"#)
        for shuffled in [false, true] {
            var queue = PlaybackQueue()
            queue.replace(songs, startingAt: 1, shuffle: shuffled, source: .playlist("p"))
            queue.append([extra[0], songs[2]], next: true)
            XCTAssertFalse(queue.sync(with: songs))
            XCTAssertTrue(queue.sync(with: [extra[1]] + songs))
            XCTAssertFalse(queue.sync(with: [extra[1]] + songs))
            XCTAssertEqual(queue.current?.id, "2")
            XCTAssertEqual(queue.upcoming.prefix(2).map(\.id), ["x", "3"])
            XCTAssertEqual(queue.songs.count, 6)
            queue.toggleShuffle()
            XCTAssertEqual(queue.upcoming.prefix(2).map(\.id), ["x", "3"])
            queue.removeUpcoming(at: [queue.index + 1])
            XCTAssertTrue(queue.sync(with: songs))
            XCTAssertEqual(queue.upcoming.first?.id, "3")
            XCTAssertFalse(queue.songs.contains { $0.id == "x" })
            XCTAssertTrue(queue.advance())
            XCTAssertTrue(queue.sync(with: [extra[1]] + songs))
            XCTAssertEqual(queue.songs.filter { $0.id == "3" }.count, 1)
        }
    }

    func testSteppingBackBeforeSourceSyncDoesNotDuplicateRegularSongs() throws {
        let songs = try decodeSongs()
        let extra = try decodeSongs(#"[{"id":"x","title":"X"},{"id":"y","title":"Y"}]"#)
        var queue = PlaybackQueue()
        queue.replace(songs, startingAt: 1, source: .playlist("p"))
        queue.append(extra[0], next: true)
        XCTAssertTrue(queue.previous())
        XCTAssertFalse(queue.sync(with: songs))
        XCTAssertTrue(queue.sync(with: [extra[1]] + songs))
        XCTAssertEqual(queue.current?.id, "1")
        XCTAssertEqual(queue.songs.map(\.id), ["y", "1", "2", "x", "3"])
        XCTAssertTrue(queue.advance())
        XCTAssertEqual(queue.upcoming.first?.id, "x")
    }

    func testManualSkippingWrapsAndKeepsRepeatOne() throws {
        var queue = PlaybackQueue()
        queue.replace(try decodeSongs())
        queue.repeatMode = .one
        XCTAssertTrue(queue.previous())
        XCTAssertEqual(queue.current?.id, "3")
        XCTAssertTrue(queue.advance())
        XCTAssertEqual(queue.current?.id, "1")
        XCTAssertTrue(queue.advance())
        XCTAssertTrue(queue.advance(automatic: true))
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.repeatMode, .one)
    }
}
