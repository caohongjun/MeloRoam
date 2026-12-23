import Foundation
import Testing
@testable import MeloRoamCore

@Suite("URLImportHelper")
struct URLImportHelperTests {
    @Test("Dropbox preview links become downloads without rewriting signed values or retry input")
    func dropboxFileLinks() {
        let file = "https://www.dropbox.com/scl/fi/id/My%20Song.mp3?rlkey=x%2By%26z&dl=0&st=a+b#part"
        let direct = file.replacingOccurrences(of: "dl=0", with: "dl=1")
        let batch = URLImportBatch("\(file)\n\(direct)")
        #expect(batch.links.count == 1)
        #expect(batch.next?.validation == .valid(URL(string: direct)!))
        #expect(batch.remainingInput == file)
        #expect(URLImportHelper.validate(direct) == .valid(URL(string: direct)!))

        let legacy = "https://dropbox.com/s/id/song.flac"
        #expect(URLImportHelper.validate(legacy) == .valid(URL(string: legacy + "?dl=1")!))
        let shared = "https://www.dropbox.com/scl/fi/id/song.mp3?rlkey=key"
        #expect(URLImportHelper.validate(shared) == .valid(URL(string: shared + "&dl=1")!))
    }

    @Test("Dropbox folders, raw files and other hosts keep their URLs")
    func unrelatedLinks() {
        for text in [
            "https://www.dropbox.com/scl/fo/id/music?dl=0",
            "https://www.dropbox.com/s/id/song.mp3?raw=1",
            "https://www.dropbox.com.example.com/scl/fi/id/song.mp3?dl=0",
            "https://example.com/song.mp3?dl=0",
        ] {
            #expect(URLImportHelper.validate(text) == .valid(URL(string: text)!))
        }
        #expect(URLImportHelper.validate("http://www.dropbox.com/s/id/song.mp3?dl=0") == .httpsRequired)
    }

    @Test("Multiline input keeps order, original line numbers and distinct signed URLs")
    func parseBatch() {
        let first = "https://cdn.example.com/song.mp3?key=a%2Bb&n=1"
        let second = "https://cdn.example.com/song.mp3?key=a%2Bb&n=2"
        let batch = URLImportBatch("\n  \(first)\r\n \t\r\n\(second)\r\(first) \n")
        #expect(batch.links.map(\.text) == [first, second])
        #expect(batch.links.map(\.line) == [2, 4])
        #expect(URLImportBatch(" \r\n\t \n").next == nil)
        #expect(URLImportBatch("  \(first)\n").next?.text == first)
        #expect(URLImportHelper.validate("\(first) \(second)") == .invalidURL)
    }

    @Test("Partial failure and cancellation leave only failed and pending links for editing")
    func retryBatch() {
        let first = "https://cdn.example.com/one.mp3"
        let last = "https://cdn.example.com/two.flac"
        var batch = URLImportBatch("\(first)\n\ninvalid\nhttps://cdn.example.com/copy.mp3\n\(last)")
        batch.record(.added)
        batch.recordFailure("Invalid link")
        #expect(batch.failures.first?.link.line == 3)
        batch.record(.duplicate)
        #expect(batch.next?.text == last)
        #expect(batch.remainingInput == "invalid\n\(last)")
        batch.record(.added)
        #expect(batch.next == nil)
        #expect(batch.added == 2)
        #expect(batch.duplicates == 1)
        #expect(batch.processed == 4)
        #expect(batch.remainingInput == "invalid")
    }

    @Test("Quota stops before consuming the current link")
    func quota() {
        let remaining = "https://cdn.example.com/b.mp3\nhttps://cdn.example.com/c.mp3"
        var batch = URLImportBatch("https://cdn.example.com/a.mp3\n\(remaining)")
        batch.record(.added)
        batch.record(.quotaReached)
        #expect(batch.next == nil)
        #expect(batch.quotaReached)
        #expect(batch.processed == 1)
        #expect(batch.remainingInput == remaining)
        batch.resumeAfterQuota()
        #expect(batch.next?.line == 2)
        batch.record(.duplicate)
        batch.record(.added)
        #expect(batch.added == 2)
        #expect(batch.duplicates == 1)
        #expect(batch.next == nil)
        #expect(batch.remainingInput.isEmpty)
    }

    @Test("Resuming a quota pause leaves unrelated failures for manual retry")
    func quotaWithEarlierFailure() {
        var batch = URLImportBatch("invalid\nhttps://cdn.example.com/b.mp3")
        batch.recordFailure("Invalid URL")
        batch.record(.quotaReached)
        batch.resumeAfterQuota()
        #expect(batch.next?.line == 2)
        batch.record(.added)
        #expect(batch.remainingInput == "invalid")
    }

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
        #expect(
            URLImportHelper.parseContentDispositionFilename(#"attachment; filename="a;b.mp3""#)
                == "a;b.mp3"
        )
        #expect(
            URLImportHelper.parseContentDispositionFilename(
                #"attachment; filename="a;b.mp3"; filename*=UTF-8''%E6%98%9F.flac"#
            ) == "星.flac"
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
