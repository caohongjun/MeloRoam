import Foundation
import StoreKit
import UIKit
import MeloRoamCore

/// Requests the native iOS App Store review prompt after eligible user actions:
/// a finished import batch, first adding songs to a new playlist, or the first natural track completion
/// of the current marketing version. Requests share one 30-day cooldown and wait for a clean
/// foreground gap when the trigger fires under a modal.
@MainActor
final class ReviewPromptCoordinator {
    enum TriggerSource: String {
        case importBatch = "import_batch"
        case playlistAdd = "playlist_add"
        case naturalCompletion = "natural_completion"
    }

    private static let lastRequestedAtKey = "reviewPromptLastRequestedAt"
    private static let lastRequestedVersionKey = "reviewPromptLastRequestedVersion"
    private static let lastRequestedSourceKey = "reviewPromptLastRequestedSource"
    private static let naturalCompletionVersionKey = "reviewPromptNaturalCompletionVersion"

    private struct PendingTrigger {
        let source: TriggerSource
        let createdAt: Date
    }

    private let defaults: UserDefaults
    private let policy: ReviewPromptPolicy
    private let currentVersion: String
    private var pending: PendingTrigger?

    init(
        defaults: UserDefaults = .standard,
        policy: ReviewPromptPolicy = ReviewPromptPolicy(),
        currentVersion: String = ReviewPromptCoordinator.bundleMarketingVersion()
    ) {
        self.defaults = defaults
        self.policy = policy
        self.currentVersion = currentVersion
    }

    var hasPendingTrigger: Bool { pending != nil }

    /// The natural track completion fallback is eligible once per marketing version.
    func noteNaturalTrackCompletion(now: Date = Date()) {
        let lastTriggeredVersion = defaults.string(forKey: Self.naturalCompletionVersionKey)
        guard
            policy.shouldUseNaturalCompletionFallback(
                lastTriggeredVersion: lastTriggeredVersion,
                currentVersion: currentVersion
            )
        else {
            return
        }
        noteTrigger(.naturalCompletion, now: now)
    }

    /// Records an eligible user action. A valid earlier pending trigger keeps its original source
    /// so one operation is only judged once.
    func noteTrigger(_ source: TriggerSource, now: Date = Date()) {
        // A trigger created while the app is in the background belongs to no foreground session.
        guard UIApplication.shared.applicationState != .background else { return }
        if let pending {
            guard policy.isPendingExpired(triggeredAt: pending.createdAt, now: now) else { return }
        }
        pending = PendingTrigger(source: source, createdAt: now)
    }

    /// Attempts to present the review prompt for the pending trigger.
    /// Returns `true` while the trigger remains deferred for a later foreground gap.
    @discardableResult
    func evaluate(hasAppModal: Bool, now: Date = Date()) -> Bool {
        guard let pending else { return false }
        guard !policy.isPendingExpired(triggeredAt: pending.createdAt, now: now) else {
            self.pending = nil
            return false
        }
        let lastRequestedAt = persistedLastRequestedAt()
        guard policy.isCooldownClear(lastRequestedAt: lastRequestedAt, now: now) else {
            self.pending = nil
            return false
        }
        guard let windowScene = activeForegroundWindowScene() else { return true }
        let hasPresentedModal = hasAppModal || hasPresentedViewController(in: windowScene)
        guard
            policy.shouldRequestReview(
                lastRequestedAt: lastRequestedAt,
                now: now,
                isForeground: true,
                hasPresentedModal: hasPresentedModal
            )
        else {
            return true
        }

        self.pending = nil
        defaults.set(now.timeIntervalSince1970, forKey: Self.lastRequestedAtKey)
        defaults.set(currentVersion, forKey: Self.lastRequestedVersionKey)
        defaults.set(pending.source.rawValue, forKey: Self.lastRequestedSourceKey)
        // The player sits in a higher window that is not key, so the system sheet would otherwise
        // attach to the window underneath it.
        makeTopWindowKey(in: windowScene)
        StoreKit.AppStore.requestReview(in: windowScene)
        if pending.source == .naturalCompletion {
            defaults.set(currentVersion, forKey: Self.naturalCompletionVersionKey)
        }
        return false
    }

    /// Drops a deferred trigger when the app leaves the foreground session.
    func discardPending() {
        pending = nil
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

    private nonisolated static func bundleMarketingVersion() -> String {
        let version =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? ""
        return version.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
