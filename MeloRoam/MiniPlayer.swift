import SwiftUI
import MeloRoamCore

struct MiniPlayer: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }

    var body: some View {
        if let song = interface.current {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Button {
                    player.expanded = true
                } label: {
                    HStack(spacing: Theme.Spacing.gutterMD) {
                        ArtworkView(id: song.coverArt, size: 128, cornerRadius: 20)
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
                    String(localized: "Now playing: \(song.title) by \(song.artistName). Open player"))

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
                            ? String(localized: "Pause") : String(localized: "Play"))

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
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(theme.surfaceContainerHigh.opacity(0.92)))
            }
            .overlay {
                Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1)
            }
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }

    private func subtitle(for song: Song) -> String {
        if interface.error != nil {
            return String(localized: "Playback needs attention")
        }
        if let suffix = song.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            return "\(song.artistName) · \(suffix.uppercased())"
        }
        return song.artistName
    }
}
