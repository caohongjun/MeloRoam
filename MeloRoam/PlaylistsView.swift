import SwiftUI
import MeloRoamCore

/// How the Playlists page lists playlists.
enum PlaylistOrder: String, CaseIterable, Identifiable {
    case newest, name
    var id: Self { self }
    var title: String {
        switch self {
        case .newest: L("Recently added")
        case .name: L("A–Z")
        }
    }
}

struct PlaylistsView: View {
    private static let activeCardWidth: CGFloat = 196
    private static let inactiveCardWidth: CGFloat = 148

    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    /// The selected playlist, if the user has chosen one.
    @State private var selectedID: String?
    /// Width of the full-bleed carousel viewport, used to center the active card cleanly.
    @State private var carouselWidth: CGFloat = 0
    @State private var openedPlaylistID: String?
    @State private var renaming: Playlist?
    @State private var deleting: Playlist?
    /// The playlist whose "Add from Library" picker is open.
    @State private var addingSongsTo: Playlist?
    @State private var infoPlaylist: Playlist?
    @State private var importPlaylist: Playlist?
    @State private var actionMenuFrames: [String: CGRect] = [:]
    @State private var emptyImportFrame: CGRect = .zero

    /// Newest first, matching the carousel's left-to-right order.
    private var visiblePlaylists: [Playlist] {
        store.playlists.reversed()
    }

    /// The selected playlist, or the first visible playlist.
    private var displayedPlaylist: Playlist? {
        if let selectedID, let match = visiblePlaylists.first(where: { $0.id == selectedID }) {
            return match
        }
        return visiblePlaylists.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header
                    .padding(.horizontal, Theme.Spacing.pageMargin)

                if store.library != nil && !store.playlistsLocked {
                    PersonalPlaylists()
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                }

                if store.playlistsLocked {
                    ContentUnavailableView {
                        Label("Playlists unavailable", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("Your playlists couldn’t be read. Changes are paused to protect the original file.")
                    } actions: {
                        Button("Try Again") { store.recoverPlaylists(fromBackup: false) }
                        if store.hasPlaylistBackup {
                            Button("Restore Backup") { store.recoverPlaylists(fromBackup: true) }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                } else if store.library == nil {
                    LibraryEmptyState(title: "No playlists yet", symbol: "music.note.list", message: "")
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, 48)
                } else if store.playlists.isEmpty {
                    ContentUnavailableView {
                        Label("No custom playlists yet", systemImage: "music.note.list")
                    } description: {
                        Text("Create a playlist to import music or add songs from your library.")
                    } actions: {
                        Button("Create Playlist", action: createPlaylist)
                            .buttonStyle(.glass)
                            .controlSize(.large)
                    }
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.top, 48)
                } else {
                    filterPills
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                    if let playlist = displayedPlaylist {
                        carouselSection
                        let entries = store.entries(in: playlist)
                        playbackControls(displayedSongs: entries.map(\.song))
                            .padding(.horizontal, Theme.Spacing.pageMargin)
                        tracksSection(playlist, entries: entries)
                            .padding(.horizontal, Theme.Spacing.pageMargin)
                    }
                }
            }
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.section)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .navigationDestination(item: $openedPlaylistID) { playlistID in
            PlaylistDetailView(playlistID: playlistID)
        }
        .sheet(item: $addingSongsTo) { playlist in
            PlaylistSongPicker(playlist: playlist)
        }
        .sheet(item: $infoPlaylist) { playlist in
            CollectionInfoView(
                title: playlist.name, songs: store.songs(in: playlist),
                details: [
                    (L("Created"), playlist.created.formatted(date: .abbreviated, time: .omitted)),
                    (L("Updated"), playlist.modified.formatted(date: .abbreviated, time: .omitted)),
                ],
                playlistID: playlist.id)
        }
        .playlistImportDialog(playlist: $importPlaylist)
        .onChange(of: store.playlists.isEmpty) { _, isEmpty in
            if isEmpty { selectedID = nil }
        }
        .playlistNameAlert(
            "Rename Playlist", item: $renaming, initialName: { $0.name }, confirmTitle: "Save"
        ) { playlist, name in
            store.renamePlaylist(playlist, to: name)
        }
    }

    private var header: some View {
        HStack {
            Text("Playlists")
                .font(Theme.Typography.displayLgMobile)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !store.pro.isPro {
                ProEntryBadge { store.pro.presentPaywall(.manualUpgrade) }
            }
            if store.library != nil {
                PlaylistsMenu()
            }
        }
    }

    private func createPlaylist() {
        store.requestNewPlaylist { playlist in
            selectedID = playlist.id
            openedPlaylistID = playlist.id
        }
    }

    private var filterPills: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            // Stays put while the pills scroll, sitting ahead of the playlists.
            CarbonIconButton(
                systemName: "plus",
                accessibilityLabel: "New playlist",
                size: 36
            ) {
                createPlaylist()
            }
            .frame(height: 36)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    ForEach(store.playlists.reversed()) { playlist in
                        pillButton(
                            title: playlist.name,
                            selected: displayedPlaylist?.id == playlist.id
                        ) {
                            withAnimation(Theme.Motion.surfaceEnter) {
                                selectedID = playlist.id
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func pillButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(Theme.Typography.labelLg)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? theme.inverseOnSurface : theme.onSurfaceVariant)
            .padding(.horizontal, Theme.Spacing.gutterLG)
            .padding(.vertical, Theme.Spacing.gutterSM)
            .background(Capsule().fill(selected ? theme.inverseSurface : theme.surfaceContainer))
            .overlay {
                if !selected {
                    Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var carouselSection: some View {
        let horizontalInset = max(
            Theme.Spacing.pageMargin,
            (carouselWidth - Self.activeCardWidth) / 2
        )
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: Theme.Spacing.gutterMD) {
                    ForEach(visiblePlaylists) { playlist in
                        let songs = store.songs(in: playlist)
                        let isActive = displayedPlaylist?.id == playlist.id
                        carouselCard(
                            playlist: playlist,
                            songCount: songs.count,
                            mosaicIDs: store.playlistCovers(for: playlist, songs: songs),
                            isActive: isActive
                        ) {
                            withAnimation(Theme.Motion.surfaceEnter) {
                                selectedID = playlist.id
                                proxy.scrollTo(playlist.id, anchor: .center)
                            }
                        }
                        .id(playlist.id)
                    }
                }
                .frame(minHeight: 248)
                .padding(.vertical, Theme.Spacing.gutterXS)
            }
            .contentMargins(.horizontal, horizontalInset, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { carouselWidth = $0 }
            .onAppear {
                if let id = displayedPlaylist?.id {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
            .onChange(of: carouselWidth) { oldWidth, newWidth in
                guard oldWidth == 0, newWidth > 0, let id = displayedPlaylist?.id else { return }
                proxy.scrollTo(id, anchor: .center)
            }
            .onChange(of: displayedPlaylist?.id) { _, newID in
                guard let newID else { return }
                withAnimation(Theme.Motion.surfaceEnter) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }

    private func carouselCard(
        playlist: Playlist,
        songCount: Int,
        mosaicIDs: [String],
        isActive: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
        let cardPadding = isActive ? Theme.Spacing.gutterMD : Theme.Spacing.gutterSM
        let cardWidth = isActive ? Self.activeCardWidth : Self.inactiveCardWidth
        let coverSide = cardWidth - cardPadding * 2
        // A tap gesture on the card itself rather than a Button: inside a horizontal scroll view a
        // button's own recogniser is the thing that kept losing taps to the scroll view, and a
        // neighbour's menu swallowed them. The card's whole rectangle answers the tap, transparent
        // placeholder cover included.
        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            Group {
                if mosaicIDs.isEmpty {
                    PlaylistPlaceholderArt(seed: playlist.id)
                } else {
                    ArtworkMosaic(ids: mosaicIDs, tileSize: 256)
                }
            }
            .frame(width: coverSide, height: coverSide)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))

            HStack(alignment: .center, spacing: Theme.Spacing.gutterXS) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                    Text(countedSongs(songCount))
                        .font(Theme.Typography.labelSm)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    Button("Playlist Info", systemImage: "info.circle") { infoPlaylist = playlist }
                    Button("Import from Library", systemImage: "plus") { addingSongsTo = playlist }
                    Button("Import Local Music", systemImage: "square.and.arrow.down") {
                        store.playlistImportAnchor = actionMenuFrames[playlist.id] ?? .zero
                        importPlaylist = playlist
                    }
                    Button("Rename", systemImage: "pencil") { renaming = playlist }
                    Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                        deleting = playlist
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .rotationEffect(.degrees(90))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 28, height: 32)
                        .contentShape(Rectangle())
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { frame in
                            actionMenuFrames[playlist.id] = frame
                        }
                }
                .accessibilityLabel("Playlist actions")
                .confirmationDialog(
                    "Delete “\(playlist.name)”?",
                    isPresented: Binding(
                        get: { deleting?.id == playlist.id },
                        set: { if !$0 && deleting?.id == playlist.id { deleting = nil } }
                    ),
                    titleVisibility: .visible
                ) {
                    Button("Delete Playlist", role: .destructive) { store.deletePlaylist(playlist) }
                } message: {
                    Text("The songs stay in your library.")
                }
            }
        }
        .padding(cardPadding)
        .frame(width: cardWidth)
        .background(shape.fill(isActive ? theme.surfaceContainerHigh : theme.surfaceContainer))
        .overlay {
            shape.strokeBorder(isActive ? theme.accent : theme.outlineVariant, lineWidth: isActive ? 1.5 : 1)
        }
        .opacity(isActive ? 1 : 0.82)
        .contentShape(shape)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var displayedSource: PlaybackSource? {
        displayedPlaylist.map { .playlist($0.id) }
    }

    private func playbackControls(displayedSongs: [Song]) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                if !displayedSongs.isEmpty {
                    store.player.playList(displayedSongs, source: displayedSource)
                }
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Play")
                        .font(Theme.Typography.labelLg)
                }
                .foregroundStyle(theme.inverseOnSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(theme.inverseSurface))
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play")

            Button {
                store.player.cyclePlayMode(over: displayedSongs, source: displayedSource)
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: currentPlayMode.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text(currentPlayMode.localizedName)
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(theme.surfaceContainer))
                .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play mode")
            .accessibilityValue(currentPlayMode.localizedName)
            .accessibilityHint("Tap to cycle, touch and hold to choose")
            .playModeMenu(currentPlayMode) {
                store.player.setPlayMode($0, over: displayedSongs, source: displayedSource)
            }
        }
        .disabled(displayedSongs.isEmpty)
        .opacity(displayedSongs.isEmpty ? 0.5 : 1)
    }

    private func tracksSection(_ playlist: Playlist, entries: [PlaylistEntry]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack(spacing: Theme.Spacing.gutterSM) {
                Spacer(minLength: Theme.Spacing.gutterSM)
                NavigationLink {
                    PlaylistDetailView(playlistID: playlist.id)
                } label: {
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(Theme.Typography.labelMd)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }

            if entries.isEmpty {
                CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
                    VStack(spacing: Theme.Spacing.gutterMD) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 28))
                            .foregroundStyle(theme.onSurfaceVariant)
                        Text("This playlist is empty")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                        Text(
                            store.songs.isEmpty
                                ? L("Import local audio files from Files to add them to this playlist.")
                                : L("Import local audio files from Files, or import songs from your library.")
                        )
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)

                        VStack(spacing: Theme.Spacing.gutterSM) {
                            Button("Import Local Music", systemImage: "square.and.arrow.down") {
                                store.playlistImportAnchor = emptyImportFrame
                                importPlaylist = playlist
                            }
                            .buttonStyle(.glass)
                            .disabled(store.libraryBusy)
                            .onGeometryChange(for: CGRect.self) { proxy in
                                proxy.frame(in: .global)
                            } action: { frame in
                                emptyImportFrame = frame
                            }

                            if !store.songs.isEmpty {
                                Button("Import from Library", systemImage: "plus") {
                                    addingSongsTo = playlist
                                }
                                .buttonStyle(.glass)
                            }
                        }
                        .controlSize(.large)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                PlaylistTrackList(playlist: playlist, entries: entries)
                    .id(playlist.id)
            }
        }
    }

    private var currentPlayMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }
}

struct PlaylistRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let playlist: Playlist
    var body: some View {
        let songs = store.songs(in: playlist)
        HStack(spacing: 12) {
            ArtworkMosaic(ids: store.playlistCovers(for: playlist, songs: songs), tileSize: 192).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                Text(countedSongs(songs.count)).font(.caption).foregroundStyle(theme.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: Naming prompts

extension View {
    /// Asks for a playlist name while `item` is set; the field starts with `initialName(item)`.
    func playlistNameAlert<Item>(
        _ title: LocalizedStringKey, item: Binding<Item?>, initialName: @escaping (Item) -> String,
        confirmTitle: LocalizedStringKey,
        action: @escaping (Item, String) -> Void
    ) -> some View {
        modifier(
            PlaylistNameAlert(
                title: title, item: item, initialName: initialName, confirmTitle: confirmTitle, action: action))
    }
}

private struct PlaylistNameAlert<Item>: ViewModifier {
    let title: LocalizedStringKey
    @Binding var item: Item?
    let initialName: (Item) -> String
    let confirmTitle: LocalizedStringKey
    let action: (Item, String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(
                title,
                isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } }),
                presenting: item
            ) { presentedItem in
                TextField("Playlist name", text: $name)
                Button("Cancel", role: .cancel) { item = nil }
                Button(confirmTitle) {
                    action(presentedItem, name)
                    item = nil
                }
            }
            .onChange(of: item != nil, initial: true) { _, isSet in
                if isSet, let item { name = initialName(item) }
            }
    }
}
