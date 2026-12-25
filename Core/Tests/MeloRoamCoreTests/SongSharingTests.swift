import XCTest
@testable import MeloRoamCore

final class SongSharingTests: XCTestCase {
    func testCardAndClipboardUseLibraryLabels() {
        let track = LocalTrack(
            filename: "private/song.flac", title: "海岸慢车", artist: "林屿", album: "日落之前", duration: 248)
        let info = SongShareInfo(track.song)
        XCTAssertEqual(info.duration, "04:08")
        XCTAssertEqual(info.subtitle, "林屿   /   日落之前")
        XCTAssertEqual(info.text(albumLabel: "专辑", useBookTitles: true), "《海岸慢车》 — 林屿\n专辑《日落之前》")
        XCTAssertEqual(info.text(albumLabel: "Album", useBookTitles: false), "海岸慢车 — 林屿\nAlbum: 日落之前")
    }

    func testOmitMissingTagsAndDuration() {
        let song = LocalTrack(filename: "folder/a.mp3", title: "A", artist: nil, album: nil, duration: 0).song
        let info = SongShareInfo(song)
        XCTAssertEqual(info.subtitle, "")
        XCTAssertEqual(info.text(albumLabel: "Album", useBookTitles: false), "A")
        XCTAssertNil(info.duration)
    }

    func testOriginalIsAnIsolatedCopyAndCleansUp() async throws {
        let bytes = Data(repeating: 42, count: 1_100_000)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".flac")
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        var copy: SongShareFile? = try await .original(source: source, originalFilename: "../../海岸慢车.FLAC")
        let url = try XCTUnwrap(copy?.url)
        XCTAssertEqual(url.lastPathComponent, "海岸慢车.FLAC")
        XCTAssertNotEqual(url.deletingLastPathComponent(), source.deletingLastPathComponent())
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        copy = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testCardNeverUsesTitleAsPath() async throws {
        let file = try await SongShareFile.card(png: Data([1, 2]), title: "a/b:c")
        XCTAssertEqual(file.url.lastPathComponent, "a-b-c.png")
        XCTAssertEqual(try Data(contentsOf: file.url), Data([1, 2]))
    }

    func testRejectDirectory() async {
        do {
            _ = try await SongShareFile.original(source: FileManager.default.temporaryDirectory, originalFilename: nil)
            XCTFail("Must never share a folder")
        } catch {}
    }
}
