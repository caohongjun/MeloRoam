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

/// The Library tab: Carbon & Ember empty onboarding or Add -> Recently Added -> Your Collection -> Folders.
struct LibraryHomeView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @State private var showImportTip = false
    @State private var showFolderTip = false
    @State private var unlinkingFolder: LinkedFolder?

    private var isScanning: Bool {
        store.importing || store.refreshingLibrary || store.refreshingMetadata
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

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
                    addMusicCard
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
        .confirmationDialog(
            "Unlink “\(unlinkingFolder?.name ?? "")”?",
            isPresented: Binding(get: { unlinkingFolder != nil }, set: { if !$0 { unlinkingFolder = nil } }),
            titleVisibility: .visible, presenting: unlinkingFolder
        ) { folder in
            Button("Unlink Folder", role: .destructive) { store.unlinkFolder(folder.id) }
        } message: { _ in
            Text("Its songs are removed from MeloRoam and from your playlists. The files stay in the folder.")
        }
    }

    @ViewBuilder
    private var header: some View {
        if store.isLibraryLoaded && store.library != nil && store.songs.isEmpty {
            HStack {
                Text("Library")
                    .font(Theme.Typography.displayLgMobile)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
        } else {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Text("Library")
                    .font(Theme.Typography.displayLgMobile)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                CarbonIconButton(
                    systemName: "arrow.triangle.2.circlepath",
                    accessibilityLabel: "Refresh all folders",
                    size: 44
                ) {
                    Task { await store.refreshLibraryFromDisk() }
                }
                .disabled(store.libraryBusy)
            }
        }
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
                                Text("Import Music")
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

                        NavigationLink {
                            WiFiTransferView()
                        } label: {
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
                        NavigationLink(value: CloudProvider.googleDrive) {
                            emptyLibraryCloudTile(provider: .googleDrive, title: "Google Drive")
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)

                        NavigationLink(value: CloudProvider.dropbox) {
                            emptyLibraryCloudTile(provider: .dropbox, title: "Dropbox")
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        NavigationLink {
                            URLImportView()
                        } label: {
                            emptyLibraryActionTile(
                                systemName: "link",
                                title: "Import from URL",
                                subtitle: "Paste a direct audio link"
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(store.libraryBusy)

                        NavigationLink {
                            AppleMusicImportView()
                        } label: {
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

                Text("MP3 · AAC · M4A · ALAC · FLAC · WAV · AIFF")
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

    private func emptyLibraryCloudTile(provider: CloudProvider, title: String) -> some View {
        VStack(spacing: Theme.Spacing.gutterSM) {
            CloudProviderIconBadge(provider: provider, size: 32, cornerRadius: Theme.Radius.sm + 2)
            VStack(spacing: 3) {
                Text(verbatim: title)
                    .font(Theme.Typography.labelLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text("Connect and import")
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

    private var addMusicCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            HStack(alignment: .top, spacing: Theme.Spacing.gutterMD) {
                importActionTile(
                    title: "Import Files",
                    action: { store.requestImportFiles() }
                ) {
                    Circle()
                        .fill(theme.inverseSurface)
                        .frame(width: 40, height: 40)
                        .overlay {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(theme.inverseOnSurface)
                        }
                } badge: {
                    Circle()
                        .fill(theme.accent.opacity(0.15))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(theme.accent.opacity(0.30), lineWidth: 1))
                        .overlay {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                } subtitle: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "MP3 · AAC · M4A · ALAC")
                        Text(verbatim: "FLAC · WAV · AIFF")
                    }
                    .font(Theme.Typography.labelSm)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }

                importActionTile(
                    title: "Link Folder",
                    action: { store.requestLinkFolder() }
                ) {
                    Circle()
                        .fill(theme.surfaceContainerHigh)
                        .frame(width: 40, height: 40)
                        .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                        .overlay {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                } badge: {
                    Circle()
                        .fill(theme.surfaceContainerHigh)
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                        .overlay {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                } subtitle: {
                    Text("iCloud · On Device")
                        .font(Theme.Typography.labelSm)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            wifiTransferEntryRow
            googleDriveEntryRow
            urlImportEntryRow
            appleMusicEntryRow
            dropboxEntryRow

            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXS) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    if isScanning {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.accent)
                            Text(store.importProgress.isEmpty ? L("Scanning…") : store.importProgress)
                                .font(Theme.Typography.labelMd)
                                .foregroundStyle(theme.onSurface)
                                .lineLimit(1)
                        }
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Theme.success)
                            Text("Library Ready · \(countedSongs(store.songs.count))")
                                .font(Theme.Typography.labelMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: Theme.Spacing.gutterSM)

                    Button {
                        withAnimation(Theme.Motion.stateChange) {
                            showImportTip.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 14, weight: .medium))
                            Text("Formats")
                                .font(Theme.Typography.labelSm)
                        }
                        .foregroundStyle(theme.onSurfaceVariant)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Supported formats info")
                }
                .padding(.horizontal, Theme.Spacing.gutterXS)

                if isScanning {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(theme.accent)
                        .padding(.horizontal, Theme.Spacing.gutterXS)
                }
            }

            if showImportTip {
                Text("MP3, AAC, M4A, ALAC, FLAC, WAV, AIFF. Covers & LRC lyrics extracted automatically.")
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
        }
    }

    private var wifiTransferEntryRow: some View {
        importEntryRow(
            title: "Wi-Fi Transfer",
            subtitle: "Add music from your computer"
        ) {
            WiFiTransferView()
        } icon: {
            accentImportRowIcon(systemName: "wifi")
        }
    }

    private var googleDriveEntryRow: some View {
        importEntryRow(
            title: "Google Drive",
            subtitle: "Connect and import",
            value: CloudProvider.googleDrive
        ) {
            CloudProviderIconBadge(provider: .googleDrive)
        }
    }

    private var urlImportEntryRow: some View {
        importEntryRow(
            title: "Import from URL",
            subtitle: "Paste a direct audio link"
        ) {
            URLImportView()
        } icon: {
            accentImportRowIcon(systemName: "link")
        }
    }

    private var appleMusicEntryRow: some View {
        importEntryRow(
            title: "Apple Music",
            subtitle: "Import from your music library"
        ) {
            AppleMusicImportView()
        } icon: {
            AppleMusicIconBadge()
        }
    }

    private var dropboxEntryRow: some View {
        importEntryRow(
            title: "Dropbox",
            subtitle: "Connect and import",
            value: CloudProvider.dropbox
        ) {
            CloudProviderIconBadge(provider: .dropbox)
        }
    }

    private func accentImportRowIcon(systemName: String) -> some View {
        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
            .fill(theme.accentSoft)
            .frame(width: 40, height: 40)
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .strokeBorder(theme.accent.opacity(0.30), lineWidth: 1)
            }
            .overlay {
                Image(systemName: systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
    }

    private func importEntryRow<Destination: View, Icon: View>(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        @ViewBuilder destination: () -> Destination,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            importEntryRowLabel(title: title, subtitle: subtitle, icon: icon)
        }
        .buttonStyle(.plain)
        .disabled(store.libraryBusy)
    }

    private func importEntryRow<Value: Hashable, Icon: View>(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        value: Value,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        NavigationLink(value: value) {
            importEntryRowLabel(title: title, subtitle: subtitle, icon: icon)
        }
        .buttonStyle(.plain)
        .disabled(store.libraryBusy)
    }

    private func importEntryRowLabel<Icon: View>(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            icon()

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.Typography.titleMd)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Theme.Typography.labelSm)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Spacing.gutterSM)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(theme.surfaceContainer)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }

    private func importActionTile<Icon: View, Badge: View, Subtitle: View>(
        title: LocalizedStringKey,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder badge: () -> Badge,
        @ViewBuilder subtitle: () -> Subtitle
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack {
                    icon()
                    Spacer()
                    badge()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                    subtitle()
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(Theme.Spacing.gutterLG)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .fill(theme.surfaceContainer)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(store.libraryBusy)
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
                    store.pro.presentPaywall(.songLimit)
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
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack {
                Text("Your Collection")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Local Library")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
            }

            CarbonGroupedList {
                collectionRow(.songs, symbol: "music.note", count: store.songs.count)
                Divider().overlay(theme.outlineVariant)
                collectionRow(.albums, symbol: "opticaldisc", count: store.albums.count)
                Divider().overlay(theme.outlineVariant)
                collectionRow(.artists, symbol: "person.2", count: store.artists.count)
            }
        }
    }

    private func collectionRow(_ category: LibraryCategory, symbol: String, count: Int) -> some View {
        NavigationLink(value: category) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .frame(width: 24)
                Text(category.title)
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
        .buttonStyle(.plain)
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
            columns: [
                GridItem(.flexible(), spacing: Theme.Spacing.gutterMD, alignment: .top),
                GridItem(.flexible(), spacing: Theme.Spacing.gutterMD, alignment: .top),
            ],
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
            let duration = TimeLabel.localizedDuration(store.totalSongsDuration)
            return "\(countedSongs(songs.count)) · \(duration)"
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
        }
    }

    @ViewBuilder private var content: some View {
        switch category {
        case .albums:
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        ForEach([AlbumOrder.newest, .alphabeticalByName]) { order in
                            sortChip(
                                title: order.localizedTitle,
                                active: store.albumOrder == order
                            ) {
                                withAnimation(Theme.Motion.stateChange) {
                                    store.albumOrder = order
                                }
                            }
                        }
                    }
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: Theme.Spacing.gutterMD, alignment: .top),
                        GridItem(.flexible(), spacing: Theme.Spacing.gutterMD, alignment: .top),
                    ],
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

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            ForEach([SongSortOrder.recentlyAdded, .title, .artist, .album, .duration]) { order in
                                let active = store.songOrder == order
                                sortChip(
                                    title: order.localizedTitle,
                                    active: active
                                ) {
                                    withAnimation(Theme.Motion.stateChange) {
                                        if store.songOrder == order {
                                            store.songSortReversed.toggle()
                                        } else {
                                            store.songOrder = order
                                            store.songSortReversed = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                let firstSongID = songs.first?.id
                CarbonGroupedList(lazy: true) {
                    ForEach(songs) { song in
                        if song.id != firstSongID { Divider().overlay(theme.outlineVariant) }
                        allSongsRow(song: song)
                    }
                }
            }
        }
    }

    private func sortChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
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
    }

    private func allSongsRow(song: Song) -> some View {
        let isPlaying = interface.current?.id == song.id
        var metaParts = [song.artistName]
        if let suffix = song.suffix, !suffix.isEmpty { metaParts.append(suffix.uppercased()) }
        if let dur = song.duration, dur > 0 { metaParts.append(TimeLabel.clock(Double(dur))) }

        return HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                let index = songs.firstIndex(where: { $0.id == song.id }) ?? 0
                player.playRow(songs, at: index, source: .allSongs)
                // Playing a song opens its page.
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
