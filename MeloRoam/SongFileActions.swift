import SwiftUI
import MeloRoamCore

struct SongFileActions: View {
    @Environment(AppStore.self) private var store
    let song: Song
    var body: some View {
        NavigationLink {
            TrackInfoView(song: song)
        } label: {
            Label("Track Info", systemImage: "info.circle")
        }
        Button("Remove from MeloRoam", systemImage: "trash", role: .destructive) { store.songRemovalRequest = song }
    }
}

extension View {
    /// Presents song sharing, playlist naming and removal. Menus can't present them, so attach
    /// this once per presentation layer, with `isActive: false` while another layer is on screen.
    func songPrompts(isActive: Bool = true) -> some View {
        modifier(SongPrompts(isActive: isActive))
    }
}

private struct SongPrompts: ViewModifier {
    @Environment(AppStore.self) private var store
    let isActive: Bool

    func body(content: Content) -> some View {
        @Bindable var store = store
        let removing = isActive ? store.songRemovalRequest : nil
        content
            .overlay(alignment: .top) {
                if isActive, let feedback = store.playlistFeedback {
                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Image(systemName: feedback.removed == nil ? "music.note.list" : "minus.circle")
                        Text(feedback.message)
                            .lineLimit(2)
                        if feedback.removed != nil {
                            Button("Undo") { store.undoPlaylistRemoval(feedback.id) }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                        }
                    }
                    .font(Theme.Typography.labelLg)
                    .padding(.horizontal, Theme.Spacing.gutterLG)
                    .frame(minHeight: 48)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.top, 8)
                    .allowsHitTesting(feedback.removed != nil)
                    .id(feedback.id)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(Theme.Motion.stateChange, value: store.playlistFeedback?.id)
            .sheet(item: isActive ? $store.songShareRequest : .constant(nil)) { song in
                SongShareSheet(song: song)
            }
            .playlistNameAlert(
                "New Playlist", item: isActive ? $store.newPlaylistRequest : .constant(nil),
                initialName: { _ in "" }, confirmTitle: "Create"
            ) { request, name in
                if let playlist = store.createPlaylist(name: name, songs: request.songs) {
                    request.onCreated?(playlist)
                }
            }
            .confirmationDialog(
                "Remove “\(removing?.title ?? "")” from MeloRoam?",
                isPresented: Binding(
                    get: { removing != nil }, set: { if !$0 { store.songRemovalRequest = nil } }),
                titleVisibility: .visible, presenting: removing
            ) { song in
                Button("Remove from MeloRoam", role: .destructive) { store.removeSong(song) }
            } message: { song in
                Text(store.removalMessage(for: song))
            }
    }
}
