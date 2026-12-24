import SwiftUI
import UniformTypeIdentifiers
import MeloRoamCore

struct PlaylistTools: View {
    @Environment(\.appTheme) private var theme
    var body: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            toolLink("Recently added", systemName: "clock") {
                AutomaticPlaylist(ranked: false)
            }
            toolLink("Most Played", systemName: "chart.bar") {
                AutomaticPlaylist(ranked: true)
            }
        }
    }

    private func toolLink<Destination: View>(
        _ title: LocalizedStringKey, systemName: String, @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceContainer))
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

struct PlaylistsMenu: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @State private var importing = false
    @State private var reading = false
    @State private var review: PlaylistImport?

    var body: some View {
        Menu {
            Button("Import M3U", systemImage: "square.and.arrow.down") { importing = true }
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
        .disabled(reading || store.playlistsLocked)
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

private struct AutomaticPlaylist: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let ranked: Bool
    var body: some View {
        let songs = ranked ? store.mostPlayedSongs : store.recentlyAddedSongs
        List {
            if ranked {
                Text("A play counts after 30 seconds or half a track, whichever comes first.")
                    .font(.footnote).foregroundStyle(theme.secondary)
            }
            if songs.isEmpty {
                ContentUnavailableView("No songs in this list", systemImage: "music.note.list")
            } else {
                ListPlayControls(songs: songs, source: nil)
                ForEach(songs.enumerated(), id: \.element.id) { index, song in
                    HStack {
                        if ranked {
                            VStack(spacing: 2) {
                                Text("#\(index+1)").font(.headline)
                                Text(L("\(store.playCounts[song.id]) plays")).font(.caption2)
                            }
                            .monospacedDigit().foregroundStyle(theme.accent)
                        }
                        SongRow(song: song) { store.player.playRow(songs, at: index) }
                    }
                }
            }
        }
        .navigationTitle(ranked ? L("Most Played") : L("Recently added"))
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground()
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
    let songs: [Song]
    var playlist: Playlist? = nil

    var body: some View {
        let ids = Set(songs.map(\.id))
        let selected = songs.filter { selection.contains($0.id) }
        NavigationStack {
            List(songs, selection: $selection) { song in
                VStack(alignment: .leading) {
                    Text(song.title).lineLimit(1)
                    Text(song.artistName).font(.caption).foregroundStyle(.secondary)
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
                    if playlist != nil {
                        Spacer()
                        Button("Remove from Playlist", systemImage: "minus.circle") { confirming = true }
                            .disabled(selected.isEmpty)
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
    }
}
