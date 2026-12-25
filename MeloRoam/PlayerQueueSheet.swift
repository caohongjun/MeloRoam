import SwiftUI
import UniformTypeIdentifiers
import MeloRoamCore

struct PlayerQueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @State private var confirmingClear = false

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
                .navigationTitle("Queue").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Clear Up Next") { confirmingClear = true }
                            .disabled(interface.queue.upcoming.isEmpty)
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                }
        }
        .confirmationDialog("Clear Up Next", isPresented: $confirmingClear) {
            Button("Clear Up Next", role: .destructive) { store.player.clearUpNext() }
        } message: {
            Text("Only upcoming songs will leave the queue. Your library and playlists won’t change.")
        }
        .environment(\.appTheme, queueTheme)
        .tint(queueTheme.accent)
        .songPrompts()
    }
}

struct PlayerQueueView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    let onSelect: () -> Void
    @State private var positioned = false
    @State private var drag: QueueDrag?
    @State private var dropTarget: Int?
    private struct QueueDrag {
        let id = UUID()
        let generation: UUID
        let index: Int
    }

    var body: some View {
        ScrollViewReader { proxy in
            queueContent(interface.queue)
                .task {
                    await Task.yield()
                    guard !Task.isCancelled, !positioned, interface.current != nil else { return }
                    positioned = true
                    proxy.scrollTo(interface.queue.index, anchor: .center)
                }
        }
    }

    private func queueContent(_ queue: PlaybackQueue) -> some View {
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
                    ForEach(queue.songs.enumerated(), id: \.offset) { index, song in
                        let isCurrent = index == queue.index
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Button {
                                    player.select(index)
                                    onSelect()
                                } label: {
                                    HStack(spacing: 10) {
                                        ArtworkView(
                                            id: song.coverArt, size: 192,
                                            waveformMeter: isCurrent ? interface.artworkMeter(for: song, inPlayer: true) : nil
                                        )
                                        .frame(width: 52, height: 52)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(song.title)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(isCurrent ? theme.accent : .primary)
                                                .lineLimit(1)
                                            SongMetadataLine(song: song)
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
                                if index > queue.index {
                                    Image(systemName: "line.3.horizontal")
                                        .foregroundStyle(theme.secondary)
                                        .frame(width: 32, height: 44)
                                        .contentShape(Rectangle())
                                        .onDrag {
                                            let session = QueueDrag(generation: player.queueGeneration, index: index)
                                            drag = session
                                            let provider = PlaylistDragProvider(
                                                object: session.id.uuidString as NSString)
                                            provider.onEnd = {
                                                Task { @MainActor in
                                                    if drag?.id == session.id { drag = nil; dropTarget = nil }
                                                }
                                            }
                                            return provider
                                        }
                                        .accessibilityLabel("Reorder Up Next")
                                        .accessibilityAdjustableAction { direction in
                                            let target = direction == .increment ? index + 1 : index - 1
                                            player.moveUpcoming(
                                                from: index, to: target, generation: player.queueGeneration)
                                        }
                                }
                                SongMenu(
                                    song: song,
                                    removal: index > queue.index
                                        ? SongRemoval(title: L("Remove Only from Queue")) {
                                            player.removeFromUpNext(at: index, songID: song.id)
                                        } : nil,
                                    allowsLibraryRemoval: false)
                            }
                            .padding(.horizontal, 8)
                            .background(
                                isCurrent ? theme.accent.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 12)
                            )
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                            Divider().overlay(theme.border)
                        }
                        .contentShape(Rectangle())
                        .overlay(alignment: .top) {
                            if dropTarget == index { Capsule().fill(theme.accent).frame(height: 3) }
                        }
                        .onDrop(
                            of: [UTType.text],
                            isTargeted: Binding(
                                get: { dropTarget == index },
                                set: { over in
                                    if over, drag != nil, index > interface.queue.index {
                                        dropTarget = index
                                    } else if dropTarget == index {
                                        dropTarget = nil
                                    }
                                })
                        ) { _ in
                            defer { drag = nil; dropTarget = nil }
                            guard let drag, drag.generation == player.queueGeneration,
                                interface.queue.upcoming.indices.contains(index)
                            else { return false }
                            player.moveUpcoming(from: drag.index, to: index, generation: drag.generation)
                            return true
                        }
                        .id(index)
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        }.scrollIndicators(.never).scrollEdgeEffectStyle(.soft, for: .all)
    }
}
