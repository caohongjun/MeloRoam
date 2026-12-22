import AVFAudio
import XCTest
@testable import MeloRoamCore

final class VorbisTests: XCTestCase {
    // A generated 440 Hz tone, 1.25 seconds at 44.1 kHz, encoded with libvorbis.
    private func fixture() throws -> URL {
        try XCTUnwrap(Bundle.module.url(forResource: "tone", withExtension: "ogg", subdirectory: "Fixtures"))
    }

    private func directory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testRealVorbisTagsAndCodecRoundTrip() throws {
        let url = try fixture()
        XCTAssertFalse(try OggOpus.hasOpusHeader(url))
        XCTAssertNil(try OggOpus.read(from: url))
        let info = try VorbisPlayback.inspect(url).metadata
        XCTAssertEqual(info.oggCodec, .vorbis)
        XCTAssertEqual(info.sampleRate, 44100)
        XCTAssertEqual(info.channels, 1)
        XCTAssertEqual(info.duration, 1.25)
        XCTAssertEqual(info.title, "Sunrise")
        XCTAssertEqual(info.artist, "晨光")
        XCTAssertEqual(info.album, "MeloRoam")
        XCTAssertEqual(info.lyrics, "[00:00.10]First")
        let stored = try JSONEncoder().encode(info)
        XCTAssertEqual(try JSONDecoder().decode(TrackMetadata.self, from: stored).oggCodec, .vorbis)
        XCTAssertNil(try JSONDecoder().decode(TrackMetadata.self, from: Data(#"{"tags":{}}"#.utf8)).oggCodec)
    }

    func testSeekablePCMIsTemporaryAndOriginalIsUnchanged() async throws {
        let source = try fixture()
        let original = try Data(contentsOf: source)
        var decoded: VorbisPlayback? = try await VorbisPlayback.prepare(source)
        let url = try XCTUnwrap(decoded?.url)
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.length, 55125)
        file.framePosition = 44100
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 512))
        try file.read(into: buffer)
        XCTAssertEqual(buffer.frameLength, 512)
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        XCTAssertTrue(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)).contains { abs($0) > 0.01 })
        decoded = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try Data(contentsOf: source), original)
    }

    func testShareWiFiFolderAndURLFormats() throws {
        let source = try fixture()
        let dir = try directory()
        let queue = ShareImportQueue(directory: dir.appendingPathComponent("Queue"))
        for name in ["Tone.OGG", "Tone.oGa"] {
            XCTAssertTrue(WiFiTransferFormat.isSupported(filename: name))
            XCTAssertTrue(ShareImportFormat.isSupported(filename: name))
            XCTAssertTrue(MusicFolderScan.audioExtensions.contains((name as NSString).pathExtension.lowercased()))
        }
        XCTAssertEqual(URLImportHelper.audioExtension(forContentType: "audio/vorbis"), "ogg")
        XCTAssertEqual(URLImportHelper.audioExtension(forContentType: "audio/ogg; codecs=vorbis"), "ogg")
        XCTAssertEqual(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "org.xiph.ogg-vorbis"), "ogg")
        XCTAssertThrowsError(try queue.stageFile(from: source, originalFilename: "Wrong.opus"))
        guard case .staged(let item) = try queue.stageFile(from: source, originalFilename: "Music.OGA") else {
            return XCTFail("Vorbis was not staged")
        }
        XCTAssertEqual(try OggAudio.codec(of: queue.fileURL(for: item)), .vorbis)
        XCTAssertEqual(try MusicFolderScan.scan(dir).files.map(\.lastPathComponent), [item.stagedFilename])
    }

    func testRejectMalformedHeadersAndMissingAudio() throws {
        let bytes = try Data(contentsOf: fixture())
        let url = try directory().appendingPathComponent("broken.ogg")
        for index in [28, 35, 39, 56, 57] {
            var data = bytes
            data[index] = index == 35 ? 1 : 0
            try data.write(to: url)
            XCTAssertNil(try OggAudio.codec(of: url))
        }
        try bytes.prefix(58).write(to: url)
        XCTAssertEqual(try OggAudio.codec(of: url), .vorbis)
        XCTAssertThrowsError(try VorbisPlayback.inspect(url))
        try bytes.dropLast(100).write(to: url)
        XCTAssertThrowsError(try VorbisPlayback.inspect(url))
    }

    func testDecoderAcceptsContinuedCoverPageWithUnknownGranule() throws {
        // The same tone with a synthetic 50 KB picture payload. The first comment
        // page finishes no packets, so its granule position is -1.
        let url = try XCTUnwrap(Bundle.module.url(forResource: "cover", withExtension: "ogg", subdirectory: "Fixtures"))
        let result = try VorbisPlayback.inspect(url)
        XCTAssertEqual(result.metadata.duration, 1.25)
        XCTAssertEqual(result.artwork, Data(repeating: 21, count: 50000))
    }

    func testCommentSpanningPagesExtractsFrontCoverAndRequiresFramingBit() throws {
        let file = try directory().appendingPathComponent("cover.ogg")
        let header = try Data(contentsOf: fixture()).prefix(58)
        func page(_ payload: Data, number: UInt8, continued: Bool) -> Data {
            var page = Data(header.prefix(28))
            page[5] = continued ? 1 : 0
            page[18] = number
            page[27] = UInt8(payload.count)
            return page + payload
        }
        let image = Data(repeating: 21, count: 160)
        let picture = Data([0, 0, 0, 3]) + Data(repeating: 0, count: 27) + [160] + image
        let field = Data("METADATA_BLOCK_PICTURE=\(picture.base64EncodedString())".utf8)
        var packet = Data("\u{3}vorbis".utf8) + [0, 0, 0, 0, 1, 0, 0, 0]
        packet += [UInt8(field.count & 255), UInt8(field.count >> 8), 0, 0]
        packet += field
        let first = header + page(packet.prefix(255), number: 1, continued: false)
        for bit: UInt8 in [1, 0] {
            try (first + page(packet.dropFirst(255) + [bit], number: 2, continued: true)).write(to: file)
            let result = try OggAudio.read(from: file)
            if bit == 0 {
                XCTAssertNil(result)
            } else {
                XCTAssertEqual(result?.artwork, image)
                XCTAssertNil(result?.metadata.tags["METADATA_BLOCK_PICTURE"])
            }
        }
    }
}
