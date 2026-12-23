import XCTest
import MeloRoamCore

final class CassetteTests: XCTestCase {
    func testCassetteSelectionRequiresConfirmedPro() {
        XCTAssertEqual(PlayerStyleOption(rawValue: "cassette"), .cassette)
        for status in [ProEntitlementStatus.free, .checking, .unknown] {
            XCTAssertFalse(FeatureAccessPolicy.canApplyPlayerStyle(.cassette, status: status))
            XCTAssertEqual(FeatureAccessPolicy.effectivePlayerStyle(selected: .cassette, status: status), .classic)
        }
        XCTAssertEqual(FeatureAccessPolicy.effectivePlayerStyle(selected: .cassette, status: .pro), .cassette)
    }

    func testWindingTransfersTapeAndReversesSpeedRatio() {
        let start = CassettePosition(elapsed: 0, duration: 240)
        let mid = CassettePosition(elapsed: 120, duration: 240)
        let end = CassettePosition(elapsed: 240, duration: 240)
        XCTAssertEqual(start.supplyRadius, end.takeUpRadius)
        XCTAssertEqual(start.takeUpRadius, end.supplyRadius)
        XCTAssertEqual(mid.takeUpRadius, mid.supplyRadius)
        XCTAssertEqual(
            2 * pow(mid.takeUpRadius, 2), pow(start.supplyRadius, 2) + pow(start.takeUpRadius, 2),
            accuracy: 0.0001)
        XCTAssertLessThan(mid.supplyDegrees, mid.takeUpDegrees)
        XCTAssertGreaterThan(end.supplyDegrees - mid.supplyDegrees, end.takeUpDegrees - mid.takeUpDegrees)
        XCTAssertEqual(end.supplyDegrees, end.takeUpDegrees, accuracy: 0.0001)
    }

    func testUnknownDurationAndOutOfRangeSeeks() {
        let start = CassettePosition(elapsed: 0, duration: 10)
        XCTAssertEqual(CassettePosition(elapsed: -2, duration: 10), start)
        XCTAssertEqual(CassettePosition(elapsed: .nan, duration: .infinity), start)
        XCTAssertEqual(CassettePosition(elapsed: 15, duration: 10), CassettePosition(elapsed: 10, duration: 10))
        let unknown = CassettePosition(elapsed: 15, duration: 0)
        XCTAssertEqual(unknown.takeUpRadius, start.takeUpRadius)
        XCTAssertGreaterThan(unknown.takeUpDegrees, 0)
    }
}
