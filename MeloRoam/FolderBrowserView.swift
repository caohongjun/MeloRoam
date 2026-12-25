import SwiftUI
import MeloRoamCore

/// Route from the Library's Folders category row.
struct LibraryFoldersRoute: Hashable {}

private struct FolderRootItem: Identifiable {
    let id: String
    let name: String
    let destination: FolderDestination
    let symbol: String
}

/// The top level of the Folders category: imported folder roots and the virtual Unsorted directory.
struct FoldersView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    private var roots: [FolderRootItem] {
        var items = store.folderRoots.map {
            FolderRootItem(
                id: $0.id, name: $0.name, destination: .folder($0.id), symbol: "folder.fill")
        }
        if store.hasUnsortedSongs {
            items.append(
                FolderRootItem(
                    id: LibraryFolder.unsortedID, name: L("Unsorted"), destination: .unsorted, symbol: "tray.full"))
        }
        return items.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    var body: some View {
        let items = roots
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                if items.isEmpty {
                    LibraryEmptyState(
                        title: "No folders yet", symbol: "folder",
                        message: "Import a folder to browse and play its music by directory.",
                        importsFolder: true
                    )
                    .padding(.top, 36)
                } else {
                    CarbonGroupedList(lazy: true) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { Divider().overlay(theme.outlineVariant) }
                            FolderRow(name: item.name, destination: item.destination, symbol: item.symbol)
                        }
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
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back to library",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Folders"))
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(SongSummary.text(count: store.songs.count, seconds: store.totalSongsDuration))
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A directory page: direct subfolders first, then its direct songs. Each level pushes onto the
/// library navigation stack, so the back button returns to the parent directory.
struct FolderDetailView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    let destination: FolderDestination

    private var children: [LibraryFolder] { store.childFolders(of: destination) }
    private var directSongs: [Song] { store.directSongs(in: destination) }
    private var count: Int { store.folderSongCount(destination) }

    var body: some View {
        let children = self.children
        let songs = self.directSongs
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                FolderPlayControls(destination: destination, isEmpty: count == 0)
                if count > 0 {
                    NavigationLink {
                        BatchEditorView(scope: .folder(destination))
                    } label: {
                        Label("Batch Edit Tags", systemImage: "tag")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.accent)
                            .frame(minHeight: 44)
                    }
                }

                if children.isEmpty && songs.isEmpty {
                    ContentUnavailableView {
                        Label("Empty Folder", systemImage: "folder")
                    } description: {
                        Text("This folder has no songs.")
                    }
                    .padding(.top, 36)
                } else {
                    CarbonGroupedList(lazy: true) {
                        ForEach(Array(children.enumerated()), id: \.element.id) { index, folder in
                            if index > 0 { Divider().overlay(theme.outlineVariant) }
                            FolderRow(name: folder.name, destination: .folder(folder.id), symbol: "folder.fill")
                        }
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            if index > 0 || !children.isEmpty { Divider().overlay(theme.outlineVariant) }
                            SongRow(song: song) { store.playSong(song, in: destination) }
                                .padding(.horizontal, Theme.Spacing.gutterLG)
                                .padding(.vertical, Theme.Spacing.gutterSM)
                        }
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
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(store.folderName(destination))
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(countedSongs(count))
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// One folder row with its unique recursive song count and a trailing actions menu.
private struct FolderRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let name: String
    let destination: FolderDestination
    let symbol: String

    private var count: Int { store.folderSongCount(destination) }

    var body: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            NavigationLink {
                FolderDetailView(destination: destination)
            } label: {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(1)
                        Text(countedSongs(count))
                            .font(Theme.Typography.labelSm)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .padding(.vertical, Theme.Spacing.gutterMD)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            FolderActionsMenu(destination: destination)
        }
        .padding(.leading, Theme.Spacing.gutterLG)
        .padding(.trailing, Theme.Spacing.gutterMD)
    }
}

/// Folder actions: play all, shuffle or add the whole subtree to a playlist.
private struct FolderActionsMenu: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let destination: FolderDestination
    @State private var menuFrame: CGRect = .zero

    var body: some View {
        Menu {
            Button("Play All", systemImage: "play.fill") { store.playAll(in: destination) }
            Button("Shuffle", systemImage: "shuffle") { store.shuffleFolder(destination) }
            Menu {
                AddToPlaylistItems(suggestedName: store.folderName(destination)) {
                    store.folderSubtreeSongs(destination)
                }
            } label: {
                Label("Add to Playlist", systemImage: "music.note.list")
            }
            Button("Remove from MeloRoam", systemImage: "trash", role: .destructive) {
                store.requestFolderRemoval(destination, anchor: menuFrame)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body)
                .foregroundStyle(theme.secondary)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { frame in
                    menuFrame = frame
                }
        }
        .disabled(store.folderSongCount(destination) == 0)
        .accessibilityLabel("Folder actions")
    }
}

/// Play All and Shuffle controls under a directory heading.
private struct FolderPlayControls: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let destination: FolderDestination
    let isEmpty: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                store.playAll(in: destination)
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Play All")
                        .font(Theme.Typography.labelLg)
                }
                .foregroundStyle(theme.inverseOnSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(theme.inverseSurface))
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play All")

            Button {
                store.shuffleFolder(destination)
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text("Shuffle")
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
            .accessibilityLabel("Shuffle")
        }
        .disabled(isEmpty)
        .opacity(isEmpty ? 0.5 : 1)
    }
}
