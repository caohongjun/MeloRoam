import SwiftUI
import MeloRoamCore

struct MiniPlayer: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @State private var spinClock = VinylSpinClock()
    @State private var isAppActive = UIApplication.shared.applicationState == .active
    private var player: PlayerStore { store.player }

    private var shouldSpinCover: Bool {
        interface.current?.coverArt != nil && interface.isPlaying && !interface.buffering
            && !interface.expanded && isAppActive && !reduceMotion
    }

    var body: some View {
        if let song = interface.current {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Button {
                    player.expanded = true
                } label: {
                    HStack(spacing: Theme.Spacing.gutterMD) {
                        TimelineView(.animation(paused: !shouldSpinCover)) { context in
                            let angle = spinClock.angle(at: context.date, spinning: shouldSpinCover)
                            ArtworkView(
                                id: song.coverArt, size: 128, cornerRadius: 20,
                                waveformMeter: interface.artworkMeter(for: song),
                                presentation: .miniPlayer, imageRotation: .degrees(angle)
                            )
                            .frame(width: 40, height: 40)
                        }
                        .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title)
                                .font(Theme.Typography.labelLg)
                                .foregroundStyle(theme.onSurface)
                                .lineLimit(1)
                            Text(subtitle(for: song))
                                .font(Theme.Typography.labelSm)
                                .foregroundStyle(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    L("Now playing: \(song.title) by \(song.artistName). Open player"))

                HStack(spacing: Theme.Spacing.gutterSM) {
                    Button {
                        player.toggle()
                    } label: {
                        Group {
                            if interface.buffering {
                                ProgressView()
                                    .tint(theme.accent)
                            } else {
                                Image(systemName: interface.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.inverseSurface))
                        .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        interface.isPlaying || interface.buffering
                            ? L("Pause") : L("Play"))

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.onSurface)
                            .frame(width: 32, height: 32)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next track")
                }
            }
            .padding(.horizontal, Theme.Spacing.gutterMD)
            .padding(.vertical, Theme.Spacing.gutterSM)
            // Clear glass, so the page scrolling underneath is blurred rather than tinted.
            .glassEffect(.regular, in: Capsule())
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
            .onChange(of: shouldSpinCover) { _, spinning in
                if !spinning { spinClock.pause() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                isAppActive = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                isAppActive = false
            }
        }
    }

    private func subtitle(for song: Song) -> String {
        if interface.error != nil {
            return L("Playback needs attention")
        }
        if let suffix = song.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            return "\(song.artistName) · \(suffix.uppercased())"
        }
        return song.artistName
    }
}
