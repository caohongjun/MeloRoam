import SwiftUI
import MeloRoamCore

struct PlayerSeekView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var player: PlayerStore
    @State private var scrub: Double = 0
    @State private var scrubbing = false
    @State private var scrubPlaybackID: UUID?

    private static let barHeights: [CGFloat] = [
        0.34, 0.66, 0.84, 0.50, 0.84, 1.00, 0.50, 0.66, 1.00, 0.66,
        0.84, 0.34, 0.66, 1.00, 0.50, 0.84, 0.66, 0.50, 0.84, 1.00,
        0.50, 0.66, 0.50, 0.84, 0.66, 0.34, 0.50, 0.34,
    ]

    var body: some View {
        let playbackID = player.playbackID
        let isScrubbing = scrubbing && scrubPlaybackID == playbackID
        let current = isScrubbing ? scrub : player.elapsed
        let total = player.canSeek ? max(0, player.duration) : 0
        let progress = total > 0 ? min(1, max(0, current / total)) : 0

        VStack(spacing: Theme.Spacing.gutterXS) {
            WaveformScrubber(
                progress: progress,
                enabled: total > 0,
                bars: Self.barHeights,
                activeColor: theme.accent,
                inactiveColor: theme.surfaceContainerHighest,
                onScrubChanged: { fraction in
                    guard player.playbackID == playbackID, total > 0 else { return }
                    if !scrubbing {
                        scrubPlaybackID = playbackID
                        scrubbing = true
                    }
                    scrub = fraction * total
                },
                onScrubEnded: { fraction in
                    guard player.playbackID == playbackID, total > 0 else { return }
                    let target = fraction * total
                    scrub = target
                    scrubbing = false
                    scrubPlaybackID = nil
                    player.seek(target)
                }
            )
            .id(playbackID)
            .frame(height: 28)
            .accessibilityIdentifier("player.seek")
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(TimeLabel.clock(current)) of \(TimeLabel.clock(player.duration))")
            .accessibilityAdjustableAction { direction in
                guard total > 0 else { return }
                let delta: Double = direction == .increment ? 10 : -10
                player.seek(min(total, max(0, player.elapsed + delta)))
            }

            HStack {
                Text(TimeLabel.clock(current))
                Spacer()
                Text(TimeLabel.clock(player.duration))
            }
            .font(Theme.Typography.monoMd)
            .monospacedDigit()
            .foregroundStyle(theme.onSurfaceVariant)
        }
        .onChange(of: player.playbackID) { _, _ in
            scrubbing = false
            scrub = 0
            scrubPlaybackID = nil
        }
    }
}

private struct WaveformScrubber: View {
    let progress: Double
    let enabled: Bool
    let bars: [CGFloat]
    let activeColor: Color
    let inactiveColor: Color
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let count = bars.count
            HStack(spacing: 4) {
                ForEach(0..<count, id: \.self) { index in
                    let threshold = Double(index) / Double(max(1, count))
                    let filled = threshold < progress
                    Capsule()
                        .fill(filled ? activeColor : inactiveColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(6, geometry.size.height * bars[index]))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled else { return }
                        let fraction = min(1, max(0, value.location.x / width))
                        onScrubChanged(fraction)
                    }
                    .onEnded { value in
                        guard enabled else { return }
                        let fraction = min(1, max(0, value.location.x / width))
                        onScrubEnded(fraction)
                    }
            )
        }
    }
}
