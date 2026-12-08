import SwiftUI
import MeloRoamCore

/// Laid out like `AlbumDetailView`: round back button, cover hero, collection controls, then the
/// numbered tracks in the same Carbon surfaces. Every colour comes from `appTheme`, so the page
/// follows the app's light and dark appearance like the album and artist pages do.
struct PlaylistDetailView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let playlistID: String
    @State private var renaming: Playlist?
    @State private var confirmingDelete = false
    @State private var addingSongs = false
    @State private var editing = false
    @State private var showingInfo = false

    private var playlist: Playlist? { store.playlist(playlistID) }

    var body: some View {
        Group {
            if let playlist {
                content(playlist, entries: store.entries(in: playlist))
            } else {
                ContentUnavailableView("Playlist deleted", systemImage: "music.note.list")
                    .pageBackground()
            }
        }
    }

    private func content(_ playlist: Playlist, entries: [PlaylistEntry]) -> some View {
        let songs = entries.map(\.song)
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header(playlist, songs: songs)
                hero(playlist, songs: songs)
                if entries.isEmpty {
                    emptyPlaylist(playlist)
                } else {
                    trackList(playlist, entries: entries)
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
        .sheet(isPresented: $addingSongs) { PlaylistSongPicker(playlist: playlist) }
        .sheet(isPresented: $editing) { PlaylistEditor(playlistID: playlist.id) }
        .sheet(isPresented: $showingInfo) {
            CollectionInfoView(
                title: playlist.name, songs: songs,
                details: [
                    (String(localized: "Created"), playlist.created.formatted(date: .abbreviated, time: .omitted)),
                    (String(localized: "Updated"), playlist.modified.formatted(date: .abbreviated, time: .omitted)),
                ])
        }
        .playlistNameAlert(
            "Rename Playlist", item: $renaming, initialName: { $0.name }, confirmTitle: "Save"
        ) { playlist, name in
            store.renamePlaylist(playlist, to: name)
        }
        .confirmationDialog(
            "Delete “\(playlist.name)”?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                store.deletePlaylist(playlist)
                dismiss()
            }
        } message: {
            Text("The songs stay in your library.")
        }
    }

    private func header(_ playlist: Playlist, songs: [Song]) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }

            Spacer()

            actions(playlist, songs: songs)
        }
    }

    private func hero(_ playlist: Playlist, songs: [Song]) -> some View {
        let covers = store.playlistCovers(songs)
        let meta = metaLine(playlist, songs: songs)
        return VStack(spacing: Theme.Spacing.gutterMD) {
            Group {
                if covers.isEmpty {
                    PlaylistPlaceholderArt(seed: playlist.id)
                } else {
                    ArtworkMosaic(ids: covers, tileSize: 300)
                }
            }
            .frame(width: 224, height: 224)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
            }
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(playlist.name)
                    .font(Theme.Typography.headlineLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                if !meta.isEmpty {
                    Text(meta)
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                }
            }

            if !songs.isEmpty {
                ListPlayControls(songs: songs)
                    .padding(.top, Theme.Spacing.gutterXS)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func metaLine(_ playlist: Playlist, songs: [Song]) -> String {
        var parts: [String] = []
        if !songs.isEmpty {
            parts.append(countedSongs(songs.count))
            let totalSeconds = songs.reduce(0) { $0 + ($1.duration ?? 0) }
            if totalSeconds > 0 { parts.append(TimeLabel.clock(Double(totalSeconds))) }
        }
        let updated = playlist.modified.formatted(date: .abbreviated, time: .omitted)
        parts.append(String(localized: "Updated \(updated)"))
        return parts.joined(separator: " · ")
    }

    private func trackList(_ playlist: Playlist, entries: [PlaylistEntry]) -> some View {
        let songs = entries.map(\.song)
        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            CarbonGroupedList {
                ForEach(Array(entries.enumerated()), id: \.element.position) { index, entry in
                    if index > 0 { Divider().overlay(theme.outlineVariant) }
                    AlbumTrackRow(
                        song: entry.song, number: index + 1, showArtist: true,
                        removal: SongRemoval(title: String(localized: "Remove from Playlist")) {
                            store.removeFromPlaylist(playlist, at: IndexSet(integer: index), entries: entries)
                        }
                    ) {
                        store.player.playRow(songs, at: index)
                        store.player.expanded = true
                    }
                }
            }

            Text(SongSummary.text(songs))
                .font(Theme.Typography.labelMd)
                .monospacedDigit()
                .foregroundStyle(theme.onSurfaceVariant)
                .padding(.leading, Theme.Spacing.gutterXS)
        }
    }

    private func actions(_ playlist: Playlist, songs: [Song]) -> some View {
        Menu {
            SongCollectionActions(songs: songs)
            Section {
                Button("Playlist Info", systemImage: "info.circle") { showingInfo = true }
                Button("Add Songs", systemImage: "plus") { addingSongs = true }
                Button("Import Music", systemImage: "square.and.arrow.down") {
                    store.requestImportFiles(into: playlist)
                }
                Button("Edit Order", systemImage: "arrow.up.arrow.down") { editing = true }
                    .disabled(songs.isEmpty)
                Button("Rename", systemImage: "pencil") { renaming = playlist }
                Button("Delete Playlist", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.onSurface)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceContainer))
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.circle)
        }
        .accessibilityLabel("Playlist actions")
    }

    private func emptyPlaylist(_ playlist: Playlist) -> some View {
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
                        Button("Add from Library", systemImage: "plus") { addingSongs = true }
                            .buttonStyle(.glass)
                    }
                }
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Reorders and removes playlist songs with list drag handles.
private struct PlaylistEditor: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let playlistID: String

    var body: some View {
        NavigationStack {
            Group {
                if let playlist = store.playlist(playlistID) {
                    let entries = store.entries(in: playlist)
                    List {
                        ForEach(entries, id: \.position) { entry in
                            HStack(spacing: 10) {
                                ArtworkView(id: entry.song.coverArt, size: 192).frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.song.title).font(.subheadline.weight(.medium))
                                        .foregroundStyle(theme.onSurface).lineLimit(1)
                                    Text(entry.song.artistName).font(.caption).foregroundStyle(theme.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                        .onDelete { store.removeFromPlaylist(playlist, at: $0, entries: entries) }
                        .onMove { store.movePlaylistSongs(playlist, from: $0, to: $1, entries: entries) }
                    }
                    .scrollIndicators(.never)
                    .listStyle(.plain)
                    .environment(\.editMode, .constant(.active))
                    .navigationTitle(playlist.name)
                } else {
                    ContentUnavailableView("Playlist deleted", systemImage: "music.note.list")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Picks library songs to append to a playlist, in the order they were tapped.
struct PlaylistSongPicker: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    @State private var query = ""
    @State private var selected: [String] = []

    private var results: [Song] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return store.songs }
        return store.songs.filter {
            $0.title.localizedStandardContains(term) || $0.artistName.localizedStandardContains(term)
                || ($0.album?.localizedStandardContains(term) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.songs.isEmpty {
                    ContentUnavailableView(
                        "No songs yet", systemImage: "music.note",
                        description: Text("Import music in Settings, then add it here."))
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List(results) { song in row(song) }.scrollIndicators(.never).listStyle(.plain)
                        .scrollDismissesKeyboard(.interactively)
                }
            }
            .searchable(text: $query, prompt: "Songs, artists, albums")
            .navigationTitle("Add to “\(playlist.name)”").navigationBarTitleDisplayMode(.inline)
            .pageBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? String(localized: "Add") : String(localized: "Add \(selected.count)")) {
                        let byID = Dictionary(store.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                        store.addToPlaylist(selected.compactMap { byID[$0] }, playlist)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }

    private func row(_ song: Song) -> some View {
        let isSelected = selected.contains(song.id)
        return Button {
            if isSelected { selected.removeAll { $0 == song.id } } else { selected.append(song.id) }
        } label: {
            HStack(spacing: 10) {
                ArtworkView(id: song.coverArt, size: 192).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.subheadline.weight(.medium)).foregroundStyle(theme.onSurface).lineLimit(1)
                    Text(song.artistName).font(.caption).foregroundStyle(theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(isSelected ? theme.accent : theme.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
