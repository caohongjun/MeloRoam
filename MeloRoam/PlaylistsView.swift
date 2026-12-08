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

private enum PlaylistFilter: Hashable {
    case all
    case favorites
    case playlist(String)
}

private enum CarouselSelection: Hashable {
    case queue
    case playlist(String)
}

struct PlaylistsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @State private var filter: PlaylistFilter = .all
    @State private var activeSelection: CarouselSelection = .queue
    @State private var renaming: Playlist?
    @State private var deleting: Playlist?

    private var filteredPlaylists: [Playlist] {
        let base = Array(store.playlists.reversed())
        switch filter {
        case .all:
            return base
        case .favorites:
            return base.filter { store.isFavorite($0.id, as: .playlist) }
        case .playlist(let id):
            return base.filter { $0.id == id }
        }
    }

    private var selectedPlaylist: Playlist? {
        if case .playlist(let id) = activeSelection {
            return store.playlist(id)
        }
        return nil
    }

    private var displayedSongs: [Song] {
        if let playlist = selectedPlaylist {
            return store.songs(in: playlist)
        }
        return interface.queue.songs
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                if store.library == nil {
                    LibraryEmptyState(title: "No playlists yet", symbol: "music.note.list", message: "")
                        .padding(.top, 48)
                } else {
                    filterPills
                    if store.songs.isEmpty {
                        importGuideSection
                    } else {
                        carouselSection
                    }
                    tracksSection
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
        .onChange(of: filter) { _, newFilter in
            switch newFilter {
            case .playlist(let id):
                activeSelection = .playlist(id)
            case .favorites:
                if let first = filteredPlaylists.first {
                    activeSelection = .playlist(first.id)
                }
            case .all:
                if case .playlist(let id) = activeSelection, store.playlist(id) == nil {
                    activeSelection = .queue
                }
            }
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
        HStack(spacing: Theme.Spacing.gutterMD) {
            Text("Playlist")
                .font(Theme.Typography.displayLgMobile)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            CarbonIconButton(
                systemName: "plus",
                accessibilityLabel: "New playlist",
                size: 44
            ) {
                store.requestNewPlaylist()
            }
        }
    }

    private var filterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.gutterSM) {
                pillButton(
                    title: String(localized: "All"),
                    systemImage: nil,
                    selected: filter == .all
                ) {
                    withAnimation(Theme.Motion.stateChange) { filter = .all }
                }

                pillButton(
                    title: String(localized: "Favorites"),
                    systemImage: "heart.fill",
                    selected: filter == .favorites
                ) {
                    withAnimation(Theme.Motion.stateChange) { filter = .favorites }
                }

                ForEach(store.playlists.reversed()) { playlist in
                    pillButton(
                        title: playlist.name,
                        systemImage: nil,
                        selected: filter == .playlist(playlist.id)
                    ) {
                        withAnimation(Theme.Motion.stateChange) {
                            filter = .playlist(playlist.id)
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func pillButton(
        title: String, systemImage: String?, selected: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? theme.inverseOnSurface : theme.accent)
                }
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

    private var importGuideSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            Text("Get Started")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)

            CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    HStack(alignment: .top) {
                        ZStack {
                            Circle()
                                .fill(theme.accent.opacity(0.16))
                                .frame(width: 48, height: 48)
                            Image(systemName: "plus.rectangle.on.rectangle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.onSurfaceVariant)
                    }

                    VStack(alignment: .leading, spacing: Theme.Spacing.gutterXS) {
                        Text("Import Your Music")
                            .font(Theme.Typography.titleLg)
                            .foregroundStyle(theme.onSurface)
                        Text("Add local audio files or link a music folder to start building playlists.")
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        store.requestImportFiles()
                    } label: {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            if store.importing {
                                ProgressView()
                                    .tint(theme.inverseOnSurface)
                                Text("Importing…")
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Import Music")
                            }
                        }
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.inverseOnSurface)
                        .padding(.horizontal, Theme.Spacing.gutterXL)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(theme.inverseSurface))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.importing || store.refreshingLibrary || store.refreshingMetadata)
                    .padding(.top, Theme.Spacing.gutterXS)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
            .onTapGesture {
                guard !(store.importing || store.refreshingLibrary || store.refreshingMetadata) else { return }
                store.requestImportFiles()
            }
        }
    }

    private var carouselSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack {
                Text("Now & Groups")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Spacer()
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Button {
                        if !displayedSongs.isEmpty {
                            store.player.play(displayedSongs)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Play")
                                .font(Theme.Typography.labelMd)
                        }
                        .foregroundStyle(theme.inverseOnSurface)
                        .padding(.horizontal, Theme.Spacing.gutterMD)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(theme.inverseSurface))
                    }
                    .buttonStyle(.plain)
                    .disabled(displayedSongs.isEmpty)
                    .opacity(displayedSongs.isEmpty ? 0.5 : 1)

                    Button {
                        if !displayedSongs.isEmpty {
                            store.player.shuffle(displayedSongs)
                        }
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(theme.surfaceContainer))
                            .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(displayedSongs.isEmpty)
                    .opacity(displayedSongs.isEmpty ? 0.5 : 1)
                    .accessibilityLabel("Shuffle")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    if filter == .all {
                        carouselCard(
                            title: String(localized: "Queue"),
                            songCount: interface.queue.songs.count,
                            coverID: interface.current?.coverArt ?? interface.queue.songs.first?.coverArt,
                            mosaicIDs: nil,
                            isActive: activeSelection == .queue,
                            favoriteState: nil,
                            onTap: {
                                withAnimation(Theme.Motion.stateChange) { activeSelection = .queue }
                            },
                            onFavorite: nil
                        )
                    }

                    ForEach(filteredPlaylists) { playlist in
                        let songs = store.songs(in: playlist)
                        let isFav = store.isFavorite(playlist.id, as: .playlist)
                        carouselCard(
                            title: playlist.name,
                            songCount: songs.count,
                            coverID: nil,
                            mosaicIDs: store.playlistCovers(songs),
                            isActive: activeSelection == .playlist(playlist.id),
                            favoriteState: isFav
                        ) {
                            withAnimation(Theme.Motion.stateChange) {
                                activeSelection = .playlist(playlist.id)
                            }
                        } onFavorite: {
                            store.toggleFavorite(playlist.id, as: .playlist)
                        }
                        .contextMenu {
                            SongCollectionActions(songs: songs)
                            Section {
                                Button("Rename", systemImage: "pencil") { renaming = playlist }
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = playlist }
                            }
                        }
                    }
                }
                .padding(.vertical, Theme.Spacing.gutterXS)
            }
        }
    }

    private func carouselCard(
        title: String,
        songCount: Int,
        coverID: String?,
        mosaicIDs: [String]?,
        isActive: Bool,
        favoriteState: Bool?,
        onTap: @escaping () -> Void,
        onFavorite: (() -> Void)?
    ) -> some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                Group {
                    if let mosaicIDs {
                        ArtworkMosaic(ids: mosaicIDs, tileSize: 256)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
                    } else {
                        ArtworkView(id: coverID, size: 320, cornerRadius: Theme.Radius.lg)
                    }
                }

                HStack(alignment: .bottom, spacing: Theme.Spacing.gutterXS) {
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

                    if let favoriteState, let onFavorite {
                        Button(action: onFavorite) {
                            Image(systemName: favoriteState ? "heart.fill" : "heart")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(favoriteState ? theme.accent : theme.onSurfaceVariant)
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle().fill(isActive ? theme.surfaceContainer : theme.surfaceContainerHigh)
                                )
                                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(isActive ? Theme.Spacing.gutterMD : Theme.Spacing.gutterSM)
            .frame(width: isActive ? 192 : 152)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .fill(isActive ? theme.surfaceContainerHigh : theme.surfaceContainer)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .strokeBorder(isActive ? theme.accent : theme.outlineVariant, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var tracksSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack {
                Text(selectedPlaylist?.name ?? String(localized: "Queue & Tracks"))
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Spacer()
                if let playlist = selectedPlaylist {
                    NavigationLink {
                        PlaylistDetailView(playlistID: playlist.id)
                    } label: {
                        Text("See All")
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            if displayedSongs.isEmpty {
                CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
                    VStack(spacing: Theme.Spacing.gutterMD) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 28))
                            .foregroundStyle(theme.onSurfaceVariant)
                        Text(
                            selectedPlaylist == nil
                                ? String(localized: "Nothing in the queue yet")
                                : String(localized: "This playlist is empty")
                        )
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        Text(
                            store.songs.isEmpty
                                ? String(localized: "Import music from Library to start playing.")
                                : String(localized: "Pick songs from Library or create a new playlist.")
                        )
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                CarbonGroupedList {
                    ForEach(Array(displayedSongs.enumerated()), id: \.element.id) { index, song in
                        if index > 0 {
                            Divider().overlay(theme.outlineVariant)
                        }
                        playlistTrackRow(song: song, index: index)
                    }
                }
            }
        }
    }

    private func playlistTrackRow(song: Song, index: Int) -> some View {
        let isPlaying = interface.current?.id == song.id
        return HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                if selectedPlaylist != nil {
                    store.player.play(displayedSongs, at: index)
                } else {
                    store.player.select(index)
                }
            } label: {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    ArtworkView(id: song.coverArt, size: 128, cornerRadius: Theme.Radius.md)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurface)
                            .lineLimit(1)
                        Text("\(song.artistName) · \(TimeLabel.clock(Double(song.duration ?? 0)))")
                            .font(Theme.Typography.labelSm)
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurfaceVariant)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            SongMenu(song: song)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .background(isPlaying ? theme.surfaceContainerHigh : Color.clear)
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
            .alert(title, isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } })) {
                TextField("Playlist name", text: $name)
                Button("Cancel", role: .cancel) { item = nil }
                Button(confirmTitle) {
                    if let item { action(item, name) }
                    item = nil
                }
            }
            .onChange(of: item != nil, initial: true) { _, isSet in
                if isSet, let item { name = initialName(item) }
            }
    }
}
