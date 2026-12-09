import SwiftUI

/// Renders the Pro Vinyl player platter using the high-craft grooved vinyl asset with a transparent
/// center cutout so the track's circular cover art sits cleanly behind the ember ring, MELOROAM
/// branding, and brushed metal center spindle.
/// Rotation runs only while playing, expanded, active in foreground, and Reduce Motion is off;
/// pausing preserves the exact current rotation angle without snapping back.
struct VinylArtworkView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let coverArt: String?
    let isPlaying: Bool
    let isExpanded: Bool
    let diameter: CGFloat

    @State private var spinClock = VinylSpinClock()
    @State private var isAppActive = UIApplication.shared.applicationState == .active

    private var shouldSpin: Bool {
        isPlaying && isExpanded && isAppActive && !reduceMotion
    }

    var body: some View {
        let platterDiameter = max(80, diameter)
        // Matches the 624x624 VinylDiscPlatter asset cutout (r=98) while tucking cleanly under the orange ring (r=99..106).
        let labelCutoutDiameter = platterDiameter * (204.0 / 624.0)

        TimelineView(.animation(paused: !shouldSpin)) { context in
            let angle = spinClock.angle(at: context.date, spinning: shouldSpin)
            ZStack {
                ArtworkView(
                    id: coverArt, size: 800, cornerRadius: labelCutoutDiameter / 2, bordered: false
                )
                .frame(width: labelCutoutDiameter, height: labelCutoutDiameter)
                .clipShape(Circle())

                // Subtle top scrim behind the transparent cutout keeps MELOROAM legible on bright album art.
                Circle()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(hex: 0x0D0D0D).opacity(0.55), location: 0.0),
                                .init(color: Color(hex: 0x0D0D0D).opacity(0.18), location: 0.30),
                                .init(color: .clear, location: 0.52),
                            ],
                            startPoint: .top,
                            endPoint: .bottom)
                    )
                    .frame(width: labelCutoutDiameter, height: labelCutoutDiameter)

                Image("VinylDiscPlatter")
                    .resizable()
                    .scaledToFit()
                    .frame(width: platterDiameter, height: platterDiameter)
            }
            .frame(width: platterDiameter, height: platterDiameter)
            .rotationEffect(.degrees(angle))
        }
        .frame(width: platterDiameter, height: platterDiameter)
        .shadow(color: .black.opacity(0.45), radius: max(10, platterDiameter * 0.06), y: max(5, platterDiameter * 0.035))
        .onChange(of: shouldSpin) { _, spinning in
            if !spinning { spinClock.pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            isAppActive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            isAppActive = false
        }
        .accessibilityHidden(true)
    }
}

private final class VinylSpinClock {
    private var degrees: Double = 0
    private var lastDate: Date?
    private let degreesPerSecond: Double = 28

    func angle(at date: Date, spinning: Bool) -> Double {
        guard spinning else {
            lastDate = nil
            return degrees
        }
        if let lastDate {
            let delta = min(0.1, max(0, date.timeIntervalSince(lastDate)))
            degrees = (degrees + delta * degreesPerSecond).truncatingRemainder(dividingBy: 360)
        }
        lastDate = date
        return degrees
    }

    func pause() {
        lastDate = nil
    }
}
