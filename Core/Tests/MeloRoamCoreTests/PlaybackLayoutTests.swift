import XCTest
@testable import MeloRoamCore

final class PlaybackLayoutTests: XCTestCase {
    func testOuterDisplaySplitViewAndShortWindowsRemainSingleColumn() {
        XCTAssertNil(PlaybackColumns(width: 404, height: 820, regular: false))
        XCTAssertNil(PlaybackColumns(width: 510, height: 810, regular: true))
        XCTAssertNil(PlaybackColumns(width: 740, height: 400, regular: true))
        XCTAssertNil(PlaybackColumns(width: 720, height: 680, regular: false))
    }

    func testInnerDisplayAndLargeWindow() throws {
        let inner = try XCTUnwrap(PlaybackColumns(width: 640, height: 700, regular: true))
        XCTAssertEqual(inner.leading + inner.gap + inner.trailing, 640)
        XCTAssertEqual(inner.leading, inner.trailing)
        let pad = try XCTUnwrap(PlaybackColumns(width: 1380, height: 980, regular: true))
        XCTAssertEqual(pad.leading + pad.gap + pad.trailing, 1120)
    }

    func testBookPoseKeepsTheWholeAsymmetricDivisionFree() throws {
        let fold = CGRect(x: 320, y: 0, width: 36, height: 720)
        let columns = try XCTUnwrap(PlaybackColumns(width: 700, height: 720, regular: true, division: fold))
        XCTAssertEqual(columns.leading, 320)
        XCTAssertEqual(columns.gap, 36)
        XCTAssertEqual(columns.trailing, 344)
    }

    func testTabletopUsesBothSafeRegionsWithoutAssumingEqualHalves() throws {
        let fold = CGRect(x: 0, y: 350, width: 680, height: 56)
        let layout = try XCTUnwrap(TabletopLayout(height: 840, division: fold))
        XCTAssertEqual(layout.upper, 350)
        XCTAssertEqual(layout.gap, 56)
        XCTAssertEqual(layout.lower, 434)
        XCTAssertNil(TabletopLayout(height: 840, division: nil))
        XCTAssertNil(TabletopLayout(height: 840, division: CGRect(x: 316, y: 0, width: 48, height: 840)))
        XCTAssertNil(TabletopLayout(height: 320, division: fold))
    }

    func testLandscapeReservesTransportWidthAndLeavesTallLayoutsAlone() throws {
        for width: CGFloat in [480, 568, 740, 932] {
            let layout = try XCTUnwrap(PlaybackColumns.landscape(width: width, height: 320, compactHeight: true))
            XCTAssertGreaterThanOrEqual(layout.trailing, 260)
            XCTAssertGreaterThanOrEqual(layout.leading, 200)
            XCTAssertEqual(layout.leading + layout.gap + layout.trailing, width, accuracy: 0.01)
        }
        XCTAssertNil(PlaybackColumns.landscape(width: 390, height: 800, compactHeight: false))
        XCTAssertNil(PlaybackColumns.landscape(width: 960, height: 670, compactHeight: false))
    }
}
