import Foundation
import Testing
@testable import MeloRoamCore

@Suite("URLImportHelper")
struct URLImportHelperTests {
    @Test("Validates HTTPS URLs and rejects HTTP or invalid input")
    func validation() {
        #expect(URLImportHelper.validate("") == .empty)
        #expect(URLImportHelper.validate("   \n ") == .empty)
        #expect(URLImportHelper.validate("http://example.com/song.mp3") == .httpsRequired)
        #expect(URLImportHelper.validate("HTTP://example.com/song.mp3") == .httpsRequired)
        #expect(URLImportHelper.validate("ftp://example.com/song.mp3") == .invalidURL)
        #expect(URLImportHelper.validate("example.com/song.mp3") == .invalidURL)
        #expect(URLImportHelper.validate("https://") == .invalidURL)

        let valid = URLImportHelper.validate("  https://cdn.example.com/audio/track%201.flac  ")
        #expect(valid == .valid(URL(string: "https://cdn.example.com/audio/track%201.flac")!))
    }

    @Test("Detects non-audio Content-Types while allowing audio and octet-stream")
    func contentTypeGuard() {
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: "text/html; charset=utf-8") == true)
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: "application/json") == true)
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: "image/png") == true)
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: "audio/mpeg") == false)
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: "audio/flac") == false)
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: "application/octet-stream") == false)
        #expect(URLImportHelper.isObviouslyNonAudio(contentType: nil) == false)
    }

    @Test("Parses Content-Disposition filenames including UTF-8 RFC 5987")
    func contentDispositionParsing() {
        #expect(
            URLImportHelper.parseContentDispositionFilename(#"attachment; filename="My Song.mp3""#)
                == "My Song.mp3"
        )
        #expect(
            URLImportHelper.parseContentDispositionFilename(
                "attachment; filename=\"fallback.mp3\"; filename*=UTF-8''%E6%98%9F%E6%9C%88%E7%A5%9E%E8%AF%9D.flac"
            ) == "星月神话.flac"
        )
    }

    @Test("Resolves filename and extension from Content-Disposition, URL, or Content-Type")
    func filenameResolution() {
        let direct = URLImportHelper.resolveFilename(
            url: URL(string: "https://cdn.example.com/music/demo.m4a")!,
            suggestedFilename: "demo.m4a",
            contentDisposition: nil,
            contentType: "audio/mp4"
        )
        #expect(direct.displayFilename == "demo.m4a")
        #expect(direct.fileExtension == "m4a")

        let queryDownload = URLImportHelper.resolveFilename(
            url: URL(string: "https://cdn.example.com/download?id=42")!,
            suggestedFilename: "download",
            contentDisposition: nil,
            contentType: "audio/flac"
        )
        #expect(queryDownload.displayFilename == "download.flac")
        #expect(queryDownload.fileExtension == "flac")

        let cdOverride = URLImportHelper.resolveFilename(
            url: URL(string: "https://cdn.example.com/file/123")!,
            suggestedFilename: "123",
            contentDisposition: #"attachment; filename="Album Track.wav""#,
            contentType: "application/octet-stream"
        )
        #expect(cdOverride.displayFilename == "Album Track.wav")
        #expect(cdOverride.fileExtension == "wav")
    }
}
