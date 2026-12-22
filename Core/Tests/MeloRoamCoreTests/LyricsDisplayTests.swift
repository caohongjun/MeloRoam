import XCTest
@testable import MeloRoamCore

final class LyricsDisplayTests: XCTestCase {
    func testBilingualLinesShareHighlightPreviewAndSeek() throws {
        let source = EmbeddedLyrics.parse("[offset:200]\n[00:01.00]One\n[00:01.00]一\n[00:03.00]Two")
        let display = source.groupedForDisplay()
        XCTAssertEqual(source.line.count, 3)
        XCTAssertEqual(display.line.map(\.value), ["One\n一", "Two"])
        XCTAssertEqual(display.activeLineIndex(at: 0.8), 0)
        XCTAssertEqual(display.seekTime(for: 1), 2.8)
        XCTAssertEqual(display.preview(at: 0)?.secondary, "一")
        XCTAssertNil(display.preview(at: 1)?.secondary)
    }

    func testSavedVersionOrSyncedFallback() {
        let plain = EmbeddedLyrics.parse("\nFirst\n\nSecond")
        XCTAssertEqual(plain.groupedForDisplay().preview(at: nil)?.secondary, "Second")
        let choices = [plain, EmbeddedLyrics.parse("[00:05]Five")]
        XCTAssertEqual(StructuredLyrics.preferredIndex(in: choices, saved: 0), 0)
        XCTAssertEqual(StructuredLyrics.preferredIndex(in: choices, saved: 8), 1)
        XCTAssertNil(StructuredLyrics.preferredIndex(in: [], saved: 1))
    }
}
