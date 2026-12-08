import SwiftUI
import MeloRoamCore

/// How the Playlists page lists playlists.
enum PlaylistOrder: String, CaseIterable, Identifiable {
    case newest, name
    var id: Self { self }
    var title: String {
        switch self {
        case .newest: String(localized: "Recently added")
        case .name: String(localized: "A–Z")
        }
    }
}

struct PlaylistsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    /// The selected playlist, if the user has chosen one.
    @State private var selectedID: String?
    /// The card the carousel centres. Set whenever the selection changes, so the chosen playlist
    /// grows around the middle of the row.
    @State private var carouselAnchor: Playlist.ID?
    @State private var openedPlaylistID: String?
    @State private var renaming: Playlist?
    @State private var deleting: Playlist?
    /// The playlist whose "Add from Library" picker is open.
    @State private var addingSongsTo: Playlist?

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

    private var displayedSongs: [Song] {
        displayedPlaylist.map { store.songs(in: $0) } ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                if store.library == nil {
                    LibraryEmptyState(title: "No playlists yet", symbol: "music.note.list", message: "")
                        .padding(.top, 48)
                } else if store.playlists.isEmpty {
                    ContentUnavailableView {
                        Label("No playlists yet", systemImage: "music.note.list")
                    } description: {
                        Text("Create a playlist to import music or add songs from your library.")
                    } actions: {
                        Button("Create Playlist", action: createPlaylist)
                            .buttonStyle(.glass)
                            .controlSize(.large)
                    }
                    .padding(.top, 48)
                } else {
                    filterPills
                    if let playlist = displayedPlaylist {
                        carouselSection
                        tracksSection(playlist)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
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
        .onChange(of: store.playlists.isEmpty) { _, isEmpty in
            if isEmpty { selectedID = nil }
        }
        .playlistNameAlert(
            "Rename Playlist", item: $renaming, initialName: { $0.name }, confirmTitle: "Save"
        ) { playlist, name in
            store.renamePlaylist(playlist, to: name)
        }
        .confirmationDialog(
            "Delete “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { playlist in
            Button("Delete Playlist", role: .destructive) { store.deletePlaylist(playlist) }
        } message: { _ in
            Text("The songs stay in your library.")
        }
    }

    private var header: some View {
        Text("Playlists")
            .font(Theme.Typography.displayLgMobile)
            .foregroundStyle(theme.onSurface)
            .accessibilityAddTraits(.isHeader)
    }

    private func createPlaylist() {
        store.requestNewPlaylist { playlist in
            selectedID = playlist.id
            carouselAnchor = playlist.id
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
                            withAnimation(Theme.Motion.stateChange) {
                                selectedID = playlist.id
                                carouselAnchor = playlist.id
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
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: Theme.Spacing.gutterMD) {
                ForEach(visiblePlaylists) { playlist in
                    let songs = store.songs(in: playlist)
                    carouselCard(
                        title: playlist.name,
                        songCount: songs.count,
                        mosaicIDs: store.playlistCovers(songs),
                        placeholderSeed: playlist.id,
                        isActive: displayedPlaylist?.id == playlist.id
                    ) {
                        withAnimation(Theme.Motion.stateChange) {
                            selectedID = playlist.id
                            carouselAnchor = playlist.id
                        }
                    }
                    .id(playlist.id)
                }
            }
            .padding(.vertical, Theme.Spacing.gutterXS)
            .scrollTargetLayout()
        }
        // The selected card is brought to the middle through `carouselAnchor`, set wherever the
        // selection changes. Driving the scroll from a binding, rather than scrollTo from onChange,
        // keeps it in one animation with the card growing, so the tap can't land on a stale frame.
        .scrollPosition(id: $carouselAnchor, anchor: .center)
    }

    private func carouselCard(
        title: String,
        songCount: Int,
        mosaicIDs: [String],
        placeholderSeed: String,
        isActive: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
        // A tap gesture on the card itself rather than a Button: inside a horizontal scroll view a
        // button's own recogniser is the thing that kept losing taps to the scroll view, and a
        // neighbour's menu swallowed them. The card's whole rectangle answers the tap, transparent
        // placeholder cover included.
        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            Group {
                if mosaicIDs.isEmpty {
                    PlaylistPlaceholderArt(seed: placeholderSeed)
                } else {
                    ArtworkMosaic(ids: mosaicIDs, tileSize: 256)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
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
        }
        .padding(isActive ? Theme.Spacing.gutterMD : Theme.Spacing.gutterSM)
        .frame(width: isActive ? 192 : 152)
        .background(shape.fill(isActive ? theme.surfaceContainerHigh : theme.surfaceContainer))
        .overlay {
            shape.strokeBorder(isActive ? theme.accent : theme.outlineVariant, lineWidth: 1)
        }
        .contentShape(shape)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func tracksSection(_ playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack(spacing: Theme.Spacing.gutterSM) {
                Text(playlist.name)
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Spacer(minLength: Theme.Spacing.gutterSM)
                // Play and the play-mode button sit on the songs' own row, icons only.
                Button {
                    if !displayedSongs.isEmpty { store.player.play(displayedSongs) }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(theme.inverseSurface))
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(displayedSongs.isEmpty)
                .opacity(displayedSongs.isEmpty ? 0.5 : 1)
                .accessibilityLabel("Play")

                Button {
                    store.player.cyclePlayMode(over: displayedSongs)
                } label: {
                    Image(systemName: currentPlayMode.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(currentPlayMode == .sequential ? theme.accent : theme.inverseOnSurface)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle().fill(
                                currentPlayMode == .sequential ? theme.surfaceContainer : theme.inverseSurface)
                        )
                        .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(displayedSongs.isEmpty)
                .opacity(displayedSongs.isEmpty ? 0.5 : 1)
                .accessibilityLabel("Play mode")
                .accessibilityValue(currentPlayMode.localizedName)
                .accessibilityHint("Tap to cycle, touch and hold to choose")
                .playModeMenu(currentPlayMode) { store.player.setPlayMode($0, over: displayedSongs) }

                NavigationLink {
                    PlaylistDetailView(playlistID: playlist.id)
                } label: {
                    Text("See All")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)

                // The playlist's own actions, since the cards no longer carry a long-press menu.
                Menu {
                    SongCollectionActions(songs: displayedSongs)
                    Section {
                        Button("Rename", systemImage: "pencil") { renaming = playlist }
                        Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                            deleting = playlist
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 34, height: 34)
                        .contentShape(.circle)
                }
                .accessibilityLabel("Playlist actions")
            }

            if displayedSongs.isEmpty {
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
                                ? String(localized: "Import audio files from Files to add them to this playlist.")
                                : String(localized: "Import audio files from Files or add songs from your library.")
                        )
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)

                        VStack(spacing: Theme.Spacing.gutterSM) {
                            Button("Import Music", systemImage: "square.and.arrow.down") {
                                store.requestImportFiles(into: playlist)
                            }
                            .buttonStyle(.glass)
                            .disabled(store.libraryBusy)

                            if !store.songs.isEmpty {
                                Button("Add from Library", systemImage: "plus") {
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
                CarbonGroupedList {
                    // Rows are identified by position: a playlist may hold the same song twice.
                    ForEach(Array(displayedSongs.enumerated()), id: \.offset) { index, song in
                        if index > 0 {
                            Divider().overlay(theme.outlineVariant)
                        }
                        // Same numbered row as the playlist's own page.
                        AlbumTrackRow(song: song, number: index + 1, showArtist: true) {
                            store.player.playRow(displayedSongs, at: index)
                            // Playing a row opens the song's page, like the player's own list.
                            store.player.expanded = true
                        }
                    }
                }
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
            ArtworkMosaic(ids: store.playlistCovers(songs), tileSize: 192).frame(width: 56, height: 56)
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
        _ title: String, item: Binding<Item?>, initialName: @escaping (Item) -> String, confirmTitle: String,
        action: @escaping (Item, String) -> Void
    ) -> some View {
        modifier(
            PlaylistNameAlert(
                title: title, item: item, initialName: initialName, confirmTitle: confirmTitle, action: action))
    }
}

private struct PlaylistNameAlert<Item>: ViewModifier {
    let title: String
    @Binding var item: Item?
    let initialName: (Item) -> String
    let confirmTitle: String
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
