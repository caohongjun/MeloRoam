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
        // The player sits in a higher window that is not key, so the system sheet would otherwise
        // attach to the window underneath it.
        makeTopWindowKey(in: windowScene)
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

    /// StoreKit presents the review sheet on the scene's key window. The full-screen player is already
    /// the top window, so making it key puts that sheet above the player.
    private func makeTopWindowKey(in windowScene: UIWindowScene) {
        guard
            let topWindow = windowScene.windows
                .filter({ !$0.isHidden })
                .max(by: { $0.windowLevel < $1.windowLevel }),
            !topWindow.isKeyWindow
        else { return }
        topWindow.makeKey()
    }

    private func hasPresentedViewController(in windowScene: UIWindowScene) -> Bool {
        windowScene.windows.contains { window in
            !window.isHidden && window.rootViewController?.presentedViewController != nil
        }
    }
}
