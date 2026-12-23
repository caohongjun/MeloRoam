import Foundation
import XCTest
@testable import MeloRoamCore

final class ReviewPromptPolicyTests: XCTestCase {
    private let policy = ReviewPromptPolicy()

    func testFirstNaturalCompletionInForegroundWithoutModalIsEligible() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(
            policy.shouldRequestReview(
                lastRequestedAt: nil,
                now: now,
                isForeground: true,
                hasPresentedModal: false
            )
        )
    }

    func testBackgroundIsNotEligible() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(
            policy.shouldRequestReview(
                lastRequestedAt: nil,
                now: now,
                isForeground: false,
                hasPresentedModal: false
            )
        )
    }

    func testPresentedModalIsNotEligible() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(
            policy.shouldRequestReview(
                lastRequestedAt: nil,
                now: now,
                isForeground: true,
                hasPresentedModal: true
            )
        )
    }

    func testWithinThirtyDaysIsNotEligible() {
        let last = Date(timeIntervalSince1970: 1_700_000_000)
        let almostThirtyDaysLater = last.addingTimeInterval(30 * 24 * 60 * 60 - 1)
        XCTAssertFalse(
            policy.shouldRequestReview(
                lastRequestedAt: last,
                now: almostThirtyDaysLater,
                isForeground: true,
                hasPresentedModal: false
            )
        )
    }

    func testAtOrAfterThirtyDaysIsEligible() {
        let last = Date(timeIntervalSince1970: 1_700_000_000)
        let exactlyThirtyDaysLater = last.addingTimeInterval(30 * 24 * 60 * 60)
        let afterThirtyDays = last.addingTimeInterval(31 * 24 * 60 * 60)
        XCTAssertTrue(
            policy.shouldRequestReview(
                lastRequestedAt: last,
                now: exactlyThirtyDaysLater,
                isForeground: true,
                hasPresentedModal: false
            )
        )
        XCTAssertTrue(
            policy.shouldRequestReview(
                lastRequestedAt: last,
                now: afterThirtyDays,
                isForeground: true,
                hasPresentedModal: false
            )
        )
    }

    func testClockSkewBackwardsIsNotEligible() {
        let last = Date(timeIntervalSince1970: 1_700_000_000)
        let earlier = last.addingTimeInterval(-3600)
        XCTAssertFalse(
            policy.shouldRequestReview(
                lastRequestedAt: last,
                now: earlier,
                isForeground: true,
                hasPresentedModal: false
            )
        )
    }

    func testSeekNearEndDetection() {
        XCTAssertTrue(policy.isSeekNearEnd(target: 176, duration: 180))
        XCTAssertTrue(policy.isSeekNearEnd(target: 180, duration: 180))
        XCTAssertFalse(policy.isSeekNearEnd(target: 174.9, duration: 180))
        XCTAssertFalse(policy.isSeekNearEnd(target: 0, duration: 180))
        XCTAssertFalse(policy.isSeekNearEnd(target: 10, duration: 0))
        XCTAssertFalse(policy.isSeekNearEnd(target: .nan, duration: 180))
    }

    func testCooldownClearWithoutPreviousRequest() {
        XCTAssertTrue(policy.isCooldownClear(lastRequestedAt: nil))
    }

    func testCooldownClearAfterThirtyDays() {
        let last = Date(timeIntervalSince1970: 1_700_000_000)
        let almostThirtyDays = last.addingTimeInterval(30 * 24 * 60 * 60 - 1)
        let thirtyDays = last.addingTimeInterval(30 * 24 * 60 * 60)
        XCTAssertFalse(policy.isCooldownClear(lastRequestedAt: last, now: almostThirtyDays))
        XCTAssertTrue(policy.isCooldownClear(lastRequestedAt: last, now: thirtyDays))
    }

    func testPendingExpiryAfterTwentyFourHours() {
        let triggeredAt = Date(timeIntervalSince1970: 1_700_000_000)
        let almostExpired = triggeredAt.addingTimeInterval(24 * 60 * 60 - 1)
        let expired = triggeredAt.addingTimeInterval(24 * 60 * 60)
        XCTAssertFalse(policy.isPendingExpired(triggeredAt: triggeredAt, now: almostExpired))
        XCTAssertTrue(policy.isPendingExpired(triggeredAt: triggeredAt, now: expired))
        XCTAssertFalse(policy.isPendingExpired(triggeredAt: triggeredAt, now: triggeredAt.addingTimeInterval(-60)))
    }

    func testNaturalCompletionFallbackOncePerMarketingVersion() {
        XCTAssertTrue(
            policy.shouldUseNaturalCompletionFallback(lastTriggeredVersion: nil, currentVersion: "2.0.0"))
        XCTAssertFalse(
            policy.shouldUseNaturalCompletionFallback(lastTriggeredVersion: "2.0.0", currentVersion: "2.0.0"))
        XCTAssertTrue(
            policy.shouldUseNaturalCompletionFallback(lastTriggeredVersion: "2.0.0", currentVersion: "2.0.1"))
        XCTAssertFalse(
            policy.shouldUseNaturalCompletionFallback(lastTriggeredVersion: "2.0.0", currentVersion: ""))
    }
}
