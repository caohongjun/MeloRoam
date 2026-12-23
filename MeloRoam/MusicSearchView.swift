import SwiftUI
import MeloRoamCore

struct MusicSearchView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    @Binding var query: String
    let isActive: Bool
    let onFocusChange: (Bool) -> Void
    @State private var results = SearchResults()
    @State private var filter = SearchFilter.all
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @State private var requestedInitialFocus = false

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private enum SearchFilter: String, CaseIterable {
        case all, songs, albums, artists
        var title: String {
            switch self {
            case .all: L("All")
            case .songs: L("Tracks")
            case .albums: L("Albums")
            case .artists: L("Artists")
            }
        }
    }

    private var totalMatches: Int {
        switch filter {
        case .all: results.songs.count + results.albums.count + results.artists.count
        case .songs: results.songs.count
        case .albums: results.albums.count
        case .artists: results.artists.count
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterXL)
                .padding(.bottom, Theme.Spacing.gutterMD)

            searchBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.bottom, Theme.Spacing.gutterMD)

            if !term.isEmpty {
                scopePills
                    .padding(.bottom, Theme.Spacing.gutterLG)
            }

            Group {
                if store.songs.isEmpty {
                    LibraryEmptyState(
                        title: "Nothing to search", symbol: "magnifyingglass",
                        message: "Import music to search your albums, artists and tracks.")
                } else if term.isEmpty {
                    VStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(theme.onSurfaceVariant)
                        Text("Search your library")
                            .font(Theme.Typography.headlineMd)
                            .foregroundStyle(theme.onSurface)
                        Text("Find albums, artists and tracks.")
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                } else if !visibleResultsEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                            resultContent
                        }
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.bottom, Theme.Spacing.section)
                        .background { NativeScrollToTop().frame(width: 0, height: 0) }
                    }
                    .scrollIndicators(.never)
                    .scrollDismissesKeyboard(.interactively)
                } else if searching {
                    ProgressView()
                        .tint(theme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Searching")
                } else {
                    ContentUnavailableView.search(text: term)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .task(id: isActive) {
            guard isActive, !requestedInitialFocus else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            requestedInitialFocus = true
            searchFocused = true
        }
        .onChange(of: isActive) { _, active in
            if !active { searchFocused = false }
        }
        .onChange(of: searchFocused) { _, focused in onFocusChange(focused) }
        .task(id: "\(store.searchRevision):\(term)") {
            guard !term.isEmpty else {
                results = SearchResults()
                searching = false
                return
            }
            searching = true
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
            let found = await store.search(term)
            guard !Task.isCancelled else { return }
            results = found
            searching = false
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Search")
                .font(Theme.Typography.displayLgMobile)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !term.isEmpty && !searching {
                Text(totalMatches == 1 ? L("1 Match") : L("\(totalMatches) Matches"))
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.onSurfaceVariant)
            TextField(
                "",
                text: $query,
                prompt: Text("Tracks, albums, artists, or tags").foregroundStyle(theme.onSurfaceVariant)
            )
            .font(Theme.Typography.bodyMd)
            .foregroundStyle(theme.onSurface)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            .focused($searchFocused)
            if !query.isEmpty {
                Button {
                    query = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.surfaceContainerHigh))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, 10)
        .background(Capsule().fill(theme.surfaceContainer))
        .overlay(
            Capsule().strokeBorder(
                searchFocused ? theme.accent : theme.outlineVariant, lineWidth: 1)
        )
    }

    private var scopePills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.gutterSM) {
                ForEach(SearchFilter.allCases, id: \.self) { scope in
                    let selected = filter == scope
                    Button {
                        withAnimation(Theme.Motion.stateChange) { filter = scope }
                    } label: {
                        Text(scope.title)
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(selected ? theme.inverseOnSurface : theme.onSurfaceVariant)
                            .padding(.horizontal, Theme.Spacing.gutterLG)
                            .padding(.vertical, Theme.Spacing.gutterSM)
                            .background(Capsule().fill(selected ? theme.inverseSurface : theme.surfaceContainer))
                            .overlay {
                                if !selected {
                                    Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
        }
    }

    private var visibleResultsEmpty: Bool {
        switch filter {
        case .all: results.isEmpty
        case .albums: results.albums.isEmpty
        case .artists: results.artists.isEmpty
        case .songs: results.songs.isEmpty
        }
    }

    @ViewBuilder
    private var resultContent: some View {
        let playlistNames = playlistNamesBySong
        if (filter == .all || filter == .songs) && !results.songs.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                if filter == .all {
                    Text("Tracks")
                        .font(Theme.Typography.titleLg)
                        .foregroundStyle(theme.onSurface)
                }
                CarbonGroupedList(lazy: true) {
                    ForEach(results.songs.enumerated(), id: \.element.id) { index, song in
                        VStack(spacing: 0) {
                            if index > 0 { Divider().overlay(theme.outlineVariant) }
                            searchTrackRow(
                                song: song, index: index, playlistNames: playlistNames[song.id] ?? [])
                        }
                    }
                }
            }
        }

        if (filter == .all || filter == .albums) && !results.albums.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                if filter == .all {
                    Text("Albums")
                        .font(Theme.Typography.titleLg)
                        .foregroundStyle(theme.onSurface)
                }
                LazyVGrid(
                    columns: Theme.albumColumns,
                    spacing: Theme.Spacing.gutterMD
                ) {
                    ForEach(results.albums) { album in
                        NavigationLink {
                            AlbumDetailView(album: album)
                        } label: {
                            CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.xl) {
                                VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                                    ArtworkView(id: album.coverArt, cornerRadius: Theme.Radius.lg)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(album.name)
                                            .font(Theme.Typography.titleMd)
                                            .foregroundStyle(theme.onSurface)
                                            .lineLimit(1)
                                        Text(album.artistName)
                                            .font(Theme.Typography.labelMd)
                                            .foregroundStyle(theme.onSurfaceVariant)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        if (filter == .all || filter == .artists) && !results.artists.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                if filter == .all {
                    Text("Artists")
                        .font(Theme.Typography.titleLg)
                        .foregroundStyle(theme.onSurface)
                }
                CarbonGroupedList(lazy: true) {
                    ForEach(results.artists.enumerated(), id: \.element.id) { index, artist in
                        VStack(spacing: 0) {
                            if index > 0 { Divider().overlay(theme.outlineVariant) }
                            NavigationLink {
                                ArtistDetailView(artist: artist)
                            } label: {
                                HStack(spacing: Theme.Spacing.gutterMD) {
                                    ArtistPortraitView(artist: artist, cornerRadius: 22, size: 128)
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())
                                    Text(artist.name)
                                        .font(Theme.Typography.titleMd)
                                        .foregroundStyle(theme.onSurface)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.onSurfaceVariant)
                                }
                                .padding(.horizontal, Theme.Spacing.gutterLG)
                                .padding(.vertical, Theme.Spacing.gutterMD)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    /// User playlists containing each song, newest playlist first, matching the Playlists tab order.
    private var playlistNamesBySong: [String: [String]] {
        var names: [String: [String]] = [:]
        for playlist in store.playlists.reversed() {
            for songID in playlist.songIDs {
                names[songID, default: []].append(playlist.name)
            }
        }
        return names
    }

    private func searchTrackRow(song: Song, index: Int, playlistNames: [String]) -> some View {
        let isPlaying = interface.current?.id == song.id
        var metaParts = [song.artistName]
        if let suffix = song.suffix, !suffix.isEmpty { metaParts.append(suffix.uppercased()) }
        if let dur = song.duration, dur > 0 { metaParts.append(TimeLabel.clock(Double(dur))) }

        return HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                player.playRow(results.songs, at: index)
                store.player.expanded = true
            } label: {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    ArtworkView(id: song.coverArt, size: 128, cornerRadius: Theme.Radius.md)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurface)
                            .lineLimit(1)
                        Text(metaParts.joined(separator: " · "))
                            .font(Theme.Typography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurfaceVariant)
                            .lineLimit(1)
                        if !playlistNames.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "music.note.list")
                                    .font(.system(size: 10, weight: .medium))
                                Text(playlistTagText(playlistNames))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(theme.onSurfaceVariant.opacity(0.78))
                            .padding(.top, 2)
                            .accessibilityElement(children: .combine)
                        }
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

    private func playlistTagText(_ names: [String]) -> String {
        let shown = names.prefix(2).joined(separator: " · ")
        let remaining = names.count - 2
        return remaining > 0 ? "\(shown) +\(remaining)" : shown
    }
}
