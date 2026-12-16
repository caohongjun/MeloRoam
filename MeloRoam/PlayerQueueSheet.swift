import SwiftUI
import MeloRoamCore

struct PlayerQueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    var body: some View {
        let queueTheme = store.appearance.theme.library(for: store.effectiveColorTheme)
        NavigationStack {
            PlayerQueueView(onSelect: { dismiss() })
                .background(AppBackground())
                .scrollContentBackground(.hidden)
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: 20).accessibilityHidden(true)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .navigationTitle("Tracks").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                }
        }
        .environment(\.appTheme, queueTheme)
        .tint(queueTheme.accent)
        .songPrompts()
    }
}

private struct PlayerQueueView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    let onSelect: () -> Void

    var body: some View {
        let queue = interface.queue
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(countedSongs(queue.songs.count))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(theme.secondary)
                    Spacer()
                }
                .padding(.bottom, 8)

                if queue.songs.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "music.note.list").font(.title2)
                            .foregroundStyle(theme.secondary).padding(.bottom, 4)
                        Text("No songs in this list").font(.headline)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 32).accessibilityElement(children: .combine)
                } else {
                    ForEach(Array(queue.songs.enumerated()), id: \.offset) { index, song in
                        let isCurrent = index == queue.index
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Button {
                                    player.select(index)
                                    onSelect()
                                } label: {
                                    HStack(spacing: 10) {
                                        ArtworkView(id: song.coverArt, size: 192).frame(width: 52, height: 52)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(song.title)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(isCurrent ? theme.accent : .primary)
                                                .lineLimit(1)
                                            Text(song.artistName)
                                                .font(.caption)
                                                .foregroundStyle(theme.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        if isCurrent {
                                            PlayingIndicator()
                                        }
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                                SongMenu(song: song)
                            }
                            Divider().overlay(theme.border)
                        }
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        }.scrollIndicators(.never).scrollEdgeEffectStyle(.soft, for: .all)
    }
}
