import Foundation

/// Decides when a qualifying user action may trigger the system App Store review prompt.
public struct ReviewPromptPolicy: Sendable {
    public static let defaultMinimumInterval: TimeInterval = 30 * 24 * 60 * 60
    public static let defaultNearEndSeekThreshold: Double = 5
    public static let defaultPendingLifetime: TimeInterval = 24 * 60 * 60

    public let minimumInterval: TimeInterval
    public let nearEndSeekThreshold: Double
    public let pendingLifetime: TimeInterval

    public init(
        minimumInterval: TimeInterval = Self.defaultMinimumInterval,
        nearEndSeekThreshold: Double = Self.defaultNearEndSeekThreshold,
        pendingLifetime: TimeInterval = Self.defaultPendingLifetime
    ) {
        self.minimumInterval = minimumInterval
        self.nearEndSeekThreshold = nearEndSeekThreshold
        self.pendingLifetime = pendingLifetime
    }

    /// Returns `true` when the app is in the foreground, no modal is presented, and either no
    /// review has been requested before or at least `minimumInterval` has elapsed since the last request.
    public func shouldRequestReview(
        lastRequestedAt: Date?,
        now: Date = Date(),
        isForeground: Bool,
        hasPresentedModal: Bool
    ) -> Bool {
        guard isForeground, !hasPresentedModal else { return false }
        return isCooldownClear(lastRequestedAt: lastRequestedAt, now: now)
    }

    /// Returns `true` when no previous request exists or the shared cooldown has elapsed.
    public func isCooldownClear(lastRequestedAt: Date?, now: Date = Date()) -> Bool {
        guard let lastRequestedAt else { return true }
        return now.timeIntervalSince(lastRequestedAt) >= minimumInterval
    }

    /// Returns `true` when a deferred trigger waited too long for a suitable foreground gap.
    public func isPendingExpired(triggeredAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(triggeredAt) >= pendingLifetime
    }

    /// The natural-completion fallback may be used once per marketing version.
    public func shouldUseNaturalCompletionFallback(
        lastTriggeredVersion: String?,
        currentVersion: String
    ) -> Bool {
        guard !currentVersion.isEmpty else { return false }
        return lastTriggeredVersion != currentVersion
    }

    /// Returns `true` when a seek target lands close enough to the end of the track that the
    /// subsequent end-of-item event should not count as natural playback completion.
    public func isSeekNearEnd(target: Double, duration: Double) -> Bool {
        guard target.isFinite, duration.isFinite, duration > 0 else { return false }
        return target >= max(0, duration - nearEndSeekThreshold)
    }
}
