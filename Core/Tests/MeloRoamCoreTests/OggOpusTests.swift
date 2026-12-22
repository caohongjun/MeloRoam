import XCTest
@testable import MeloRoamCore

final class OggOpusTests: XCTestCase {
    private func page(_ body: Data, number: UInt8, flags: UInt8) -> Data {
        var header = Data("OggS".utf8) + Data(repeating: 0, count: 23)
        header[5] = flags
        header[18] = number
        header[26] = 1
        return header + [UInt8(body.count)] + body
    }

    func testOpusTagsAcrossPagesAndTruncation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ogg")
        defer { try? FileManager.default.removeItem(at: url) }
        let head = page(Data("OpusHead".utf8) + [1, 2] + Data(repeating: 0, count: 9), number: 0, flags: 2)
        var tags = Data("OpusTags".utf8) + [0,0,0,0, 3,0,0,0]
        for text in ["title=Morning", "ARTIST=海", "lyrics=" + String(repeating: "A", count: 224)] {
            let bytes = Data(text.utf8)
            tags.append(contentsOf: [UInt8(bytes.count), 0, 0, 0])
            tags.append(bytes)
        }
        let pages = head + page(tags.prefix(255), number: 1, flags: 0) + page(tags.dropFirst(255), number: 2, flags: 1)
        try pages.write(to: url)
        XCTAssertTrue(try OggOpus.hasOpusHeader(url))
        let metadata = try XCTUnwrap(OggOpus.read(from: url)?.metadata)
        XCTAssertEqual(metadata.title, "Morning")
        XCTAssertEqual(metadata.artist, "海")
        XCTAssertEqual(metadata.lyrics?.count, 224)
        try pages.dropLast().write(to: url)
        XCTAssertNil(try OggOpus.read(from: url))
        try page(Data([1]) + Data("vorbis".utf8) + Data(repeating: 0, count: 24), number: 0, flags: 2).write(to: url)
        XCTAssertFalse(try OggOpus.hasOpusHeader(url))
        XCTAssertThrowsError(try ShareImportQueue(directory: url.deletingLastPathComponent()).stageFile(from: url)) {
            XCTAssertEqual($0 as? ShareImportQueueError, .unsupportedFormat(url.lastPathComponent))
        }
    }
}
