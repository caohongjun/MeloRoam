import SwiftUI
import UniformTypeIdentifiers
import MeloRoamCore

struct PlaylistsMenu: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @State private var showingRecent = false
    @State private var importing = false
    @State private var reading = false
    @State private var review: PlaylistImport?

    var body: some View {
        Menu {
            Button("Recently added", systemImage: "clock") { showingRecent = true }
            Button("Import M3U", systemImage: "square.and.arrow.down") { importing = true }
                .disabled(store.playlistsLocked)
        } label: {
            Group {
                if reading {
                    ProgressView()
                } else {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                }
            }
            .frame(width: 44, height: 44)
            .background(Circle().fill(theme.surfaceContainer))
            .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
            .contentShape(.circle)
        }
        .accessibilityLabel("Playlist actions")
        .disabled(reading)
        .navigationDestination(isPresented: $showingRecent) {
            AutomaticPlaylist(kind: .recent)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard let url = try? result.get(), let tracks = store.library?.index.tracks else { return }
            reading = true
            Task {
                defer { reading = false }
                do {
                    review = try await Task.detached(priority: .userInitiated) {
                        try PlaylistImport.read(url, tracks: tracks)
                    }.value
                } catch { store.notice = L("Could not read this M3U playlist.") }
            }
        }
        .sheet(item: $review) { PlaylistImportReview(result: $0) }
    }
}

extension View {
    /// Asks whether to import audio files or a whole folder (including its subfolders) into
    /// `playlist` before opening the matching picker.
    func playlistImportDialog(playlist: Binding<Playlist?>) -> some View {
        modifier(PlaylistImportDialog(playlist: playlist))
    }
}

private struct PlaylistImportDialog: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Binding var playlist: Playlist?

    func body(content: Content) -> some View {
        content.overlay {
            AnchoredPopoverAnchor(
                anchor: store.playlistImportAnchor,
                isPresented: Binding(
                    get: { playlist != nil },
                    set: { if !$0 { playlist = nil } })
            ) {
                if let playlist {
                    importChoices(for: playlist)
                }
            }
        }
    }

    private func importChoices(for playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import Local Music")
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.onSurface)

            VStack(spacing: 10) {
                Button {
                    choose { store.requestImportFiles(into: playlist) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.accent)
                        Text("Import Files")
                    }
                }
                .buttonStyle(CarbonCapsuleButtonStyle(kind: .secondary, expands: true))

                Button {
                    choose { store.requestImportFolder(into: playlist) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.accent)
                        Text("Import Folder")
                    }
                }
                .buttonStyle(CarbonCapsuleButtonStyle(kind: .secondary, expands: true))
            }

            HStack {
                Spacer(minLength: 0)
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .buttonStyle(CarbonCapsuleButtonStyle(kind: .secondary))
            }
        }
        .padding(18)
        .frame(width: 286)
    }

    private func dismiss() {
        playlist = nil
    }

    /// Lets the popover finish dismissing before opening the document picker sheet.
    private func choose(_ action: @escaping @MainActor () -> Void) {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            action()
        }
    }
}

struct PersonalPlaylists: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @State private var showingMix = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                NavigationLink {
                    AutomaticPlaylist(kind: .favorites)
                } label: {
                    card("Favorites", icon: "heart.fill", detail: countedSongs(store.favoriteSongs.count))
                }
                Button {
                    if store.pro.isPro {
                        showingMix = true
                    } else {
                        store.pro.presentPaywall(.dailyMix) { showingMix = true }
                    }
                } label: {
                    card("Your Daily Mix", icon: "sun.max.fill", detail: L("Updated daily"), locked: !store.pro.isPro)
                }
                NavigationLink {
                    AutomaticPlaylist(kind: .ranked)
                } label: {
                    card("Most Played", icon: "chart.bar.fill", detail: countedSongs(store.mostPlayedSongCount))
                }
            }
            .buttonStyle(.plain)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
        .navigationDestination(isPresented: $showingMix) {
            AutomaticPlaylist(kind: .dailyMix)
        }
    }

    private func card(_ title: LocalizedStringKey, icon: String, detail: String, locked: Bool = false) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: icon).font(.title3)
                    Spacer()
                    if locked {
                        Label("Pro", systemImage: "lock.fill")
                            .font(.caption.bold()).labelStyle(.titleAndIcon)
                    }
                }
                .foregroundStyle(theme.accent)
                .padding(.bottom, 4)
                Text(title).font(Theme.Typography.titleMd).foregroundStyle(theme.onSurface)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(detail).font(Theme.Typography.labelMd).foregroundStyle(theme.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerRelativeFrame(.horizontal) { width, _ in
            // Show the next card through the page margin as a hint that the row scrolls.
            let preview = min(44, width * 0.09)
            return max(0, (width - preview) / 2 - Theme.Spacing.gutterMD)
        }
        .contentShape(Rectangle())
    }
}

private struct AutomaticPlaylist: View {
    enum Kind {
        case recent, ranked, favorites, dailyMix

        var title: String {
            switch self {
            case .recent: L("Recently added")
            case .ranked: L("Most Played")
            case .favorites: L("Favorites")
            case .dailyMix: L("Your Daily Mix")
            }
        }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var managing = false
    let kind: Kind

    private var songs: [Song]? {
        switch kind {
        case .recent: store.recentlyAddedSongs
        case .ranked: store.mostPlayedSongs
        case .favorites: store.favoriteSongs
        case .dailyMix: store.dailyMixSongs(on: day)
        }
    }

    private var source: PlaybackSource? {
        kind == .favorites ? .playlist(PlaylistCollection.favoritesID) : nil
    }

    var body: some View {
        Group {
            if kind == .dailyMix && !store.pro.isPro {
                Button("Explore Pro") { store.pro.presentPaywall(.dailyMix) }
            } else if let songs {
                content(songs)
                    .toolbar {
                        if !songs.isEmpty {
                            Button("Select Songs", systemImage: "checkmark.circle") { managing = true }
                        }
                    }
                    .sheet(isPresented: $managing) { ManageSongs(songs: songs) }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            day = Calendar.current.startOfDay(for: Date())
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { day = Calendar.current.startOfDay(for: Date()) }
        }
        .task(id: MixRequest(day: day, revision: store.libraryRevision, unlocked: store.pro.isPro)) {
            if kind == .dailyMix { await store.refreshDailyMix() }
        }
    }

    private struct MixRequest: Equatable {
        let day: Date
        let revision: Int
        let unlocked: Bool
    }

    private func content(_ songs: [Song]) -> some View {
        List {
            if kind == .ranked {
                Text("A play counts after 30 seconds or half a track, whichever comes first.")
                    .font(.footnote).foregroundStyle(theme.secondary)
            } else if kind == .dailyMix && !songs.isEmpty {
                Label {
                    HStack(spacing: 6) {
                        Text(day, format: .dateTime.month().day().weekday())
                        Text(verbatim: "·")
                        Text(countedSongs(songs.count))
                    }
                } icon: {
                    Image(systemName: "sun.max.fill")
                }
                .font(.subheadline).foregroundStyle(theme.accent)
            }
            if songs.isEmpty {
                if kind == .favorites {
                    ContentUnavailableView("No favorites yet", systemImage: "heart",
                                           description: Text("Tap the heart in the player to save a song here."))
                } else {
                    ContentUnavailableView("No songs in this list", systemImage: "music.note.list")
                }
            } else {
                ListPlayControls(songs: songs, source: source)
                ForEach(songs.enumerated(), id: \.element.id) { index, song in
                    HStack {
                        if kind == .ranked {
                            VStack(spacing: 2) {
                                Text("#\(index+1)").font(.headline)
                                Text(L("\(store.playCounts[song.id]) plays")).font(.caption2)
                            }
                            .monospacedDigit().foregroundStyle(theme.accent)
                        }
                        SongRow(song: song) { store.player.playRow(songs, at: index, source: source) }
                    }
                }
            }
        }
    }
}

private struct PlaylistImport: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let match: M3U.Match

    static func read(_ url: URL, tracks: [LocalTrack]) throws -> Self {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard ["m3u", "m3u8"].contains(url.pathExtension.lowercased()),
            let stream = try? FileHandle(forReadingFrom: url)
        else { throw CocoaError(.fileReadUnknown) }
        defer { try? stream.close() }
        let limit = 8 * 1024 * 1024
        guard let data = try stream.read(upToCount: limit + 1), data.count <= limit,
            let text = String(data: data, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        return Self(name: url.deletingPathExtension().lastPathComponent, match: M3U.match(text, tracks: tracks))
    }
}

private struct PlaylistImportReview: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let result: PlaylistImport
    @State private var name = ""
    var body: some View {
        let songs = store.importedSongs(result.match.ids)
        NavigationStack {
            List {
                TextField("Playlist name", text: $name)
                if store.playlist(named: name) != nil {
                    Text("Choose a different playlist name.").foregroundStyle(.orange)
                }
                Section(countedSongs(songs.count)) {
                    ForEach(songs) { Text($0.title) }
                }
                if !result.match.missing.isEmpty {
                    Section(L("Unmatched (\(result.match.missing.count))")) {
                        ForEach(result.match.missing.enumerated(), id: \.offset) { _, path in
                            Text(verbatim: path).font(.caption)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Import M3U")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create Playlist") {
                        dismiss()
                        _ = store.createPlaylist(name: name, songs: songs)
                    }.disabled(
                        songs.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || store.playlist(named: name) != nil)
                }
            }
        }
        .onAppear { name = result.name }
        .dismissesKeyboardOnTap()
    }
}

struct M3UDocument: FileDocument {
    static var readableContentTypes: [UTType] { [UTType(filenameExtension: "m3u") ?? .plainText] }
    let data: Data
    init(tracks: [LocalTrack]) { data = Data(M3U.export(tracks).utf8) }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ManageSongs: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selection = Set<String>()
    @State private var confirming = false
    @State private var removal: LibraryRemoval?
    @State private var removalProgress: Progress?
    @State private var removalError: String?
    let songs: [Song]
    var playlist: Playlist? = nil
    var allowsLibraryRemoval = false

    var body: some View {
        let songs = allowsLibraryRemoval ? store.songs : self.songs
        let ids = Set(songs.map(\.id))
        let selected = songs.filter { selection.contains($0.id) }
        NavigationStack {
            List(songs, selection: $selection) { song in
                VStack(alignment: .leading) {
                    Text(song.title).lineLimit(1)
                    SongMetadataLine(song: song).font(.caption).foregroundStyle(.secondary)
                }
                .tag(song.id)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(countedSongs(selected.count))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selection == ids ? L("Deselect All") : L("Select All")) {
                        selection = selection == ids ? [] : ids
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Menu {
                        Button("New Playlist…", systemImage: "plus") {
                            dismiss()
                            store.requestNewPlaylist(songs: selected)
                        }
                        ForEach(store.playlists.reversed()) { target in
                            Button(target.name) {
                                store.addToPlaylist(selected, target)
                                dismiss()
                            }
                        }
                    } label: {
                        Label("Add to Playlist", systemImage: "music.note.list")
                    }
                    .disabled(selected.isEmpty)
                    Spacer()
                    let remove = !selected.isEmpty && selection.isSubset(of: store.favoriteIDs)
                    Button(remove ? L("Remove from Favorites") : L("Add to Favorites"),
                           systemImage: remove ? "heart.slash" : "heart") {
                        if store.setFavorite(!remove, songs: selected) { dismiss() }
                    }
                    .disabled(selected.isEmpty || store.playlistsLocked)
                    if playlist != nil {
                        Spacer()
                        Button("Remove from Playlist", systemImage: "minus.circle") { confirming = true }
                            .disabled(selected.isEmpty)
                    } else if allowsLibraryRemoval {
                        Spacer()
                        Button("Remove from MeloRoam", systemImage: "trash", role: .destructive) {
                            guard let index = store.library?.index,
                                let plan = LibraryRemoval(ids: selection, index: index)
                            else {
                                removalError = L("The library changed. Review the songs and try again.")
                                return
                            }
                            removal = plan
                        }
                        .tint(.red)
                        .disabled(selected.isEmpty || store.libraryBusy)
                        .accessibilityIdentifier("library.removeSelected")
                    }
                }
            }
            .confirmationDialog("Remove from Playlist", isPresented: $confirming, titleVisibility: .visible) {
                if let playlist {
                    Button(L("Remove from \(playlist.name)")) {
                        store.removeSelectedSongs(selection, from: playlist)
                        dismiss()
                    }
                }
            } message: {
                Text("The songs stay in your library.")
            }
        }
        .onChange(of: ids) { _, updated in selection.formIntersection(updated) }
        .interactiveDismissDisabled(removalProgress != nil)
        .disabled(removalProgress != nil)
        .overlay {
            if let progress = removalProgress {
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
        .alert(
            L("Remove \(countedSongs(removal?.tracks.count ?? 0)) from MeloRoam?"),
            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
            presenting: removal
        ) { plan in
            Button(L("Remove \(countedSongs(plan.tracks.count))"), role: .destructive) {
                performRemoval(plan)
            }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text(removalMessage(plan))
        }
        .alert(
            "Remove from MeloRoam",
            isPresented: Binding(get: { removalError != nil }, set: { if !$0 { removalError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(removalError ?? "")
        }
    }

    private func removalMessage(_ plan: LibraryRemoval) -> String {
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

    private func performRemoval(_ plan: LibraryRemoval) {
        let progress = Progress(totalUnitCount: Int64(plan.tracks.count))
        removalProgress = progress
        Task {
            defer { removalProgress = nil }
            do {
                let removed = try await store.removeLibrarySongs(plan, progress: progress)
                if removed.count == plan.tracks.count {
                    dismiss()
                } else {
                    selection = Set(plan.tracks.map(\.id)).subtracting(removed)
                    removalError = L(
                        "Removed \(removed.count) of \(plan.tracks.count). Failed songs remain selected.")
                }
            } catch {
                removalError = L("The library changed. Review the songs and try again.")
            }
        }
    }
}
