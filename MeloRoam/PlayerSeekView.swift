import SwiftUI
import MeloRoamCore

struct PlayerSeekView: View {
    @Binding var previewTime: Double?
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var player: PlayerStore
    @State private var scrub: Double = 0
    @State private var scrubbing = false
    @State private var scrubPlaybackID: UUID?

    var body: some View {
        let playbackID = player.playbackID
        let isScrubbing = scrubbing && scrubPlaybackID == playbackID
        let current = isScrubbing ? scrub : player.elapsed
        let total = player.canSeek ? max(0, player.duration) : 0
        let progress = total > 0 ? min(1, max(0, current / total)) : 0

        VStack(spacing: Theme.Spacing.gutterXS) {
            LinearScrubber(
                progress: progress,
                enabled: total > 0,
                isScrubbing: isScrubbing,
                onScrubChanged: { fraction in
                    guard player.playbackID == playbackID, total > 0 else { return }
                    if !scrubbing {
                        scrubPlaybackID = playbackID
                        scrubbing = true
                    }
                    scrub = fraction * total
                    previewTime = scrub
                },
                onScrubEnded: { fraction in
                    guard player.playbackID == playbackID, total > 0 else { return }
                    let target = fraction * total
                    scrub = target
                    scrubbing = false
                    previewTime = nil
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
            previewTime = nil
            scrubbing = false
            scrub = 0
            scrubPlaybackID = nil
        }
        .onDisappear { previewTime = nil }
    }
}

private struct LinearScrubber: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let progress: Double
    let enabled: Bool
    let isScrubbing: Bool
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let radius: CGFloat = 6
            let width = max(1, geometry.size.width - 2 * radius)
            let fillWidth = width * progress
            let height: CGFloat = isScrubbing ? 6 : 4

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.onSurface.opacity(0.18))
                    .frame(width: width, height: height)
                Capsule()
                    .fill(theme.accent)
                    .frame(width: fillWidth, height: height)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isScrubbing)
            .overlay(alignment: .leading) {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 2 * radius, height: 2 * radius)
                    .shadow(color: theme.accent.opacity(isScrubbing ? 0.4 : 0.2), radius: isScrubbing ? 5 : 2)
                    .scaleEffect(isScrubbing ? 1.45 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isScrubbing)
                    .offset(x: fillWidth - radius)
            }
            .animation(isScrubbing || reduceMotion ? nil : .linear(duration: 0.1), value: progress)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled else { return }
                        onScrubChanged(min(1, max(0, (value.location.x - radius) / width)))
                    }
                    .onEnded { value in
                        guard enabled else { return }
                        onScrubEnded(min(1, max(0, (value.location.x - radius) / width)))
                    }
            )
        }
    }
}
