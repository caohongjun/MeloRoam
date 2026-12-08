import SwiftUI
import MeloRoamCore

struct PlayerQueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    var body: some View {
        NavigationStack {
            PlayerQueueView(onSelect: { dismiss() })
                .background(AppBackground())
                .scrollContentBackground(.hidden)
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: 20).accessibilityHidden(true)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .navigationTitle("Queue").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !interface.queue.upcoming.isEmpty {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Clear") { store.player.clearUpNext() }.accessibilityLabel("Clear Up Next")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                }
        }
        .songPrompts()
    }
}

private struct PlayerQueueView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    let onSelect: () -> Void

    private var playMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }

    var body: some View {
        let queue = interface.queue
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(
                        queue.upcoming.isEmpty
                            ? String(localized: "Up next")
                            : String(localized: "\(countedSongs(queue.upcoming.count)) up next")
                    )
                    .font(.caption).foregroundStyle(theme.secondary)
                    Spacer()
                    // The same three-state play mode as everywhere else, so shuffle lives in one place.
                    Button {
                        player.cyclePlayMode(over: queue.songs)
                    } label: {
                        Image(systemName: playMode.symbol).font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(playMode == .sequential ? theme.onSurface : .black)
                            .frame(width: 36, height: 36)
                            .glassEffect(
                                playMode == .sequential ? .regular.interactive() : .regular.tint(.white).interactive(),
                                in: .circle)
                    }
                    .buttonStyle(.plain)
                    .disabled(interface.current == nil)
                    .accessibilityLabel("Play mode")
                    .accessibilityValue(playMode.localizedName)
                    .accessibilityHint("Tap to cycle, touch and hold to choose")
                    .playModeMenu(playMode) { player.setPlayMode($0, over: queue.songs) }
                }
                .padding(.bottom, 8)
                if let song = interface.current {
                    HStack(spacing: 10) {
                        ArtworkView(id: song.coverArt, size: 192).frame(width: 60, height: 60)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(song.title).font(.headline).foregroundStyle(theme.accent).lineLimit(2)
                            Text(song.artistName).font(.caption).foregroundStyle(theme.secondary).lineLimit(1)
                        }
                        Spacer()
                        PlayingIndicator()
                    }.padding(.vertical, 4)
                    Divider().overlay(theme.border).padding(.vertical, 8)
                }
                if queue.upcoming.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "music.note.list").font(.title2)
                            .foregroundStyle(theme.secondary).padding(.bottom, 4)
                        Text("Nothing up next").font(.headline)
                        Text("Choose Play Next or Add to Queue from any song’s menu.")
                            .font(.subheadline).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 32).accessibilityElement(children: .combine)
                } else {
                    // Positions in the queue identify rows, since a song can be queued more than once.
                    ForEach(Array(zip(queue.upcoming.indices, queue.upcoming)), id: \.0) { index, song in
                        VStack(spacing: 0) {
                            SongRow(
                                song: song,
                                removal: SongRemoval(title: String(localized: "Remove from Queue")) {
                                    player.removeFromUpNext(at: index)
                                }
                            ) {
                                player.select(index)
                                onSelect()
                            }
                            Divider().overlay(theme.border)
                        }
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        }.scrollIndicators(.never).scrollEdgeEffectStyle(.soft, for: .all)
    }
}
