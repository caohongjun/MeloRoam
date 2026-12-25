import SwiftUI
import UniformTypeIdentifiers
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
    @State private var managing = false
    @State private var exporting = false
    @State private var document: M3UDocument?
    @State private var showingInfo = false
    @State private var importPlaylist: Playlist?
    @State private var actionMenuFrame: CGRect = .zero
    @State private var emptyImportFrame: CGRect = .zero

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
        .sheet(isPresented: $managing) { ManageSongs(songs: songs, playlist: playlist) }
        .fileExporter(
            isPresented: $exporting, document: document, contentType: M3UDocument.readableContentTypes[0],
            defaultFilename: playlist.name + ".m3u"
        ) { result in
            document = nil
            if case .failure(let error) = result { store.notice = error.localizedDescription }
        }
        .sheet(isPresented: $addingSongs) { PlaylistSongPicker(playlist: playlist) }
        .sheet(isPresented: $showingInfo) {
            CollectionInfoView(
                title: playlist.name, songs: songs,
                details: [
                    (L("Created"), playlist.created.formatted(date: .abbreviated, time: .omitted)),
                    (L("Updated"), playlist.modified.formatted(date: .abbreviated, time: .omitted)),
                ],
                playlistID: playlist.id)
        }
        .playlistImportDialog(playlist: $importPlaylist)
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
        let covers = store.playlistCovers(for: playlist, songs: songs)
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
                ListPlayControls(songs: songs, source: .playlist(playlist.id))
                    .padding(.top, Theme.Spacing.gutterXS)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func metaLine(_ playlist: Playlist, songs: [Song]) -> String {
        var parts: [String] = []
        if !songs.isEmpty {
            parts.append(SongSummary.text(songs))
        }
        let updated = playlist.modified.formatted(date: .abbreviated, time: .omitted)
        parts.append(L("Updated \(updated)"))
        return parts.joined(separator: " · ")
    }

    private func trackList(_ playlist: Playlist, entries: [PlaylistEntry]) -> some View {
        let songs = entries.map(\.song)
        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            PlaylistTrackList(playlist: playlist, entries: entries)

            Text(SongSummary.text(songs))
                .font(Theme.Typography.labelMd)
                .monospacedDigit()
                .foregroundStyle(theme.onSurfaceVariant)
                .padding(.leading, Theme.Spacing.gutterXS)
        }
    }

    private func actions(_ playlist: Playlist, songs: [Song]) -> some View {
        Menu {
            Button("Select Songs", systemImage: "checkmark.circle") { managing = true }.disabled(songs.isEmpty)
            Button("Export M3U", systemImage: "square.and.arrow.up") {
                document = M3UDocument(tracks: songs.compactMap { store.track($0.id) })
                exporting = true
            }.disabled(songs.isEmpty)
            Button("Playlist Info", systemImage: "info.circle") { showingInfo = true }
            Button("Import from Library", systemImage: "plus") { addingSongs = true }
            Button("Import Local Music", systemImage: "square.and.arrow.down") {
                store.playlistImportAnchor = actionMenuFrame
                importPlaylist = playlist
            }
            Button("Rename", systemImage: "pencil") { renaming = playlist }
            Button("Delete Playlist", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.onSurface)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceContainer))
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.circle)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { frame in
                    actionMenuFrame = frame
                }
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
                        Button("Import from Library", systemImage: "plus") { addingSongs = true }
                            .buttonStyle(.glass)
                    }
                }
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// The home and detail pages share the same visible rows and drag transaction.
struct PlaylistTrackList: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let playlist: Playlist
    let entries: [PlaylistEntry]
    @State private var drag: PlaylistDrag?

    var body: some View {
        let preview = drag?.entryCount == entries.count ? drag?.preview : nil
        let rows = PlaylistRows(entries: entries, preview: preview)
        CarbonGroupedList(lazy: true) {
            ForEach(rows.enumerated(), id: \.element.song.id) { index, entry in
                VStack(spacing: 0) {
                    if index > 0 { Divider().overlay(theme.outlineVariant) }
                    AlbumTrackRow(
                        song: entry.song, number: index + 1,
                        removal: SongRemoval(title: L("Remove from \(playlist.name)")) {
                            store.removeFromPlaylist(playlist, songID: entry.song.id)
                        }
                    ) {
                        store.player.playRow(entries.map(\.song), at: index, source: .playlist(playlist.id))
                        store.player.expanded = true
                    }
                }
                .opacity(preview?.target == index ? 0.5 : 1)
                .onDrag {
                    let session = PlaylistDrag(entryCount: entries.count, preview: .init(source: index))
                    drag = session
                    let provider = PlaylistDragProvider(object: entry.song.id as NSString)
                    provider.onEnd = {
                        Task { @MainActor in
                            if drag?.id == session.id { drag = nil }
                        }
                    }
                    return provider
                }
                .onDrop(
                    of: [UTType.text],
                    delegate: PlaylistTrackDropDelegate(index: index, drag: $drag) { move, destination in
                        guard store.playlist(playlist.id)?.songIDs == playlist.songIDs else { return }
                        store.movePlaylistSongs(playlist, from: [move.source], to: destination, entries: entries)
                    }
                )
            }
        }
        .onChange(of: playlist.songIDs) { drag = nil }
        .onChange(of: entries.count) { drag = nil }
        .onDisappear { drag = nil }
    }
}

/// SwiftUI may read row identities off the main thread during a drag. Resolve them
/// using only this immutable snapshot, without capturing the view or its state.
private struct PlaylistRows: RandomAccessCollection, Sendable {
    let entries: [PlaylistEntry]
    let preview: PlaylistReorderPreview?

    var startIndex: Int { entries.startIndex }
    var endIndex: Int { entries.endIndex }

    subscript(index: Int) -> PlaylistEntry {
        entries[preview?.originalIndex(at: index) ?? index]
    }
}

private struct PlaylistDrag {
    let id = UUID()
    let entryCount: Int
    var preview: PlaylistReorderPreview
}

/// On iOS 26 a cancelled drag has no performDrop callback. The provider is released
/// when the system ends that drag, including when dropped outside the playlist.
final class PlaylistDragProvider: NSItemProvider, @unchecked Sendable {
    var onEnd: (@Sendable () -> Void)?
    deinit { onEnd?() }
}

private struct PlaylistTrackDropDelegate: DropDelegate {
    let index: Int
    @Binding var drag: PlaylistDrag?
    let onMove: (PlaylistReorderPreview, Int) -> Void

    func validateDrop(info: DropInfo) -> Bool { drag != nil }

    func dropEntered(info: DropInfo) {
        guard let current = drag?.preview, current.target != index else { return }
        withAnimation(Theme.Motion.stateChange) { drag?.preview.target = index }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let preview = drag?.preview else { return false }
        drag = nil
        if let destination = preview.destination { onMove(preview, destination) }
        return true
    }
}

/// Picks songs to add at the top of the playlist in the order they were tapped.
struct PlaylistSongPicker: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    @State private var query = ""
    @State private var selected: [String] = []
    @State private var selectedFolders: [String] = []

    var body: some View {
        let results = PlaylistPickerResults(
            songs: store.songs, query: query, existingIDs: (store.playlist(playlist.id) ?? playlist).songIDs,
            selection: selected)
        NavigationStack {
            Group {
                if store.songs.isEmpty {
                    ContentUnavailableView(
                        "No songs yet", systemImage: "music.note",
                        description: Text("Import music in Settings, then add it here."))
                } else if results.songs.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        NavigationLink(value: PlaylistFolderRoute.root) {
                            HStack(spacing: 10) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 28)
                                Text("Folders")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.onSurface)
                                Spacer(minLength: 4)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        if !results.selectableIDs.isEmpty {
                            HStack {
                                Spacer()
                                Button {
                                    results.toggleAll(in: &selected)
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(
                                            results.allSelected
                                                ? L("Deselect All")
                                                : L("Select All")
                                        )
                                        .font(.subheadline.weight(.medium))
                                        Image(
                                            systemName: results.allSelected
                                                ? "checkmark.circle.fill" : "circle"
                                        )
                                        .font(.title3)
                                    }
                                    .foregroundStyle(theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            .listRowBackground(Color.clear)
                        }
                        ForEach(results.songs) { song in
                            row(
                                song, alreadyAdded: results.existing.contains(song.id),
                                isSelected: results.selected.contains(song.id))
                        }
                    }
                    .scrollIndicators(.never)
                    .listStyle(.plain)
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .searchable(text: $query, prompt: "Songs, artists, albums")
            .navigationTitle("Add to “\(playlist.name)”").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PlaylistFolderRoute.self) { route in
                PlaylistFolderPicker(
                    playlist: playlist, route: route, selected: $selectedFolders
                ) {
                    dismiss()
                }
            }
            .pageBackground(reservesBottomChrome: false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? L("Add") : L("Add \(selected.count)")) {
                        store.addToPlaylist(songIDs: selected, playlist)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        .dismissesKeyboardOnTap()
    }

    private func row(_ song: Song, alreadyAdded: Bool, isSelected: Bool) -> some View {
        return Button {
            guard !alreadyAdded else { return }
            if isSelected { selected.removeAll { $0 == song.id } } else { selected.append(song.id) }
        } label: {
            HStack(spacing: 10) {
                ArtworkView(id: song.coverArt, size: 192).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.subheadline.weight(.medium)).foregroundStyle(theme.onSurface).lineLimit(1)
                    SongMetadataLine(song: song).font(.caption).foregroundStyle(theme.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: alreadyAdded || isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(
                        alreadyAdded
                            ? theme.secondary.opacity(0.6)
                            : (isSelected ? theme.accent : theme.secondary)
                    )
            }
            .opacity(alreadyAdded ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(alreadyAdded)
        .listRowBackground(Color.clear)
        .accessibilityAddTraits(alreadyAdded || isSelected ? .isSelected : [])
    }
}

private enum PlaylistFolderRoute: Hashable {
    case root
    case folder(FolderDestination)
}

private struct PlaylistFolderOption: Identifiable {
    let id: String
    let name: String
    let destination: FolderDestination
    let symbol: String
}

/// Browses and picks folders from the library, at any depth, and adds all songs under the
/// selected folders (including their subfolders) to the playlist.
private struct PlaylistFolderPicker: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let playlist: Playlist
    let route: PlaylistFolderRoute
    @Binding var selected: [String]
    let onAdded: () -> Void

    private var options: [PlaylistFolderOption] {
        switch route {
        case .root:
            var items = store.folderRoots.map {
                PlaylistFolderOption(id: $0.id, name: $0.name, destination: .folder($0.id), symbol: "folder.fill")
            }
            if store.hasUnsortedSongs {
                items.append(
                    PlaylistFolderOption(
                        id: LibraryFolder.unsortedID, name: store.folderName(.unsorted), destination: .unsorted,
                        symbol: "tray.full"))
            }
            return items.sorted { lhs, rhs in
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
        case .folder(let destination):
            return store.childFolders(of: destination).map {
                PlaylistFolderOption(id: $0.id, name: $0.name, destination: .folder($0.id), symbol: "folder.fill")
            }
        }
    }

    private var title: String {
        switch route {
        case .root: L("Folders")
        case .folder(let destination): store.folderName(destination)
        }
    }

    var body: some View {
        let options = self.options
        let allSelected = !options.isEmpty && options.allSatisfy { selected.contains($0.id) }
        Group {
            if options.isEmpty {
                if case .root = route {
                    ContentUnavailableView("No folders yet", systemImage: "folder")
                } else {
                    ContentUnavailableView("Empty Folder", systemImage: "folder")
                }
            } else {
                List {
                    HStack {
                        Spacer()
                        Button {
                            if allSelected {
                                let ids = Set(options.map(\.id))
                                selected.removeAll { ids.contains($0) }
                            } else {
                                for option in options where !selected.contains(option.id) {
                                    selected.append(option.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(allSelected ? L("Deselect All") : L("Select All"))
                                    .font(.subheadline.weight(.medium))
                                Image(systemName: allSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                            }
                            .foregroundStyle(theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(Color.clear)

                    ForEach(options) { option in
                        row(option)
                    }
                }
                .scrollIndicators(.never)
                .listStyle(.plain)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground(reservesBottomChrome: false)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    let songIDs = selected.flatMap { id -> [String] in
                        let destination: FolderDestination =
                            id == LibraryFolder.unsortedID ? .unsorted : .folder(id)
                        return store.folderSubtreeSongs(destination).map(\.id)
                    }
                    store.addToPlaylist(songIDs: songIDs, playlist)
                    onAdded()
                }
                .disabled(selected.isEmpty)
            }
        }
    }

    private func row(_ option: PlaylistFolderOption) -> some View {
        let isSelected = selected.contains(option.id)
        let hasChildren = !store.childFolders(of: option.destination).isEmpty
        return HStack(spacing: 8) {
            if hasChildren {
                NavigationLink(value: PlaylistFolderRoute.folder(option.destination)) {
                    folderLabel(option)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    toggle(option)
                } label: {
                    folderLabel(option)
                }
                .buttonStyle(.plain)
            }
            Button {
                toggle(option)
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? theme.accent : theme.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(option.name))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .listRowBackground(Color.clear)
    }

    private func folderLabel(_ option: PlaylistFolderOption) -> some View {
        HStack(spacing: 12) {
            Image(systemName: option.symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(option.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(countedSongs(store.folderSongCount(option.destination)))
                    .font(.caption)
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func toggle(_ option: PlaylistFolderOption) {
        if selected.contains(option.id) {
            selected.removeAll { $0 == option.id }
        } else {
            selected.append(option.id)
        }
    }
}
