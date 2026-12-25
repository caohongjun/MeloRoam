import XCTest
@testable import MeloRoamCore

final class PersonalPlaylistTests: XCTestCase {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func track(_ id: String, artist: String? = nil, genre: String? = nil, daysAgo: Int = 0) -> LocalTrack {
        LocalTrack(
            id: id, filename: id + ".mp3", title: id, artist: artist, album: nil,
            added: today.addingTimeInterval(-Double(daysAgo) * 86400),
            metadata: TrackMetadata(tags: genre.map { ["GENRE": [$0]] } ?? [:]))
    }

    func testFavoritesAreSeparateFromCustomPlaylistsAndPersist() throws {
        var lists = PlaylistCollection()
        let custom = lists.create(name: "Favorites", songIDs: ["other"])
        lists.setFavorite(true, songIDs: ["a", "b", "a"])
        lists.setFavorite(true, songIDs: ["b", "c"])
        XCTAssertEqual(lists.customPlaylists, [custom])
        XCTAssertEqual(lists.favorites?.songIDs, ["c", "a", "b"])
        let data = try JSONEncoder().encode(lists)
        var restored = try JSONDecoder().decode(PlaylistCollection.self, from: data)
        restored.replaceSong("c", with: "b")
        XCTAssertEqual(restored.favorites?.songIDs, ["b", "a"])
        restored.removeSongs(["a"])
        XCTAssertEqual(restored.favorites?.songIDs, ["b"])
        restored.setFavorite(false, songIDs: ["b", "missing"])
        XCTAssertEqual(restored.favorites?.songIDs, [])
        XCTAssertEqual(restored.customPlaylists, [custom])
    }

    func testLegacyCountsAndMergedDates() throws {
        var counts = try JSONDecoder().decode(PlayCounts.self, from: Data(#"{"counts":{"old":4}}"#.utf8))
        XCTAssertEqual(counts["old"], 4)
        XCTAssertNil(counts.lastPlayedAt("old"))
        counts.record("old", at: today)
        counts.record("kept", at: today.addingTimeInterval(-10))
        counts.remove("old", replacingWith: "kept")
        let saved = try JSONDecoder().decode(PlayCounts.self, from: JSONEncoder().encode(counts))
        XCTAssertEqual(saved["kept"], 6)
        XCTAssertEqual(saved.lastPlayedAt("kept"), today)
        XCTAssertNil(saved.lastPlayedAt("old"))
    }

    func testDailyMixQuotasAndMetadataMatching() {
        var plays = PlayCounts()
        var recent = RecentlyPlayedHistory()
        let familiar = (0..<12).map { track("f\($0)", artist: "Artist", genre: "Pop") }
        let favorites = Set(familiar.prefix(6).map(\.id))
        for item in familiar.suffix(6) {
            plays.record(item.id, at: today)
            plays.record(item.id, at: today)
        }
        let related = (0..<15).map {
            $0.isMultiple(of: 2)
                ? track("r\($0)", artist: "artist", daysAgo: 10)
                : track("r\($0)", genre: "POP", daysAgo: 10)
        }
        let forgotten = (0..<10).map { track("o\($0)", daysAgo: 100) }
        for item in forgotten { plays.record(item.id, at: today.addingTimeInterval(-80 * 86400)) }
        recent.recordPlay(trackID: "o0", at: today)
        let new = (0..<8).map { track("n\($0)") }
        let mix = DailyMix.make(
            tracks: familiar + related + forgotten + new, favorites: favorites,
            plays: plays, recent: recent, now: today)
        let ids = Set(mix.songIDs)
        XCTAssertEqual(ids.count, 30)
        XCTAssertEqual(ids.intersection(familiar.map(\.id)).count, 12)
        XCTAssertEqual(ids.intersection(related.map(\.id)).count, 9)
        XCTAssertEqual(ids.intersection(forgotten.map(\.id)).count, 6)
        XCTAssertEqual(ids.intersection(new.map(\.id)).count, 3)
        XCTAssertFalse(ids.contains("o0"))
    }

    func testStableDayRefillAndRollover() throws {
        let library = (0..<50).map { track(String($0)) }
        func make(_ tracks: [LocalTrack], _ previous: DailyMix? = nil, days: Int = 0) -> DailyMix {
            DailyMix.make(
                tracks: tracks, favorites: [], plays: PlayCounts(), recent: RecentlyPlayedHistory(),
                previous: previous, now: today.addingTimeInterval(Double(days) * 86400))
        }
        let mix = make(library)
        XCTAssertEqual(Set(mix.songIDs).count, 30)
        let saved = try JSONDecoder().decode(DailyMix.self, from: JSONEncoder().encode(mix))
        XCTAssertEqual(make(library.reversed(), saved), mix)
        let reduced = library.filter { $0.id != mix.songIDs.first }
        let updated = make(reduced, saved)
        XCTAssertEqual(updated.songIDs.count, 30)
        XCTAssertEqual(updated.songIDs.dropLast(), mix.songIDs.dropFirst())
        XCTAssertFalse(updated.songIDs.contains(mix.songIDs[0]))
        let tomorrow = make(library, saved, days: 1)
        XCTAssertNotEqual(tomorrow.day, mix.day)
        XCTAssertEqual(Set(tomorrow.songIDs).union(mix.songIDs).count, 50)
        let small = make(Array(library.prefix(5)))
        XCTAssertEqual(Set(small.songIDs), Set(["0", "1", "2", "3", "4"]))
        XCTAssertEqual(make([library[0]], small).songIDs, ["0"])
        XCTAssertTrue(make([], small).songIDs.isEmpty)
    }
}
