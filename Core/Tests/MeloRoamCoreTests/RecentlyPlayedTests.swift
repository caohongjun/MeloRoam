import XCTest
@testable import MeloRoamCore

final class RecentlyPlayedTests: XCTestCase {
    func testRecordPlayDeduplicatesMovesToFrontAndCapsAt100() {
        var history = RecentlyPlayedHistory()
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        for index in 0..<105 {
            history.recordPlay(trackID: "track-\(index)", at: base.addingTimeInterval(Double(index)))
        }

        XCTAssertEqual(history.entries.count, 100)
        XCTAssertEqual(history.entries.first?.trackID, "track-104")
        XCTAssertEqual(history.entries.last?.trackID, "track-5")

        // Replaying an existing entry moves it to front without increasing count.
        history.recordPlay(trackID: "track-42", at: base.addingTimeInterval(500))
        XCTAssertEqual(history.entries.count, 100)
        XCTAssertEqual(history.entries.first?.trackID, "track-42")
        XCTAssertEqual(history.entries.filter { $0.trackID == "track-42" }.count, 1)
    }

    func testResolvedTrackIDsFiltersMissingTracksAndLimitsCount() {
        var history = RecentlyPlayedHistory()
        let now = Date()
        for index in 1...12 {
            history.recordPlay(trackID: "t\(index)", at: now.addingTimeInterval(Double(index)))
        }

        let existing = Set((1...12).map { "t\($0)" }).subtracting(["t11", "t9"])
        let resolved = history.resolvedTrackIDs(existingTrackIDs: existing, limit: 8)
        XCTAssertEqual(resolved, ["t12", "t10", "t8", "t7", "t6", "t5", "t4", "t3"])
    }

    func testRemoveAndReplaceAndStorageRoundTrip() throws {
        var history = RecentlyPlayedHistory()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        history.recordPlay(trackID: "a", at: now)
        history.recordPlay(trackID: "b", at: now.addingTimeInterval(10))
        history.recordPlay(trackID: "c", at: now.addingTimeInterval(20))

        XCTAssertTrue(history.replaceTrack("a", with: "d"))
        XCTAssertTrue(history.removeTracks(["b"]))
        XCTAssertEqual(history.entries.map(\.trackID), ["c", "d"])

        let data = try JSONEncoder().encode(history)
        let decoded = try JSONDecoder().decode(RecentlyPlayedHistory.self, from: data)
        XCTAssertEqual(decoded, history)
    }
}
