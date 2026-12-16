import Foundation

/// Decides whether a natural track completion is eligible to trigger the system App Store review prompt.
public struct ReviewPromptPolicy: Sendable {
    public static let defaultMinimumInterval: TimeInterval = 30 * 24 * 60 * 60
    public static let defaultNearEndSeekThreshold: Double = 5

    public let minimumInterval: TimeInterval
    public let nearEndSeekThreshold: Double

    public init(
        minimumInterval: TimeInterval = Self.defaultMinimumInterval,
        nearEndSeekThreshold: Double = Self.defaultNearEndSeekThreshold
    ) {
        self.minimumInterval = minimumInterval
        self.nearEndSeekThreshold = nearEndSeekThreshold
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
        guard let lastRequestedAt else { return true }
        return now.timeIntervalSince(lastRequestedAt) >= minimumInterval
    }

    /// Returns `true` when a seek target lands close enough to the end of the track that the
    /// subsequent end-of-item event should not count as natural playback completion.
    public func isSeekNearEnd(target: Double, duration: Double) -> Bool {
        guard target.isFinite, duration.isFinite, duration > 0 else { return false }
        return target >= max(0, duration - nearEndSeekThreshold)
    }
}
