import Foundation
import StoreKit
import UIKit
import MeloRoamCore

/// Requests the native iOS App Store review prompt after eligible natural track completions.
@MainActor
final class ReviewPromptCoordinator {
    private static let lastRequestedAtKey = "reviewPromptLastRequestedAt"

    private let defaults: UserDefaults
    private let policy: ReviewPromptPolicy

    init(
        defaults: UserDefaults = .standard,
        policy: ReviewPromptPolicy = ReviewPromptPolicy()
    ) {
        self.defaults = defaults
        self.policy = policy
    }

    func handleNaturalTrackCompletion(hasAppModal: Bool, now: Date = Date()) {
        guard let windowScene = activeForegroundWindowScene() else { return }
        let hasPresentedModal = hasAppModal || hasPresentedViewController(in: windowScene)
        let lastRequestedAt = persistedLastRequestedAt()

        guard
            policy.shouldRequestReview(
                lastRequestedAt: lastRequestedAt,
                now: now,
                isForeground: true,
                hasPresentedModal: hasPresentedModal
            )
        else {
            return
        }

        defaults.set(now.timeIntervalSince1970, forKey: Self.lastRequestedAtKey)
        StoreKit.AppStore.requestReview(in: windowScene)
    }

    private func persistedLastRequestedAt() -> Date? {
        guard let timestamp = defaults.object(forKey: Self.lastRequestedAtKey) as? Double else {
            return nil
        }
        return Date(timeIntervalSince1970: timestamp)
    }

    private func activeForegroundWindowScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }

    private func hasPresentedViewController(in windowScene: UIWindowScene) -> Bool {
        windowScene.windows.contains { window in
            !window.isHidden && window.rootViewController?.presentedViewController != nil
        }
    }
}
