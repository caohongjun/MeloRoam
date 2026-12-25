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

private enum RemovalPrompt {
    case song(Song)
    case folder(FolderRemovalRequest)

    var title: LocalizedStringKey {
        switch self {
        case .song(let song): "Remove “\(song.title)” from MeloRoam?"
        case .folder(let request): "Remove “\(request.name)” from MeloRoam?"
        }
    }
}

private struct SongPrompts: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let isActive: Bool
    @State private var folderRemovalProgress: Progress?

    private var prompt: RemovalPrompt? {
        guard isActive else { return nil }
        if let song = store.songRemovalRequest { return .song(song) }
        if let folder = store.folderRemovalRequest { return .folder(folder) }
        return nil
    }

    func body(content: Content) -> some View {
        @Bindable var store = store
        let prompt = self.prompt
        return content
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
            .overlay {
                if let progress = folderRemovalProgress {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        VStack(spacing: 12) {
                            Text("Removing songs…").font(.headline)
                            ProgressView(progress).progressViewStyle(.linear)
                        }
                        .padding(24)
                        .frame(maxWidth: 300)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                    }
                }
            }
            .animation(Theme.Motion.stateChange, value: store.playlistFeedback?.id)
            .sheet(item: isActive ? $store.songShareRequest : .constant(nil)) { song in
                SongShareSheet(song: song)
            }
            .playlistNameAlert(
                "New Playlist", item: isActive ? $store.newPlaylistRequest : .constant(nil),
                initialName: { $0.suggestedName }, confirmTitle: "Create"
            ) { request, name in
                if let playlist = store.createPlaylist(name: name, songs: request.songs) {
                    request.onCreated?(playlist)
                }
            }
            .overlay {
                AnchoredPopoverAnchor(
                    anchor: store.removalAnchor,
                    isPresented: Binding(
                        get: { prompt != nil },
                        set: { if !$0 { dropRemovalRequests() } })
                ) {
                    if let prompt {
                        removalConfirmation(prompt)
                    }
                }
            }
    }

    private func dropRemovalRequests() {
        store.songRemovalRequest = nil
        store.folderRemovalRequest = nil
    }

    private func removalConfirmation(_ prompt: RemovalPrompt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(prompt.title)
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
            Text(removalMessage(for: prompt))
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("Cancel", role: .cancel) { dropRemovalRequests() }
                    .buttonStyle(CarbonCapsuleButtonStyle(kind: .secondary))
                Button("Remove from MeloRoam", role: .destructive) {
                    let prompt = prompt
                    dropRemovalRequests()
                    switch prompt {
                    case .song(let song): store.removeSong(song)
                    case .folder(let request): startFolderRemoval(request)
                    }
                }
                .buttonStyle(CarbonCapsuleButtonStyle(kind: .destructive))
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(width: 306)
    }

    private func removalMessage(for prompt: RemovalPrompt) -> String {
        switch prompt {
        case .song(let song):
            store.removalMessage(for: song)
        case .folder(let request):
            folderRemovalMessage(request.plan)
        }
    }

    private func folderRemovalMessage(_ plan: LibraryRemoval) -> String {
        var lines = [String]()
        if plan.importedCount > 0 {
            lines.append(L("Permanently delete local copies of \(countedSongs(plan.importedCount)) from MeloRoam."))
        }
        if plan.linkedCount > 0 {
            lines.append(L("Hide \(countedSongs(plan.linkedCount)) from linked folders. Original files stay in place."))
        }
        lines.append(L("Selected songs will also be removed from playlists, Favorites, and the playback queue."))
        return lines.joined(separator: "\n\n")
    }

    private func startFolderRemoval(_ request: FolderRemovalRequest) {
        let progress = Progress(totalUnitCount: Int64(request.plan.tracks.count))
        folderRemovalProgress = progress
        Task {
            defer { folderRemovalProgress = nil }
            do {
                let removed = try await store.removeLibrarySongs(request.plan, progress: progress)
                if removed.count != request.plan.tracks.count {
                    store.notice = L("The library changed. Review the songs and try again.")
                }
            } catch {
                store.notice = L("The library changed. Review the songs and try again.")
            }
        }
    }
}
