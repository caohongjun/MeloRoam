import Foundation

/// Radii use the artwork's 800-unit coordinate space. The tape moves at a constant
/// linear speed, so wound area changes linearly while the smaller hub turns faster.
public struct CassettePosition: Equatable, Sendable {
    public let supplyRadius: Double
    public let takeUpRadius: Double
    public let supplyDegrees: Double
    public let takeUpDegrees: Double

    public init(elapsed: Double, duration: Double) {
        let seconds = elapsed.isFinite ? max(0, elapsed) : 0
        let length = duration.isFinite ? max(0, duration) : 0
        let time = length > 0 ? min(seconds, length) : seconds
        let progress = length > 0 ? time / length : 0
        let core = 77.0
        let winding = 17_500.0
        let full = sqrt(core * core + winding)
        supplyRadius = sqrt(core * core + winding * (1 - progress))
        takeUpRadius = sqrt(core * core + winding * progress)
        // Integrate angular speed over playback time. Seeking and resuming can
        // reconstruct both angles directly, with no accumulated timer drift.
        supplyDegrees = time * 14_000 / (full + supplyRadius)
        takeUpDegrees = time * 14_000 / (core + takeUpRadius)
    }
}
