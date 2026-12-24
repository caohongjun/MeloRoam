import SwiftUI
import MeloRoamCore

extension EnvironmentValues {
    /// Pushes an album onto the surrounding `AlbumNavigationStack`, for menu items such as "Go to Album".
    @Entry var openAlbum: ((Album) -> Void)? = nil
}

/// A library page requested from outside a tab's navigation stack.
enum LibraryPage: Hashable {
    case album(Album)
    case artist(Artist)
    case songs
}

/// Value-based routes stay in the same path even when the first import replaces the empty library UI.
enum LibraryImportRoute: Hashable {
    case url, wiFi, appleMusic
    case cloud(CloudProvider)
}

struct ImportPageVisible: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// A tab's navigation stack, with stable routes for opening albums from menus and pages the
/// player asks for (see `AppStore.pageRequest`).
struct AlbumNavigationStack<Root: View>: View {
    @Environment(AppStore.self) private var store
    @State private var path = NavigationPath()
    /// Whether this stack's tab is showing with the player closed, so a requested page slides in
    /// where it can be seen.
    var isActive: Bool
    var isLibraryTab = false
    @ViewBuilder var root: Root

    var body: some View {
        NavigationStack(path: $path) {
            root.navigationDestination(for: Album.self) { AlbumDetailView(album: $0) }
                .navigationDestination(for: Artist.self) { ArtistDetailView(artist: $0) }
                .navigationDestination(for: LibraryCategory.self) { LibraryView(category: $0) }
                .navigationDestination(for: LibraryFoldersRoute.self) { _ in FoldersView() }
                .navigationDestination(for: LibraryImportRoute.self) { route in
                    Group {
                        switch route {
                        case .url: URLImportView()
                        case .wiFi: WiFiTransferView()
                        case .appleMusic: AppleMusicImportView()
                        case .cloud(let provider): CloudImportView(provider: provider)
                        }
                    }
                    .preference(key: ImportPageVisible.self, value: true)
                }
        }
        .environment(\.openAlbum) { path.append($0) }
        .onChange(of: store.pageRequest, initial: true) { openRequestedPage() }
        .onChange(of: isActive) { openRequestedPage() }
    }

    private func openRequestedPage() {
        guard isActive, let page = store.pageRequest else { return }
        if case .songs = page, !isLibraryTab { return }
        store.pageRequest = nil
        switch page {
        case .album(let album): path.append(album)
        case .artist(let artist): path.append(artist)
        case .songs: path = NavigationPath([LibraryCategory.songs])
        }
    }
}

struct ViewImportedSongsButton: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let songIDs: [String]

    var body: some View {
        Button {
            store.presentedImport = ImportReceipt(songIDs: songIDs)
        } label: {
            Text("View This Import")
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.inverseOnSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.plain)
        OrganizationLink(importedIDs: songIDs)
    }
}

/// A sheet leaves the underlying completion screen and its retry actions in place.
struct ImportedSongsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var ready = false
    let receipt: ImportReceipt

    var body: some View {
        if receipt.organize {
            NavigationStack {
                BatchEditorView(scope: .pending(receipt.songIDs))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }.disabled(store.savingBatch)
                        }
                    }
            }
        } else {
            importList
        }
    }

    private var importList: some View {
        let songs = store.importedSongs(receipt.songIDs)
        return NavigationStack {
            List {
                if !ready {
                    ProgressView()
                } else if songs.isEmpty {
                    ContentUnavailableView("No songs in this list", systemImage: "music.note.list")
                } else {
                    OrganizationLink(importedIDs: receipt.songIDs)
                        .listRowBackground(theme.surfaceContainer)
                    Section {
                        ForEach(songs.enumerated(), id: \.element.id) { index, song in
                            SongRow(song: song) {
                                store.player.playRow(songs, at: index)
                            }
                        }
                    } header: {
                        Text(SongSummary.text(songs))
                    }
                    .listRowBackground(theme.surfaceContainer)
                }
                if !receipt.failedFiles.isEmpty {
                    Button(L("Retry Failed (\(receipt.failedFiles.count))")) {
                        dismiss()
                        Task { await store.retryFailedFiles(receipt) }
                    }
                }
            }
            .navigationTitle("This Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
            }
            .pageBackground(reservesBottomChrome: false)
        }
        .songPrompts()
        .task {
            await store.finishImportBatch()
            ready = true
        }
        .onChange(of: store.pageRequest) { _, page in
            if page != nil { dismiss() }
        }
    }
}

/// The long-press preview: a large cover with its details on a raised card, like the TV app.
struct AlbumPreview: View {
    @Environment(\.appTheme) private var theme
    let album: Album
    private var details: String {
        [album.year.map(String.init), album.genre].compactMap { $0 }.joined(separator: " · ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ArtworkView(id: album.coverArt, size: 600, cornerRadius: 10)
                .frame(width: 268, height: 268).padding(.bottom, 10)
            Text(album.name).font(.title3).foregroundStyle(.white).lineLimit(2)
            Text(album.artistName).font(.body).foregroundStyle(theme.secondary).lineLimit(1)
            if !details.isEmpty {
                Text(details).font(.subheadline).foregroundStyle(theme.secondary).lineLimit(1)
            }
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .background(Color(white: 0.12))
        .environment(\.colorScheme, .dark)
    }
}
