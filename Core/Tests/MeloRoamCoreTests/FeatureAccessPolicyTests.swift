import XCTest
@testable import MeloRoamCore

final class FeatureAccessPolicyTests: XCTestCase {
    func testTrackQuotaBoundaries() {
        XCTAssertEqual(FeatureAccessPolicy.maxFreeTracks, 100)
        XCTAssertEqual(FeatureAccessPolicy.remainingTrackSlots(existingTrackCount: 0, status: .free), 100)
        XCTAssertEqual(FeatureAccessPolicy.remainingTrackSlots(existingTrackCount: 99, status: .free), 1)
        XCTAssertEqual(FeatureAccessPolicy.remainingTrackSlots(existingTrackCount: 100, status: .free), 0)
        XCTAssertEqual(FeatureAccessPolicy.remainingTrackSlots(existingTrackCount: 145, status: .free), 0)
        XCTAssertNil(FeatureAccessPolicy.remainingTrackSlots(existingTrackCount: 145, status: .pro))

        XCTAssertTrue(FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: 99, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: 100, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: 120, status: .checking))
        XCTAssertFalse(FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: 100, status: .unknown))
        XCTAssertTrue(FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: 120, status: .pro))
    }

    func testBatchImportPartialAllowance() {
        let partial = FeatureAccessPolicy.batchImportAllowance(
            existingTrackCount: 95, candidateValidNewCount: 10, status: .free)
        XCTAssertEqual(partial.allowed, 5)
        XCTAssertEqual(partial.skippedForQuota, 5)

        let exact = FeatureAccessPolicy.batchImportAllowance(
            existingTrackCount: 99, candidateValidNewCount: 1, status: .free)
        XCTAssertEqual(exact.allowed, 1)
        XCTAssertEqual(exact.skippedForQuota, 0)

        let overQuota = FeatureAccessPolicy.batchImportAllowance(
            existingTrackCount: 130, candidateValidNewCount: 4, status: .free)
        XCTAssertEqual(overQuota.allowed, 0)
        XCTAssertEqual(overQuota.skippedForQuota, 4)

        let pro = FeatureAccessPolicy.batchImportAllowance(
            existingTrackCount: 250, candidateValidNewCount: 40, status: .pro)
        XCTAssertEqual(pro.allowed, 40)
        XCTAssertEqual(pro.skippedForQuota, 0)
    }

    func testPlaylistAndLinkedFolderLimits() {
        XCTAssertEqual(FeatureAccessPolicy.maxFreePlaylists, 3)
        XCTAssertTrue(FeatureAccessPolicy.canCreatePlaylist(existingPlaylistCount: 2, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canCreatePlaylist(existingPlaylistCount: 3, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canCreatePlaylist(existingPlaylistCount: 5, status: .unknown))
        XCTAssertTrue(FeatureAccessPolicy.canCreatePlaylist(existingPlaylistCount: 5, status: .pro))

        XCTAssertEqual(FeatureAccessPolicy.maxFreeLinkedFolders, 1)
        XCTAssertTrue(
            FeatureAccessPolicy.canLinkFolder(
                existingFolderCount: 0, isReconnectingExisting: false, matchesExistingFolder: false, status: .free))
        XCTAssertFalse(
            FeatureAccessPolicy.canLinkFolder(
                existingFolderCount: 1, isReconnectingExisting: false, matchesExistingFolder: false, status: .free))
        XCTAssertTrue(
            FeatureAccessPolicy.canLinkFolder(
                existingFolderCount: 1, isReconnectingExisting: true, matchesExistingFolder: false, status: .free))
        XCTAssertTrue(
            FeatureAccessPolicy.canLinkFolder(
                existingFolderCount: 1, isReconnectingExisting: false, matchesExistingFolder: true, status: .free))
        XCTAssertTrue(
            FeatureAccessPolicy.canLinkFolder(
                existingFolderCount: 4, isReconnectingExisting: false, matchesExistingFolder: false, status: .pro))
    }

    func testPlayerStyleThemeAndDuplicateReviewAccess() {
        XCTAssertTrue(FeatureAccessPolicy.canApplyPlayerStyle(.classic, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canApplyPlayerStyle(.vinyl, status: .free))
        XCTAssertTrue(FeatureAccessPolicy.canApplyPlayerStyle(.vinyl, status: .pro))
        XCTAssertEqual(FeatureAccessPolicy.effectivePlayerStyle(selected: .vinyl, status: .free), .classic)
        XCTAssertEqual(FeatureAccessPolicy.effectivePlayerStyle(selected: .vinyl, status: .pro), .vinyl)

        XCTAssertTrue(FeatureAccessPolicy.canApplyColorTheme(.systemDefault, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canApplyColorTheme(.velvetVinyl, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canApplyColorTheme(.midnight, status: .unknown))
        XCTAssertTrue(FeatureAccessPolicy.canApplyColorTheme(.midnight, status: .pro))
        XCTAssertTrue(FeatureAccessPolicy.canApplyColorTheme(.sageMatcha, status: .pro))
        XCTAssertFalse(FeatureAccessPolicy.canApplyColorTheme(.rosewood, status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canApplyColorTheme(.goldenHour, status: .free))
        XCTAssertTrue(FeatureAccessPolicy.canApplyColorTheme(.rosewood, status: .pro))
        XCTAssertTrue(FeatureAccessPolicy.canApplyColorTheme(.goldenHour, status: .pro))
        XCTAssertEqual(FeatureAccessPolicy.effectiveColorTheme(selected: .velvetVinyl, status: .free), .systemDefault)
        XCTAssertEqual(FeatureAccessPolicy.effectiveColorTheme(selected: .midnight, status: .pro), .midnight)
        XCTAssertEqual(FeatureAccessPolicy.effectiveColorTheme(selected: .rosewood, status: .free), .systemDefault)
        XCTAssertEqual(FeatureAccessPolicy.effectiveColorTheme(selected: .goldenHour, status: .pro), .goldenHour)

        XCTAssertFalse(FeatureAccessPolicy.canUseDuplicateReview(status: .checking))
        XCTAssertFalse(FeatureAccessPolicy.canUseDuplicateReview(status: .free))
        XCTAssertFalse(FeatureAccessPolicy.canUseDuplicateReview(status: .unknown))
        XCTAssertTrue(FeatureAccessPolicy.canUseDuplicateReview(status: .pro))
    }

    func testEntitlementStateResolverHandlesVerificationOfflineAndRevocation() {
        XCTAssertEqual(
            EntitlementStateResolver.resolve(
                .init(
                    foundVerifiedActive: true, sawRevocation: false, sawUnverifiedFailure: false,
                    hadVerifiedInSession: false)),
            .pro)

        XCTAssertEqual(
            EntitlementStateResolver.resolve(
                .init(
                    foundVerifiedActive: false, sawRevocation: true, sawUnverifiedFailure: false,
                    hadVerifiedInSession: true)),
            .free)

        XCTAssertEqual(
            EntitlementStateResolver.resolve(
                .init(
                    foundVerifiedActive: false, sawRevocation: false, sawUnverifiedFailure: true,
                    hadVerifiedInSession: false)),
            .unknown)

        XCTAssertEqual(
            EntitlementStateResolver.resolve(
                .init(
                    foundVerifiedActive: false, sawRevocation: false, sawUnverifiedFailure: true,
                    hadVerifiedInSession: true)),
            .pro)

        XCTAssertEqual(
            EntitlementStateResolver.resolve(
                .init(
                    foundVerifiedActive: false, sawRevocation: false, sawUnverifiedFailure: false,
                    hadVerifiedInSession: false)),
            .free)
    }
}
