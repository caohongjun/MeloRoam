import SwiftUI
import MeloRoamCore

enum LibraryCategory: String {
    case albums, artists, songs
    var title: String {
        switch self {
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artists")
        case .songs: String(localized: "Songs")
        }
    }
}

/// The Library tab: curated empty onboarding or Recently Played -> Recently Added -> Your Collection.
struct LibraryHomeView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let quotaWarning = store.backgroundQuotaWarning, !store.pro.isPro {
                    backgroundQuotaBanner(quotaWarning)
                }

                if !store.isLibraryLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 72)
                } else if store.library == nil {
                    LibraryEmptyState(
                        title: "Library unavailable",
                        symbol: "exclamationmark.triangle",
                        message: "MeloRoam couldn’t open your music. Restart the app to try again."
                    )
                    .padding(.top, 48)
                } else if store.songs.isEmpty {
                    emptyLibraryState
                        .padding(.top, 36)
                } else {
                    if !store.recentlyPlayedSongs.isEmpty {
                        recentlyPlayedSection
                    }
                    if !store.recentAlbums.isEmpty {
                        recentlyAddedSection
                    }
                    collectionSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, bottomScrollClearance)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .navigationTitle("Library")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Import Music", systemImage: "plus") {
                        store.requestImportFiles()
                    }
                    Button("Link Folder", systemImage: "folder.badge.plus") {
                        store.requestLinkFolder()
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(store.libraryBusy)
                .accessibilityLabel("Add music")
            }
        }
        .pageBackground()
    }

    private var bottomScrollClearance: CGFloat {
        if #available(iOS 26.1, *) {
            return 20
        }
        return interface.current == nil ? 20 : 88
    }

    private var emptyLibraryState: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.14))
                    .frame(width: 88, height: 88)
                Image(systemName: "opticaldisc.fill")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(theme.accent)
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Your music starts here.")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Import local audio files or link a music folder to listen offline.")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }

            VStack(spacing: 12) {
                Button {
                    store.requestImportFiles()
                } label: {
                    HStack(spacing: 8) {
                        if store.importing {
                            ProgressView().tint(.white)
                            Text("Importing…")
                        } else {
                            Image(systemName: "plus")
                            Text("Import Music")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: 260, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .disabled(store.libraryBusy)

                Button("Link a Folder") {
                    store.requestLinkFolder()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .frame(minHeight: 44)
                .disabled(store.libraryBusy)
            }

            Text("MP3 · FLAC · M4A · WAV · ALAC")
                .font(.caption.weight(.medium))
                .tracking(0.8)
                .foregroundStyle(theme.secondary.opacity(0.85))
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        }
    }

    private func backgroundQuotaBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(theme.accent)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Upgrade") {
                store.pro.presentPaywall(.songLimit)
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        }
    }

    private var recentlyPlayedSection: some View {
        let songs = store.recentlyPlayedSongs
        return VStack(alignment: .leading, spacing: 12) {
            Text("Recently Played")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        RecentlyPlayedCard(song: song, isCurrent: interface.current?.id == song.id) {
                            store.player.play(songs, at: index)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var recentlyAddedSection: some View {
        let albums = Array(store.recentAlbums.prefix(12))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recently Added")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink {
                    RecentlyAddedAlbumsView()
                } label: {
                    Text("View All")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.accent)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(albums) { album in
                        NavigationLink {
                            AlbumDetailView(album: album)
                        } label: {
                            AlbumCard(album: album)
                                .frame(width: 146)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SongCollectionActions(songs: store.album(album.id)?.songs ?? album.songs)
                        } preview: {
                            AlbumPreview(album: album).environment(store).environment(\.appTheme, theme)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var collectionSection: some View {
        let favoriteCount =
            store.favoriteAlbums.count + store.favoriteArtists.count + store.favoritePlaylists.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("Your Collection")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                collectionRow(
                    String(localized: "Songs"), symbol: "music.note", count: store.songs.count
                ) { LibraryView(category: .songs) }
                Divider().overlay(theme.border).padding(.leading, 52)
                collectionRow(
                    String(localized: "Albums"), symbol: "square.stack", count: store.albums.count
                ) { LibraryView(category: .albums) }
                Divider().overlay(theme.border).padding(.leading, 52)
                collectionRow(
                    String(localized: "Artists"), symbol: "person.2", count: store.artists.count
                ) { LibraryView(category: .artists) }
                Divider().overlay(theme.border).padding(.leading, 52)
                collectionRow(
                    String(localized: "Playlists"), symbol: "music.note.list", count: store.playlists.count
                ) { PlaylistsView() }
                Divider().overlay(theme.border).padding(.leading, 52)
                collectionRow(
                    String(localized: "Favorites"), symbol: "star", count: favoriteCount
                ) { FavoritesView() }
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            }
        }
    }

    private func collectionRow<Destination: View>(
        _ title: String, symbol: String, count: Int, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(theme.accent)
                    .frame(width: 26)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(count)")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.secondary.opacity(0.75))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct RecentlyPlayedCard: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let song: Song
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    ArtworkView(id: song.coverArt, size: 320, cornerRadius: Theme.artworkCornerRadius)
                        .frame(width: 132, height: 132)
                    if isCurrent {
                        PlayingIndicator()
                            .padding(6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(6)
                    }
                }
                Text(song.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCurrent ? theme.accent : .primary)
                    .lineLimit(1)
                Text(song.artistName)
                    .font(.caption)
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
            .frame(width: 132, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                store.player.playNext([song])
            }
            Button("Add to Queue", systemImage: "text.badge.plus") {
                store.player.addToQueue([song])
            }
            AddToPlaylistMenu(songs: [song])
            if let album = store.album(song.albumId) {
                Button("Go to Album", systemImage: "square.stack") {
                    store.pageRequest = .album(album)
                }
            }
            if let artist = store.artistPage(for: song) {
                Button("Go to Artist", systemImage: "music.microphone") {
                    store.pageRequest = .artist(artist)
                }
            }
            SongFileActions(song: song)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Play track")
    }
}

struct RecentlyAddedAlbumsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if store.recentAlbums.isEmpty {
                LibraryEmptyState(
                    title: "No albums yet", symbol: "square.stack",
                    message: "Import songs from Files and they’ll appear here, grouped by album.")
            } else {
                ScrollView {
                    AlbumGrid(albums: store.recentAlbums)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background { NativeScrollToTop().frame(width: 0, height: 0) }
                }
                .scrollIndicators(.never)
            }
        }
        .navigationTitle("Recently Added")
        .pageBackground()
    }
}

/// The full list of albums, artists or songs, opened from the Library tab.
struct LibraryView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    let category: LibraryCategory
    private var albums: [Album] { store.albums }
    private var songs: [Song] { store.songs }
    private var isEmpty: Bool {
        switch category {
        case .albums: albums.isEmpty
        case .artists: store.artists.isEmpty
        case .songs: songs.isEmpty
        }
    }
    var body: some View {
        @Bindable var store = store
        Group {
            if isEmpty {
                emptyState
            } else {
                ScrollView {
                    content.padding(.horizontal, 16).padding(.vertical, 12)
                        .background { NativeScrollToTop().frame(width: 0, height: 0) }
                }
                .scrollIndicators(.never)
            }
        }
        .navigationTitle(category.title)
        .toolbar {
            // Sorting has nothing to act on in an empty library.
            if category == .albums && !isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort albums", selection: $store.albumOrder) {
                            ForEach(AlbumOrder.allCases) { Text($0.localizedTitle).tag($0) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort albums")
                }
            }
            if category == .songs && !isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if interface.queue.shuffled {
                            player.toggleShuffle()
                        } else {
                            player.shuffle(songs)
                        }
                    } label: {
                        Image(systemName: "shuffle")
                    }
                    .tint(interface.queue.shuffled ? theme.accent : nil)
                    .accessibilityLabel("Shuffle")
                    .accessibilityValue(interface.queue.shuffled ? String(localized: "On") : String(localized: "Off"))
                    .accessibilityHint("Toggle shuffled playback")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Section("Sort by") {
                            Picker("Sort songs", selection: $store.songOrder) {
                                ForEach(SongSortOrder.allCases) { order in Text(order.localizedTitle).tag(order) }
                            }
                        }
                        Section("Order") {
                            Picker("Sort direction", selection: $store.songSortReversed) {
                                Text(store.songOrder.localizedForwardLabel).tag(false)
                                Text(store.songOrder.localizedReverseLabel).tag(true)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }.accessibilityLabel("Sort songs")
                }
            }
        }
        .pageBackground()
    }

    @ViewBuilder private var content: some View {
        switch category {
        case .albums:
            AlbumGrid(albums: albums)
        case .artists:
            LazyVStack(spacing: 0) {
                ForEach(store.artists) { artist in
                    VStack(spacing: 0) {
                        NavigationLink {
                            ArtistDetailView(artist: artist)
                        } label: {
                            ArtistRow(artist: artist)
                        }.buttonStyle(.plain)
                        Divider().overlay(theme.border).padding(.leading, 74)
                    }
                }
            }
        case .songs:
            LazyVStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    VStack(spacing: 0) {
                        SongRow(song: song) { player.play(songs, at: index) }
                        Divider().overlay(theme.border).padding(.leading, 66)
                    }
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        switch category {
        case .albums:
            LibraryEmptyState(
                title: "No albums yet", symbol: "square.stack",
                message: "Import songs from Files and they’ll appear here, grouped by album.")
        case .artists:
            LibraryEmptyState(
                title: "No artists yet", symbol: "person.2",
                message: "Artists appear here once you import their music.")
        case .songs:
            LibraryEmptyState(
                title: "No songs yet", symbol: "music.note",
                message: "Import songs from Files to start listening.")
        }
    }
}

struct ArtistRow: View {
    let artist: Artist
    var body: some View {
        HStack(spacing: 10) {
            ArtistPortraitView(artist: artist, cornerRadius: 32, size: 192)
                .frame(width: 64, height: 64).clipShape(Circle())
            Text(artist.name).font(.headline).foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 4).contentShape(Rectangle())
    }
}
