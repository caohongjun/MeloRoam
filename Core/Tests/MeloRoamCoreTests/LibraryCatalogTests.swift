import XCTest
@testable import MeloRoamCore

final class LibraryCatalogTests: XCTestCase {
    func testCompactingDropsFormatCopiesButKeepsTheirOwnTags() {
        let metadata = TrackMetadata(tags: [
            "ARTIST": ["Band"], "ID3/TPE1": ["Band"], "ID3/TXXX": ["Only here"],
            "LYRICS": ["La la"], "ID3/USLT": ["La la"],
        ])
        let compact = metadata.compacted()
        XCTAssertEqual(compact.tags.keys.sorted(), ["ARTIST", "ID3/TXXX", "LYRICS"])
        XCTAssertEqual(compact.artist, "Band")
        XCTAssertEqual(compact.lyrics, "La la")
    }

    func testLookupsIgnoreCaseSpacingAndPunctuationInTagNames() {
        let metadata = TrackMetadata(tags: [
            "album artist": ["First"], "ALBUM_ARTIST": ["Second"], "Date": ["2019-05-01"], "GENRE": ["Rock"],
        ])
        XCTAssertEqual(metadata.albumArtist, "Second; First")
        XCTAssertEqual(metadata.year, 2019)
        XCTAssertNil(TrackMetadata(tags: ["GENRES": ["Pop"]]).genre)
        XCTAssertEqual(TrackMetadata(tags: ["Genre": ["Pop"]]).genre, "Pop")
    }

    func testNewTracksDoNotStoreLyricsTheirTagsHold() {
        let metadata = TrackMetadata(tags: ["LYRICS": ["Words"], "ID3/USLT": ["Words"]])
        let track = LocalTrack(
            filename: "a.mp3", title: "A", artist: nil, album: nil, lyrics: "Words", metadata: metadata)
        XCTAssertNil(track.lyrics)
        XCTAssertEqual(track.metadata?.tags.keys.sorted(), ["LYRICS"])
        let untagged = LocalTrack(filename: "b.mp3", title: "B", artist: nil, album: nil, lyrics: "Other")
        XCTAssertEqual(untagged.lyrics, "Other")
    }

    func testSavedLibrariesAreCompactedOnce() throws {
        let track = LocalTrack(
            id: "a", filename: "a.mp3", title: "A", artist: "Band", album: "One",
            metadata: TrackMetadata(tags: ["ARTIST": ["Band"], "LYRICS": ["Words"]]))
        // A library saved by an older version, with format copies and lyrics stored twice.
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalLibraryIndex(tracks: [track])))
                as? [String: Any])
        var tracks = try XCTUnwrap(json["tracks"] as? [[String: Any]])
        var metadata = try XCTUnwrap(tracks[0]["metadata"] as? [String: Any])
        metadata["tags"] = ["ARTIST": ["Band"], "ID3/TPE1": ["Band"], "LYRICS": ["Words"]]
        tracks[0]["metadata"] = metadata
        tracks[0]["lyrics"] = "Words"
        json["tracks"] = tracks
        var index = try JSONDecoder().decode(
            LocalLibraryIndex.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(index.tracks[0].lyrics, "Words")

        XCTAssertTrue(index.compact())
        XCTAssertNil(index.tracks[0].lyrics)
        XCTAssertEqual(index.tracks[0].metadata?.tags.keys.sorted(), ["ARTIST", "LYRICS"])
        XCTAssertFalse(index.compact())
    }

    func testTracksVersionChangesWithSongsOnly() {
        var index = LocalLibraryIndex(tracks: [
            LocalTrack(id: "a", filename: "a.mp3", title: "A", artist: nil, album: nil)
        ])
        let version = index.tracksVersion
        index.addFolder(LinkedFolder(id: "f", name: "Music", bookmark: Data()))
        XCTAssertEqual(index.tracksVersion, version)
        index.append(LocalTrack(id: "b", filename: "b.mp3", title: "B", artist: nil, album: nil))
        XCTAssertNotEqual(index.tracksVersion, version)
    }

    func testCatalogSortsAlbumsAndFindsTheirYearInAnySong() {
        let index = LocalLibraryIndex(tracks: [
            LocalTrack(
                id: "1", filename: "1.mp3", title: "Zeta", artist: "Band", album: "Old", track: 1,
                added: Date(timeIntervalSince1970: 10)),
            LocalTrack(
                id: "2", filename: "2.mp3", title: "Alpha", artist: "Band", album: "Old", track: 2,
                added: Date(timeIntervalSince1970: 20), metadata: TrackMetadata(tags: ["DATE": ["1999"]])),
            LocalTrack(
                id: "3", filename: "3.mp3", title: "Middle", artist: "Other", album: "New",
                added: Date(timeIntervalSince1970: 30)),
        ])
        let catalog = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        XCTAssertEqual(catalog.albums.map(\.name), ["New", "Old"])
        XCTAssertEqual(catalog.newestAlbums.map(\.name), ["New", "Old"])
        XCTAssertEqual(catalog.songs.map(\.title), ["Alpha", "Middle", "Zeta"])
        XCTAssertEqual(catalog.artists.map(\.name), ["Band", "Other"])
        XCTAssertEqual(catalog.albumsByID[catalog.albums[1].id]?.year, 1999)
        XCTAssertEqual(catalog.songsByID["3"]?.title, "Middle")

        var resorted = catalog
        resorted.sortSongs(index, by: .title, reversed: true)
        XCTAssertEqual(resorted.songs.map(\.title), ["Zeta", "Middle", "Alpha"])
    }

    func testCatalogIndexedLookupsPrecomputedDurationAndFoldedSearch() {
        let index = LocalLibraryIndex(tracks: [
            LocalTrack(
                id: "1", filename: "1.flac", title: "Café Nights", artist: "Élodie", album: "Nocturne",
                duration: 210, artworkFilename: "1.artwork"),
            LocalTrack(
                id: "2", filename: "2.mp3", title: "Sunrise", artist: "Élodie", album: "Morning",
                duration: 190),
        ])
        let catalog = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        XCTAssertEqual(catalog.totalDuration, 400)
        let artist = try! XCTUnwrap(catalog.artists.first)
        XCTAssertEqual(catalog.artistsByID[artist.id]?.name, "Élodie")
        XCTAssertEqual(catalog.artistCoverArtByID[artist.id], "1")

        let byAccentlessTitle = catalog.search("cafe")
        XCTAssertEqual(byAccentlessTitle.songs.map(\.id), ["1"])
        let byArtist = catalog.search("elodie")
        XCTAssertEqual(byArtist.artists.map(\.name), ["Élodie"])
        XCTAssertEqual(byArtist.songs.map(\.id), ["1", "2"])
    }

    func testBatchFingerprintAndTrackReplacementUpdatesInSinglePass() {
        var index = LocalLibraryIndex(tracks: [
            LocalTrack(id: "1", filename: "1.mp3", title: "One", artist: "A", album: "X"),
            LocalTrack(id: "2", filename: "2.mp3", title: "Two", artist: "B", album: "Y"),
        ])
        let fp1 = FileFingerprint(sha256: "aaa", size: 100, modified: Date(timeIntervalSince1970: 1))
        let fp2 = FileFingerprint(sha256: "bbb", size: 200, modified: Date(timeIntervalSince1970: 2))
        index.applyFingerprints(["1": fp1, "2": fp2])
        XCTAssertEqual(index.tracks[0].fingerprint, fp1)
        XCTAssertEqual(index.tracks[1].fingerprint, fp2)

        let updatedTwo = LocalTrack(id: "2", filename: "2.mp3", title: "Two Updated", artist: "B", album: "Y")
        index.replaceTracks(["2": updatedTwo])
        XCTAssertEqual(index.tracks[1].song.title, "Two Updated")
    }
}
