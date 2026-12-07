import SwiftUI

/// Renders the Pro Vinyl player platter with subtle concentric grooves and a circular center label.
/// Rotation runs only while playing, expanded, active in foreground, and Reduce Motion is off;
/// pausing preserves the exact current rotation angle without snapping back.
struct VinylArtworkView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let coverArt: String?
    let isPlaying: Bool
    let isExpanded: Bool
    let diameter: CGFloat

    @State private var spinClock = VinylSpinClock()

    private var shouldSpin: Bool {
        isPlaying && isExpanded && scenePhase == .active && !reduceMotion
    }

    var body: some View {
        let platterDiameter = max(80, diameter)
        let labelDiameter = platterDiameter * 0.46
        TimelineView(.animation(paused: !shouldSpin)) { context in
            let angle = spinClock.angle(at: context.date, spinning: shouldSpin)
            ZStack {
                vinylPlatter(platterDiameter: platterDiameter)
                ArtworkView(
                    id: coverArt, size: 800, cornerRadius: labelDiameter / 2, bordered: false
                )
                .frame(width: labelDiameter, height: labelDiameter)
                .clipShape(Circle())
                .overlay {
                    Circle()
                        .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                }
                centerSpindle(platterDiameter: platterDiameter)
            }
            .frame(width: platterDiameter, height: platterDiameter)
            .rotationEffect(.degrees(angle))
        }
        .overlay {
            // Subtle static top-left specular sheen keeps light natural while the disc rotates underneath.
            Circle()
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(0.11), .clear, .clear, .white.opacity(0.04)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .allowsHitTesting(false)
        }
        .frame(width: platterDiameter, height: platterDiameter)
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .onChange(of: shouldSpin) { _, spinning in
            if !spinning { spinClock.pause() }
        }
        .accessibilityHidden(true)
    }

    private func vinylPlatter(platterDiameter: CGFloat) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2
            let outerCircle = Path(ellipseIn: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            context.fill(
                outerCircle,
                with: .radialGradient(
                    Gradient(colors: [
                        Color(white: 0.14), Color(white: 0.06), Color(white: 0.10), Color(white: 0.05),
                    ]),
                    center: center, startRadius: radius * 0.2, endRadius: radius))

            // Fine concentric vinyl grooves between label edge and rim.
            let startFraction: CGFloat = 0.50
            let endFraction: CGFloat = 0.94
            let steps = 16
            for step in 0...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let r = radius * (startFraction + (endFraction - startFraction) * t)
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                let opacity = step.isMultiple(of: 3) ? 0.09 : 0.045
                context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(opacity)), lineWidth: 0.75)
            }

            let rim = Path(ellipseIn: CGRect(x: 0.75, y: 0.75, width: size.width - 1.5, height: size.height - 1.5))
            context.stroke(rim, with: .color(.white.opacity(0.16)), lineWidth: 1.5)
        }
        .frame(width: platterDiameter, height: platterDiameter)
    }

    private func centerSpindle(platterDiameter: CGFloat) -> some View {
        let holeSize = max(10, platterDiameter * 0.058)
        return ZStack {
            Circle()
                .fill(.black.opacity(0.65))
                .frame(width: holeSize * 1.45, height: holeSize * 1.45)
            Circle()
                .fill(Color(white: 0.12))
                .frame(width: holeSize, height: holeSize)
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                }
        }
    }
}

private final class VinylSpinClock {
    private var degrees: Double = 0
    private var lastDate: Date?
    private let degreesPerSecond: Double = 22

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
