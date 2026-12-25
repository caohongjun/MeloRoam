import SwiftUI
import MeloRoamCore

enum LibraryCategory: String {
    case albums, artists, songs
    var title: String {
        switch self {
        case .albums: L("Albums")
        case .artists: L("Artists")
        case .songs: L("Songs")
        }
    }
}

/// Keep onboarding for an empty library and put listening first once music is available.
struct LibraryHomeView: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @Environment(AppStore.self) private var store
    @State private var showImportTip = false
    @State private var showFolderTip = false
    @State private var showGoogleDriveGuide = false
    @State private var shouldOpenGoogleDriveFiles = false
    @State private var unlinkingFolder: LinkedFolder?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                ForEach(store.deferredImports) { batch in
                    CarbonCard(padding: Theme.Spacing.gutterLG) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                            Text(L("Pending import: \(countedSongs(batch.files.count))"))
                                .font(Theme.Typography.titleMd).foregroundStyle(theme.onSurface)
                            Text("Your selection is kept until you quit MeloRoam.")
                                .font(Theme.Typography.labelMd).foregroundStyle(theme.onSurfaceVariant)
                            Button(store.canImportNewTrack ? L("Continue") : L("Upgrade to Pro")) {
                                store.resumeImport(batch)
                            }
                            .font(Theme.Typography.labelLg).foregroundStyle(theme.accent)
                            .disabled(store.libraryBusy)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let quotaWarning = store.backgroundQuotaWarning, !store.pro.isPro {
                    backgroundQuotaBanner(quotaWarning)
                }

                if !store.isLibraryLoaded {
                    ProgressView()
                        .tint(theme.accent)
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
                    emptyLibraryCard
                        .padding(.top, Theme.Spacing.gutterLG)
                } else {
                    let recent = store.recentlyPlayedSongs
                    if !recent.isEmpty { recentlyPlayedSection(recent) }
                    if !store.recentAlbums.isEmpty {
                        recentlyAddedSection
                    }
                    collectionSection
                    if !store.linkedFolders.isEmpty {
                        foldersSection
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
        .alert("Formats", isPresented: $showImportTip) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("MP3, AAC, M4A, ALAC, FLAC, WAV, AIFF, Ogg Vorbis / Opus. Covers & LRC lyrics extracted automatically.")
        }
        .confirmationDialog(
            "Unlink “\(unlinkingFolder?.name ?? "")”?",
            isPresented: Binding(get: { unlinkingFolder != nil }, set: { if !$0 { unlinkingFolder = nil } }),
            titleVisibility: .visible, presenting: unlinkingFolder
        ) { folder in
            Button("Unlink Folder", role: .destructive) { store.unlinkFolder(folder.id) }
        } message: { _ in
            Text("Its songs are removed from MeloRoam and from your playlists. The files stay in the folder.")
        }
        .sheet(isPresented: $showGoogleDriveGuide, onDismiss: {
            guard shouldOpenGoogleDriveFiles else { return }
            shouldOpenGoogleDriveFiles = false
            store.requestImportFiles()
        }) {
            GoogleDriveImportGuideSheet {
                shouldOpenGoogleDriveFiles = true
                showGoogleDriveGuide = false
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Text("Library")
                .font(Theme.Typography.displayLgMobile)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !store.pro.isPro {
                ProEntryBadge { store.pro.presentPaywall(.manualUpgrade) }
            }
            if !store.songs.isEmpty {
                CarbonIconButton(
                    systemName: "arrow.triangle.2.circlepath",
                    accessibilityLabel: "Refresh all folders", size: 44
                ) {
                    Task { await store.refreshLibraryFromDisk() }
                }
                .disabled(store.libraryBusy)
                importMenu
            }
        }
    }

    private var importMenu: some View {
        Menu {
            Section {
                Button("Import Files", systemImage: "doc.on.doc") { store.requestImportFiles() }
                Button("Import Folder", systemImage: "folder") { store.requestImportFolder() }
                Button("Link Folder", systemImage: "folder.badge.plus") { store.requestLinkFolder() }
            }
            Section {
                NavigationLink(value: LibraryImportRoute.wiFi) { Label("Wi-Fi Transfer", systemImage: "wifi") }
                NavigationLink(value: LibraryImportRoute.url) { Label("Import from URL", systemImage: "link") }
                NavigationLink(value: LibraryImportRoute.appleMusic) { Label("Apple Music", systemImage: "music.note") }
                Button("Google Drive", systemImage: "externaldrive") {
                    showGoogleDriveGuide = true
                }
                NavigationLink(value: LibraryImportRoute.cloud(.dropbox)) {
                    Label("Dropbox", systemImage: "shippingbox")
                }
            }
            Button("Formats", systemImage: "info.circle") { showImportTip = true }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.inverseOnSurface)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.accent))
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Import Local Music")
        .disabled(store.libraryBusy)
    }

    private var emptyLibraryCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
            VStack(spacing: Theme.Spacing.gutterLG) {
                vinylBrandEmblem

                VStack(spacing: Theme.Spacing.gutterSM) {
                    Text("Your music starts here.")
                        .font(Theme.Typography.headlineMd)
                        .foregroundStyle(theme.onSurface)
                        .multilineTextAlignment(.center)
                    Text("Import local audio files or link a music folder to listen offline.")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 280)

                VStack(spacing: Theme.Spacing.gutterMD) {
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
                                    .font(.system(size: 16, weight: .semibold))
                                Text("Import Local Music")
                            }
                        }
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .padding(.horizontal, Theme.Spacing.gutterXL)
                        .background(Capsule().fill(theme.accent))
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.libraryBusy)

                    Button {
                        store.requestImportFolder()
                    } label: {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 15, weight: .semibold))
                            Text("Import Folder")
                        }
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.onSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .padding(.horizontal, Theme.Spacing.gutterXL)
                        .background(Capsule().fill(theme.surfaceContainerHigh))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.libraryBusy)

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Button {
                            store.requestLinkFolder()
                        } label: {
                            emptyLibraryActionTile(
                                systemName: "folder.badge.plus",
                                title: "Link a Folder",
                                subtitle: "iCloud · On Device"
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)

                        NavigationLink(value: LibraryImportRoute.wiFi) {
                            emptyLibraryActionTile(
                                systemName: "wifi",
                                title: "Wi-Fi Transfer",
                                subtitle: "From your computer"
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Button {
                            showGoogleDriveGuide = true
                        } label: {
                            emptyLibraryCloudTile(
                                provider: .googleDrive,
                                title: "Google Drive",
                                subtitle: "Import via Files"
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)

                        NavigationLink(value: LibraryImportRoute.cloud(.dropbox)) {
                            emptyLibraryCloudTile(provider: .dropbox, title: "Dropbox")
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        NavigationLink(value: LibraryImportRoute.url) {
                            emptyLibraryActionTile(
                                systemName: "link",
                                title: "Import from URL",
                                subtitle: "Paste direct audio links"
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)

                        NavigationLink(value: LibraryImportRoute.appleMusic) {
                            VStack(spacing: Theme.Spacing.gutterSM) {
                                AppleMusicIconBadge(size: 32, cornerRadius: Theme.Radius.sm + 2)
                                VStack(spacing: 3) {
                                    Text(verbatim: "Apple Music")
                                        .font(Theme.Typography.labelLg)
                                        .foregroundStyle(theme.onSurface)
                                        .multilineTextAlignment(.center)
                                    Text("Import from your music library")
                                        .font(Theme.Typography.labelSm)
                                        .foregroundStyle(theme.onSurfaceVariant)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.vertical, Theme.Spacing.gutterMD)
                            .padding(.horizontal, Theme.Spacing.gutterSM)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                                    .fill(theme.surfaceContainerHigh)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                Divider()
                    .overlay(theme.outlineVariant)

                HStack(spacing: Theme.Spacing.gutterMD) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(theme.onSurfaceVariant)
                    Text("You can also share audio files from other apps to MeloRoam.")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("MP3 · AAC · M4A · ALAC · FLAC · WAV · AIFF · Ogg Vorbis / Opus")
                    .font(Theme.Typography.monoMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .padding(.top, Theme.Spacing.gutterXS)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.gutterSM)
        }
    }

    private func emptyLibraryActionTile(
        systemName: String,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey
    ) -> some View {
        VStack(spacing: Theme.Spacing.gutterSM) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(height: 24)
            VStack(spacing: 3) {
                Text(title)
                    .font(Theme.Typography.labelLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(Theme.Typography.labelSm)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .padding(.horizontal, Theme.Spacing.gutterSM)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(theme.surfaceContainerHigh)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }

    private func emptyLibraryCloudTile(
        provider: CloudProvider,
        title: String,
        subtitle: LocalizedStringKey = "Connect and import"
    ) -> some View {
        VStack(spacing: Theme.Spacing.gutterSM) {
            CloudProviderIconBadge(provider: provider, size: 32, cornerRadius: Theme.Radius.sm + 2)
            VStack(spacing: 3) {
                Text(verbatim: title)
                    .font(Theme.Typography.labelLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(Theme.Typography.labelSm)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .padding(.horizontal, Theme.Spacing.gutterSM)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(theme.surfaceContainerHigh)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }

    private var vinylBrandEmblem: some View {
        Image("VinylRecordPlaceholder")
            .resizable()
            .scaledToFill()
            .frame(width: 80, height: 80)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }

    private func recentlyPlayedSection(_ songs: [Song]) -> some View {
        let columnSpacing = Theme.Spacing.gutterSM
        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            Text("Recently Played")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(
                    rows: Array(repeating: GridItem(.fixed(60), spacing: 8), count: min(2, songs.count)),
                    spacing: columnSpacing
                ) {
                    ForEach(songs.enumerated(), id: \.element.id) { index, song in
                        Button {
                            store.player.playRow(songs, at: index)
                            store.player.expanded = true
                        } label: {
                            HStack(spacing: Theme.Spacing.gutterSM) {
                                ArtworkView(id: song.coverArt, size: 160, waveformMeter: interface.artworkMeter(for: song))
                                    .frame(width: 52, height: 52)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title)
                                        .font(Theme.Typography.titleMd)
                                        .foregroundStyle(theme.onSurface)
                                    SongMetadataLine(song: song)
                                        .font(Theme.Typography.labelMd)
                                        .foregroundStyle(theme.onSurfaceVariant)
                                }
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(height: 60)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                guard songs.count > 2 else { return min(width, 252) }
                                return min(204, max(160, (width - columnSpacing) / 2))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { FavoriteAction(song: song) }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func backgroundQuotaBanner(_ message: String) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(theme.accent)
                Text(message)
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Upgrade") {
                    store.pro.presentPaywall(.songLimit) {
                        Task { await store.rescanLinkedFolders(minimumInterval: 0) }
                    }
                }
                .font(Theme.Typography.labelMd)
                .foregroundStyle(theme.inverseOnSurface)
                .padding(.horizontal, Theme.Spacing.gutterMD)
                .padding(.vertical, 6)
                .background(Capsule().fill(theme.inverseSurface))
                .buttonStyle(.plain)
            }
        }
    }

    private var recentlyAddedSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recently Added")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink {
                    RecentlyAddedAlbumsView()
                } label: {
                    Text("View All")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }

            // Full-bleed so the row can scroll past the page margin; the first card still lines up
            // with the section title.
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Theme.Spacing.gutterMD) {
                    ForEach(store.recentAlbums) { album in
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
                                        Text(albumSubtitle(album))
                                            .font(Theme.Typography.labelMd)
                                            .foregroundStyle(theme.onSurfaceVariant)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(width: 168)
                        .contextMenu {
                            SongCollectionActions(
                                songs: store.album(album.id)?.songs ?? album.songs,
                                source: .album(album.id)
                            )
                        } preview: {
                            AlbumPreview(album: album).environment(store).environment(\.appTheme, theme)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.vertical, 1)
            }
            .padding(.horizontal, -Theme.Spacing.pageMargin)
        }
    }

    private func albumSubtitle(_ album: Album) -> String {
        if let suffix = album.songs.first?.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            return "\(album.artistName) · \(suffix.uppercased())"
        }
        return album.artistName
    }

    private var collectionSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterXS) {
            HStack {
                Text("Your Collection")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !store.pendingOrganization.isEmpty {
                    OrganizationLink(compact: true)
                }
            }
            .frame(minHeight: 44)

            CarbonGroupedList {
                collectionRow(.songs, symbol: "music.note", count: store.songs.count)
                Divider().overlay(theme.outlineVariant)
                collectionRow(.albums, symbol: "opticaldisc", count: store.albums.count)
                Divider().overlay(theme.outlineVariant)
                collectionRow(.artists, symbol: "person.2", count: store.artists.count)
                Divider().overlay(theme.outlineVariant)
                foldersCollectionRow
            }
        }
    }

    private func collectionRow(_ category: LibraryCategory, symbol: String, count: Int) -> some View {
        NavigationLink(value: category) {
            collectionRowLabel(title: category.title, symbol: symbol, count: count)
        }
        .buttonStyle(.plain)
    }

    private var foldersCollectionRow: some View {
        NavigationLink(value: LibraryFoldersRoute()) {
            collectionRowLabel(title: L("Folders"), symbol: "folder", count: store.folderRootItemCount)
        }
        .buttonStyle(.plain)
    }

    private func collectionRowLabel(title: String, symbol: String, count: Int) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: 24)
            Text(title)
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.onSurface)
            Spacer()
            HStack(spacing: Theme.Spacing.gutterSM) {
                Text("\(count)")
                    .font(Theme.Typography.monoMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .contentShape(Rectangle())
    }

    private var foldersSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack {
                Text("Folders")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    withAnimation(Theme.Motion.stateChange) {
                        showFolderTip.toggle()
                    }
                } label: {
                    Image(systemName: "info")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(theme.surfaceContainer))
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Folder unlinking info")
            }

            if showFolderTip {
                Text("Unlinking a folder removes it from MeloRoam without deleting your original files.")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .padding(Theme.Spacing.gutterMD)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .fill(theme.surfaceContainerHigh)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .strokeBorder(theme.outlineVariant, lineWidth: 1)
                    }
            }

            CarbonGroupedList {
                ForEach(Array(store.linkedFolders.enumerated()), id: \.element.id) { index, folder in
                    if index > 0 {
                        Divider().overlay(theme.outlineVariant)
                    }
                    folderRow(folder)
                }
            }
        }
    }

    private func folderRow(_ folder: LinkedFolder) -> some View {
        let available = store.isFolderAvailable(folder.id)
        let count = store.songCount(inFolder: folder.id)
        return HStack(spacing: Theme.Spacing.gutterMD) {
            Image(systemName: available ? "folder.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(available ? theme.accent : Theme.warning)
                .frame(width: 24)
            Text(folder.name)
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.gutterSM)
            HStack(spacing: Theme.Spacing.gutterSM) {
                Text("\(count)")
                    .font(Theme.Typography.monoMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .monospacedDigit()
                Button {
                    if available {
                        store.rescanFolder(folder.id)
                    } else {
                        store.requestLinkFolder(reconnecting: folder.id)
                    }
                } label: {
                    Text(available ? "Rescan" : "Reconnect")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurface)
                        .padding(.horizontal, Theme.Spacing.gutterMD)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(theme.surfaceContainerHigh))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(store.libraryBusy)
            }
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .contextMenu {
            if available {
                Button("Rescan", systemImage: "arrow.clockwise") { store.rescanFolder(folder.id) }
            } else {
                Button("Reconnect…", systemImage: "link") { store.requestLinkFolder(reconnecting: folder.id) }
            }
            if !folder.hidden.isEmpty {
                Button("Show Removed Songs", systemImage: "eye") {
                    Task { await store.showHiddenSongs(inFolder: folder.id) }
                }
            }
            Button("Unlink", systemImage: "folder.badge.minus", role: .destructive) {
                unlinkingFolder = folder
            }
        }
    }
}

struct RecentlyAddedAlbumsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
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
                        Text("Recently Added")
                            .font(Theme.Typography.headlineMd)
                            .foregroundStyle(theme.onSurface)
                        Text(
                            store.recentAlbums.count == 1
                                ? L("1 Album · Local Library")
                                : L("\(store.recentAlbums.count) Albums · Local Library")
                        )
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(theme.onSurfaceVariant)
                    }
                    Spacer()
                }

                if store.recentAlbums.isEmpty {
                    LibraryEmptyState(
                        title: "No albums yet", symbol: "square.stack",
                        message: "Import songs from Files and they’ll appear here, grouped by album.")
                        .padding(.top, 36)
                } else {
                    carbonAlbumGrid(albums: store.recentAlbums)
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

    private func carbonAlbumGrid(albums: [Album]) -> some View {
        LazyVGrid(
            columns: Theme.albumColumns,
            spacing: Theme.Spacing.gutterMD
        ) {
            ForEach(albums) { album in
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
                                Text(albumSubtitle(album))
                                    .font(Theme.Typography.labelMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    SongCollectionActions(
                        songs: store.album(album.id)?.songs ?? album.songs,
                        source: .album(album.id)
                    )
                } preview: {
                    AlbumPreview(album: album).environment(store).environment(\.appTheme, theme)
                }
            }
        }
    }

    private func albumSubtitle(_ album: Album) -> String {
        if let suffix = album.songs.first?.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            return "\(album.artistName) · \(suffix.uppercased())"
        }
        return album.artistName
    }
}

/// The full list of albums, artists or songs, opened from the Library tab (12_all_songs / 13_albums).
struct LibraryView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    let category: LibraryCategory
    @State private var managing = false
    private var albums: [Album] { store.albums }
    private var songs: [Song] { store.songs }
    private var isEmpty: Bool {
        switch category {
        case .albums: albums.isEmpty
        case .artists: store.artists.isEmpty
        case .songs: songs.isEmpty
        }
    }

    private var headerSubtitle: String {
        switch category {
        case .songs:
            return SongSummary.text(count: songs.count, seconds: store.totalSongsDuration)
        case .albums:
            return albums.count == 1
                ? L("1 Album · Local Library")
                : L("\(albums.count) Albums · Local Library")
        case .artists:
            return store.artists.count == 1
                ? L("1 Artist · Local Library")
                : L("\(store.artists.count) Artists · Local Library")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                if isEmpty {
                    emptyState
                        .padding(.top, 36)
                } else {
                    content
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
        .sheet(isPresented: $managing) { ManageSongs(songs: songs, allowsLibraryRemoval: true) }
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
                Text(category.title)
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(headerSubtitle)
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
            if category == .songs && !songs.isEmpty {
                CarbonIconButton(systemName: "checkmark.circle", accessibilityLabel: "Select Songs", size: 44) {
                    managing = true
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch category {
        case .albums:
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        ForEach([AlbumOrder.newest, .alphabeticalByName]) { order in
                            let active = store.albumOrder == order
                            let reversedName = active && order == .alphabeticalByName && store.albumSortReversed
                            sortChip(
                                title: reversedName ? L("Z–A") : order.localizedTitle,
                                active: active,
                                descending: (order == .newest) != store.albumSortReversed
                            ) {
                                withAnimation(Theme.Motion.stateChange) { store.selectAlbumOrder(order) }
                            }
                            .accessibilityValue(active ? albumDirection(order) : "")
                        }
                    }
                }

                LazyVGrid(
                    columns: Theme.albumColumns,
                    spacing: Theme.Spacing.gutterMD
                ) {
                    ForEach(albums) { album in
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
                                        Text(albumSubtitle(album))
                                            .font(Theme.Typography.labelMd)
                                            .foregroundStyle(theme.onSurfaceVariant)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SongCollectionActions(
                                songs: store.album(album.id)?.songs ?? album.songs,
                                source: .album(album.id)
                            )
                        } preview: {
                            AlbumPreview(album: album).environment(store).environment(\.appTheme, theme)
                        }
                    }
                }
            }

        case .artists:
            let firstArtistID = store.artists.first?.id
            CarbonGroupedList(lazy: true) {
                ForEach(store.artists) { artist in
                    if artist.id != firstArtistID { Divider().overlay(theme.outlineVariant) }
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

        case .songs:
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    ListPlayControls(songs: songs, source: .allSongs)
                    OrganizationLink()

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            ForEach([SongSortOrder.recentlyAdded, .title, .artist, .album, .duration]) { order in
                                let active = store.songOrder == order
                                let direction =
                                    store.songSortReversed ? order.localizedReverseLabel : order.localizedForwardLabel
                                sortChip(
                                    title: order.localizedTitle,
                                    active: active,
                                    descending: (order == .recentlyAdded) != store.songSortReversed
                                ) {
                                    withAnimation(Theme.Motion.stateChange) { store.selectSongOrder(order) }
                                }
                                .accessibilityValue(active ? direction : "")
                            }
                        }
                    }
                }

                let firstSongID = songs.first?.id
                CarbonGroupedList(lazy: true) {
                    ForEach(songs) { song in
                        VStack(spacing: 0) {
                            if song.id != firstSongID { Divider().overlay(theme.outlineVariant) }
                            allSongsRow(song: song)
                        }
                    }
                }
            }
        }
    }

    private func albumDirection(_ order: AlbumOrder) -> String {
        let field: SongSortOrder = order == .newest ? .recentlyAdded : .title
        return store.albumSortReversed ? field.localizedReverseLabel : field.localizedForwardLabel
    }

    private func sortChip(title: String, active: Bool, descending: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if active {
                    Image(systemName: descending ? "arrow.down" : "arrow.up").accessibilityHidden(true)
                }
            }
            .font(Theme.Typography.labelMd)
            .foregroundStyle(active ? theme.accent : theme.onSurfaceVariant)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(active ? theme.surfaceContainerHigh : theme.surfaceContainer))
            .overlay(
                Capsule().strokeBorder(active ? theme.accent : theme.outlineVariant, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func allSongsRow(song: Song) -> some View {
        let isPlaying = interface.current?.id == song.id

        return HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                let index = songs.firstIndex(where: { $0.id == song.id }) ?? 0
                player.playRow(songs, at: index, source: .allSongs)
                // Playing a song opens its page.
                store.player.expanded = true
            } label: {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    ArtworkView(id: song.coverArt, size: 128, waveformMeter: interface.artworkMeter(for: song))
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurface)
                            .lineLimit(1)
                        SongMetadataLine(song: song, detail: song.suffix?.uppercased())
                            .font(Theme.Typography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurfaceVariant)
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

    private func albumSubtitle(_ album: Album) -> String {
        if let suffix = album.songs.first?.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            return "\(album.artistName) · \(suffix.uppercased())"
        }
        return album.artistName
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

private struct GoogleDriveImportGuideSheet: View {
    @Environment(\.appTheme) private var theme
    let onOpenPicker: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterLG) {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    CloudProviderIconBadge(provider: .googleDrive, size: 44, cornerRadius: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Import from Google Drive")
                            .font(Theme.Typography.titleLg)
                            .foregroundStyle(theme.onSurface)
                        Text("Use the iOS Files picker—no sign-in required.")
                            .font(Theme.Typography.labelSm)
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                }

                CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                        stepRow(
                            number: "1",
                            text: "Install and sign in to the Google Drive app on your iPhone."
                        )
                        stepRow(
                            number: "2",
                            text: "Tap the button below, then tap Browse in the top-left corner and choose Google Drive (if hidden, tap ··· → Edit to enable it)."
                        )
                        stepRow(
                            number: "3",
                            text: "Select one or more audio files to import for offline playback."
                        )
                    }
                }

                Button {
                    onOpenPicker()
                } label: {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Open Files Picker")
                    }
                    .font(Theme.Typography.labelLg)
                    .foregroundStyle(theme.inverseOnSurface)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.gutterXL)
        }
        .scrollIndicators(.never)
        .pageBackground()
    }

    private func stepRow(number: String, text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.gutterSM) {
            Text(verbatim: number)
                .font(Theme.Typography.labelSm)
                .foregroundStyle(theme.accent)
                .frame(width: 22, height: 22)
                .background(Circle().fill(theme.accent.opacity(0.14)))
            Text(text)
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
