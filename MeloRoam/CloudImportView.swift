import SwiftUI
import MeloRoamCore

struct CloudImportView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var viewModel: CloudImportViewModel
    @State private var showDisconnectConfirm = false

    let provider: CloudProvider

    init(provider: CloudProvider) {
        self.provider = provider
        _viewModel = State(initialValue: CloudImportViewModel(provider: provider))
    }

    private var providerTitle: String {
        switch provider {
        case .googleDrive: "Google Drive"
        case .dropbox: "Dropbox"
        }
    }


    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterXL)
                .padding(.bottom, Theme.Spacing.gutterMD)

            switch viewModel.mode {
            case .disconnected:
                ScrollView {
                    disconnectedContent
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, Theme.Spacing.gutterMD)
                        .padding(.bottom, Theme.Spacing.section)
                }
                .scrollIndicators(.never)

            case .browsing:
                browsingContent

            case .transferring:
                ScrollView {
                    transferringContent
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, Theme.Spacing.gutterMD)
                        .padding(.bottom, Theme.Spacing.section)
                }
                .scrollIndicators(.never)

            case .completed:
                ScrollView {
                    completedContent
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, Theme.Spacing.gutterMD)
                        .padding(.bottom, Theme.Spacing.section)
                }
                .scrollIndicators(.never)
            }

            bottomBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterMD)
                .padding(.bottom, Theme.Spacing.gutterXL)
        }
        .animation(Theme.Motion.stateChange, value: viewModel.mode)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .task {
            if let paused = store.pausedCloudImports.removeValue(forKey: provider) { viewModel = paused }
            await viewModel.onAppear()
        }
        .onDisappear {
            viewModel.cancelBrowsing()
            viewModel.cancelTransfer()
            if viewModel.quotaSkippedCount > 0 || (viewModel.mode == .browsing && viewModel.selectedCount > 0) {
                store.pausedCloudImports[provider] = viewModel
            }
        }
        .confirmationDialog(
            L("Disconnect \(providerTitle)?"),
            isPresented: $showDisconnectConfirm,
            titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                Task { await viewModel.disconnect() }
            }
        } message: {
            Text("Already imported songs will stay in your local library.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                if viewModel.mode == .browsing && viewModel.canNavigateUp {
                    Task { await viewModel.navigateUp() }
                } else {
                    viewModel.cancelTransfer()
                    dismiss()
                }
            }

            VStack(spacing: 2) {
                Text(verbatim: providerTitle)
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                if let account = viewModel.accountLabel, viewModel.mode != .disconnected {
                    Text(account)
                        .font(Theme.Typography.labelSm)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            if viewModel.mode == .browsing {
                Menu {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await viewModel.loadCurrentFolder() }
                    }
                    Button("Disconnect", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        showDisconnectConfirm = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.onSurface)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(theme.surfaceContainer))
                        .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .accessibilityLabel("Account options")
            } else {
                Color.clear
                    .frame(width: 44, height: 44)
            }
        }
    }

    // MARK: - Disconnected / OAuth Connect

    private var disconnectedContent: some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            CloudProviderIconBadge(provider: provider, size: 72, cornerRadius: Theme.Radius.xl)
                .padding(.top, 36)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text(L("Connect \(providerTitle)"))
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text("Sign in to browse folders and download audio files directly into your offline library.")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
            }

            if let error = viewModel.authError {
                CarbonCard(
                    padding: Theme.Spacing.gutterMD,
                    cornerRadius: Theme.Radius.lg,
                    borderColor: Theme.error.opacity(0.4)
                ) {
                    HStack(alignment: .top, spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.error)
                        Text(error)
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    featureBullet(symbol: "lock.shield", text: "Read-only access to browse and download audio")
                    Divider().overlay(theme.outlineVariant)
                    featureBullet(symbol: "checklist", text: "Select multiple songs and import in one batch")
                    Divider().overlay(theme.outlineVariant)
                    featureBullet(symbol: "key.fill", text: "Credentials stored securely in iOS Keychain")
                }
            }

            Text(verbatim: WiFiTransferFormat.displayList)
                .font(Theme.Typography.monoMd)
                .foregroundStyle(theme.onSurfaceVariant.opacity(0.8))
                .multilineTextAlignment(.center)
        }
    }

    private func featureBullet(symbol: String, text: LocalizedStringKey) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 24)
            Text(text)
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Folder Browsing

    private var browsingContent: some View {
        VStack(spacing: 0) {
            breadcrumbBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.bottom, Theme.Spacing.gutterSM)

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    if let remaining = store.remainingFreeSlots, remaining <= 0 {
                        let maxTracks = FeatureAccessPolicy.maxFreeTracks
                        quotaBanner(
                            message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to import more music.")
                        )
                    }

                    if viewModel.loadingFolder {
                        VStack(spacing: Theme.Spacing.gutterMD) {
                            ProgressView()
                                .tint(theme.accent)
                            Text("Loading folder…")
                                .font(Theme.Typography.bodyMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 64)
                    } else if let error = viewModel.browseError {
                        CarbonCard(
                            padding: Theme.Spacing.gutterLG,
                            cornerRadius: Theme.Radius.xl,
                            borderColor: Theme.error.opacity(0.4)
                        ) {
                            VStack(spacing: Theme.Spacing.gutterMD) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(Theme.error)
                                Text(error)
                                    .font(Theme.Typography.bodyMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .multilineTextAlignment(.center)
                                Button {
                                    Task { await viewModel.loadCurrentFolder() }
                                } label: {
                                    Text("Try Again")
                                        .font(Theme.Typography.labelLg)
                                        .foregroundStyle(theme.inverseOnSurface)
                                        .padding(.horizontal, Theme.Spacing.gutterXL)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(theme.accent))
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .padding(.top, 24)
                    } else if viewModel.entries.isEmpty {
                        CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
                            VStack(spacing: Theme.Spacing.gutterSM) {
                                Image(systemName: "folder")
                                    .font(.system(size: 28, weight: .medium))
                                    .foregroundStyle(theme.onSurfaceVariant)
                                Text("No audio files here")
                                    .font(Theme.Typography.titleMd)
                                    .foregroundStyle(theme.onSurface)
                                Text("This folder doesn’t contain any supported audio files or subfolders.")
                                    .font(Theme.Typography.bodyMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Theme.Spacing.gutterMD)
                        }
                        .padding(.top, 24)
                    } else {
                        if !viewModel.audioEntriesInCurrentFolder.isEmpty {
                            HStack {
                                Text(countedSongs(viewModel.audioEntriesInCurrentFolder.count))
                                    .font(Theme.Typography.labelMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                Spacer()
                                Button {
                                    viewModel.toggleSelectAllInCurrentFolder()
                                } label: {
                                    Text(viewModel.allCurrentFolderAudioSelected ? "Deselect All" : "Select All")
                                        .font(Theme.Typography.labelMd)
                                        .foregroundStyle(theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, Theme.Spacing.gutterXS)
                        }

                        CarbonGroupedList(lazy: true) {
                            ForEach(Array(viewModel.entries.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 {
                                    Divider().overlay(theme.outlineVariant)
                                }
                                cloudEntryRow(entry)
                            }
                        }

                        if viewModel.nextPageToken != nil {
                            Button {
                                Task { await viewModel.loadNextPage() }
                            } label: {
                                HStack(spacing: Theme.Spacing.gutterSM) {
                                    if viewModel.loadingMore {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(theme.accent)
                                    }
                                    Text("Load More")
                                        .font(Theme.Typography.labelLg)
                                        .foregroundStyle(theme.onSurface)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(theme.surfaceContainer))
                                .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.loadingMore)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterSM)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)
            .refreshable {
                await viewModel.loadCurrentFolder()
            }
        }
    }

    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(viewModel.folderStack.enumerated()), id: \.element.id) { index, node in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.onSurfaceVariant.opacity(0.6))
                    }
                    let isCurrent = index == viewModel.folderStack.count - 1
                    Button {
                        Task { await viewModel.navigateToBreadcrumb(node) }
                    } label: {
                        Text(node.name)
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(isCurrent ? theme.accent : theme.onSurfaceVariant)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(isCurrent ? theme.accentSoft : theme.surfaceContainer)
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isCurrent ? theme.accent.opacity(0.30) : theme.outlineVariant,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isCurrent)
                }
            }
        }
    }

    private func cloudEntryRow(_ entry: CloudEntry) -> some View {
        let selected = viewModel.isSelected(entry)
        return Button {
            if entry.isFolder {
                Task { await viewModel.openFolder(entry) }
            } else {
                viewModel.toggleSelection(entry)
            }
        } label: {
            HStack(spacing: Theme.Spacing.gutterMD) {
                if entry.isFolder {
                    RoundedRectangle(cornerRadius: Theme.Radius.sm + 2, style: .continuous)
                        .fill(theme.accentSoft)
                        .frame(width: 38, height: 38)
                        .overlay {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(theme.accent)
                        }
                } else {
                    RoundedRectangle(cornerRadius: Theme.Radius.sm + 2, style: .continuous)
                        .fill(selected ? theme.accentSoft : theme.surfaceContainerHigh)
                        .frame(width: 38, height: 38)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(selected ? theme.accent : theme.onSurfaceVariant)
                        }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(Theme.Typography.bodyMd.weight(.medium))
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if !entry.isFolder {
                        Text(audioEntrySubtitle(entry))
                            .font(Theme.Typography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if entry.isFolder {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                } else {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 21, weight: selected ? .semibold : .light))
                        .foregroundStyle(selected ? theme.accent : theme.onSurfaceVariant.opacity(0.6))
                }
            }
            .padding(.horizontal, Theme.Spacing.gutterLG)
            .padding(.vertical, Theme.Spacing.gutterMD)
            .background(selected ? theme.surfaceContainerHigh.opacity(0.6) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func audioEntrySubtitle(_ entry: CloudEntry) -> String {
        var parts: [String] = []
        let ext = entry.fileExtension.uppercased()
        if !ext.isEmpty { parts.append(ext) }
        if let size = entry.sizeBytes, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Transferring

    private var transferringContent: some View {
        let percent = Int((viewModel.overallProgress * 100).rounded())
        return VStack(spacing: Theme.Spacing.gutterXL) {
            VStack(spacing: Theme.Spacing.gutterSM) {
                CloudProviderIconBadge(provider: provider, size: 64, cornerRadius: Theme.Radius.lg)
                    .padding(.top, Theme.Spacing.gutterSM)

                Text("Importing music")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text("Keep this screen open while downloading.")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
            }

            if viewModel.quotaReachedHit && !store.pro.isPro {
                let maxTracks = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to add the remaining songs.")
                )
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack {
                    Text(L("\(viewModel.importedCount) of \(viewModel.downloadItems.count) songs imported"))
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.onSurface)
                    Spacer()
                    Text("\(percent)%")
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(theme.onSurfaceVariant)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.surfaceContainerHigh)
                        Capsule()
                            .fill(theme.accent)
                            .frame(width: max(0, geo.size.width * viewModel.overallProgress))
                    }
                }
                .frame(height: 6)

                CarbonGroupedList {
                    ForEach(Array(viewModel.downloadItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider().overlay(theme.outlineVariant)
                        }
                        downloadItemRow(item)
                    }
                }
            }
        }
    }

    // MARK: - Completed

    private var completedContent: some View {
        let imported = viewModel.importedCount
        let totalSizeText = ByteCountFormatter.string(
            fromByteCount: viewModel.totalBytesImported, countStyle: .file)
        let summaryDetail =
            viewModel.importedFormatsSummary.isEmpty
            ? totalSizeText
            : "\(totalSizeText) · \(viewModel.importedFormatsSummary)"
        let problemItems = viewModel.downloadItems.filter { !$0.status.isImported }

        return VStack(spacing: Theme.Spacing.gutterXL) {
            ZStack {
                Circle()
                    .fill(theme.accentSoft.opacity(0.65))
                    .frame(width: 84, height: 84)
                Circle()
                    .strokeBorder(theme.accent, lineWidth: 2)
                    .frame(width: 72, height: 72)
                Image(systemName: imported > 0 ? "checkmark" : "exclamationmark")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .padding(.top, Theme.Spacing.gutterXL)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text(viewModel.wasCancelled ? "Import Cancelled" : "Import Complete")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text(
                    imported > 0
                        ? L("\(countedSongs(imported)) added to your library.")
                        : L("No new songs were added to your library.")
                )
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurfaceVariant)
                .multilineTextAlignment(.center)
            }

            if imported > 0 {
                CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
                    HStack(spacing: Theme.Spacing.gutterMD) {
                        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                            .fill(theme.accentSoft)
                            .frame(width: 44, height: 44)
                            .overlay {
                                Image(systemName: "music.note")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("\(countedSongs(imported)) imported"))
                                .font(Theme.Typography.titleMd)
                                .foregroundStyle(theme.onSurface)
                            Text(summaryDetail)
                                .font(Theme.Typography.monoMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }

            if viewModel.quotaReachedHit && !store.pro.isPro {
                let maxTracks = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Some songs weren’t added because the free limit of \(maxTracks) songs was reached.")
                )
            }

            if !problemItems.isEmpty {
                CarbonGroupedList {
                    ForEach(Array(problemItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider().overlay(theme.outlineVariant)
                        }
                        downloadItemRow(item)
                    }
                }
            }
        }
    }

    private func downloadItemRow(_ item: CloudDownloadItem) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            RoundedRectangle(cornerRadius: Theme.Radius.sm + 2, style: .continuous)
                .fill(theme.surfaceContainerHigh)
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.onSurfaceVariant)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.entry.name)
                    .font(Theme.Typography.bodyMd.weight(.medium))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(itemSubtitle(item))
                    .font(Theme.Typography.labelSm)
                    .monospacedDigit()
                    .foregroundStyle(itemSubtitleColor(item.status))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            itemStatusBadge(item)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
    }

    private func itemSubtitle(_ item: CloudDownloadItem) -> String {
        switch item.status {
        case .waiting:
            return L("Waiting")
        case .downloading(let received, let total):
            let recText = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
            if total > 0 {
                let pct = Int((Double(received) / Double(total) * 100).rounded())
                return "\(recText) · \(min(100, max(0, pct)))%"
            }
            return recText
        case .importing:
            return L("Importing…")
        case .imported:
            return ByteCountFormatter.string(fromByteCount: item.downloadedSizeBytes, countStyle: .file)
        case .duplicate:
            return L("Duplicate skipped")
        case .quotaReached:
            return L("Free library limit reached")
        case .failed(let message):
            return message
        }
    }

    private func itemSubtitleColor(_ status: CloudDownloadItem.Status) -> Color {
        switch status {
        case .duplicate, .quotaReached: Theme.warning
        case .failed: Theme.error
        default: theme.onSurfaceVariant
        }
    }

    @ViewBuilder
    private func itemStatusBadge(_ item: CloudDownloadItem) -> some View {
        switch item.status {
        case .waiting:
            Circle()
                .strokeBorder(theme.outlineVariant, lineWidth: 1.5)
                .frame(width: 20, height: 20)
        case .downloading, .importing:
            ZStack {
                Circle()
                    .stroke(theme.surfaceContainerHigh, lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(0.08, item.progress))
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 20, height: 20)
        case .imported:
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.success)
        case .duplicate, .quotaReached:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15))
                .foregroundStyle(Theme.warning)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(Theme.error)
        }
    }

    // MARK: - Bottom Bar

    @ViewBuilder
    private var bottomBar: some View {
        switch viewModel.mode {
        case .disconnected:
            Button {
                Task { await viewModel.connect() }
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    if viewModel.authenticating {
                        ProgressView()
                            .tint(theme.inverseOnSurface)
                    }
                    Text(L("Connect \(providerTitle)"))
                }
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.inverseOnSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.authenticating)

        case .browsing:
            VStack(spacing: 0) {
                ImportAllowanceLabel(selected: viewModel.selectedCount)
                if viewModel.selectedCount > 0 {
                    Button {
                        store.requestBatchImport(count: viewModel.selectedCount) {
                            viewModel.startSelectedImport(store: store)
                        }
                    } label: {
                        Text(L("Import \(countedSongs(viewModel.selectedCount))"))
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.libraryBusy)
                }
            }

        case .transferring:
            Button {
                viewModel.cancelTransfer()
            } label: {
                Text("Cancel")
                    .font(Theme.Typography.titleMd)
                    .foregroundStyle(theme.onSurface)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(theme.surfaceContainer))
                    .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
            }
            .buttonStyle(.plain)

        case .completed:
            VStack(spacing: Theme.Spacing.gutterSM) {
                if viewModel.retryableCount > 0 {
                    Button {
                        store.requestBatchImport(count: viewModel.retryableCount) {
                            viewModel.retryFailed(store: store)
                        }
                    } label: {
                        Text(
                            viewModel.quotaSkippedCount > 0
                                ? L("Retry") + " (\(viewModel.retryableCount))"
                                : L("Retry Failed (\(viewModel.failedCount))")
                        )
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                }
                if viewModel.importedCount > 0 {
                    ViewImportedSongsButton(songIDs: viewModel.importedSongIDs)
                }

                Button {
                    viewModel.returnToBrowser()
                } label: {
                    Text("Browse More")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(theme.surfaceContainer))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func quotaBanner(message: String) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(theme.accent)
                Text(message)
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Upgrade") {
                    if viewModel.mode == .completed && viewModel.quotaSkippedCount > 0 {
                        store.pro.presentPaywall(.songLimit, selectedCount: viewModel.quotaSkippedCount) {
                            viewModel.retryFailed(store: store, quotaOnly: true)
                        }
                    } else if viewModel.mode == .browsing && viewModel.selectedCount > 0 {
                        store.pro.presentPaywall(.songLimit, selectedCount: viewModel.selectedCount) {
                            viewModel.startSelectedImport(store: store)
                        }
                    } else {
                        store.pro.presentPaywall(.songLimit)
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
}

/// Crisp vector brand icon badges for Google Drive and Dropbox matching the Library design screenshot.
struct CloudProviderIconBadge: View {
    @Environment(\.appTheme) private var theme
    let provider: CloudProvider
    var size: CGFloat = 40
    var cornerRadius: CGFloat = Theme.Radius.md

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(theme.surfaceContainerHigh)
            .frame(width: size, height: size)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
            }
            .overlay {
                switch provider {
                case .googleDrive:
                    GoogleDriveGlyph()
                        .frame(width: size * 0.56, height: size * 0.52)
                case .dropbox:
                    DropboxGlyph()
                        .frame(width: size * 0.56, height: size * 0.52)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct GoogleDriveGlyph: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height

            // Left green ribbon
            var green = Path()
            green.move(to: CGPoint(x: w * 0.34, y: h * 0.04))
            green.addLine(to: CGPoint(x: w * 0.02, y: h * 0.64))
            green.addLine(to: CGPoint(x: w * 0.18, y: h * 0.94))
            green.addLine(to: CGPoint(x: w * 0.50, y: h * 0.34))
            green.closeSubpath()
            context.fill(green, with: .color(Color(hex: 0x0F9D58)))

            // Right yellow ribbon
            var yellow = Path()
            yellow.move(to: CGPoint(x: w * 0.34, y: h * 0.04))
            yellow.addLine(to: CGPoint(x: w * 0.66, y: h * 0.04))
            yellow.addLine(to: CGPoint(x: w * 0.98, y: h * 0.64))
            yellow.addLine(to: CGPoint(x: w * 0.66, y: h * 0.64))
            yellow.closeSubpath()
            context.fill(yellow, with: .color(Color(hex: 0xF4B400)))

            // Bottom blue ribbon
            var blue = Path()
            blue.move(to: CGPoint(x: w * 0.34, y: h * 0.64))
            blue.addLine(to: CGPoint(x: w * 0.98, y: h * 0.64))
            blue.addLine(to: CGPoint(x: w * 0.82, y: h * 0.94))
            blue.addLine(to: CGPoint(x: w * 0.18, y: h * 0.94))
            blue.closeSubpath()
            context.fill(blue, with: .color(Color(hex: 0x4285F4)))
        }
    }
}

private struct DropboxGlyph: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let dropboxBlue = Color(hex: 0x0061FF)

            func diamond(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> Path {
                var path = Path()
                path.move(to: p1)
                path.addLine(to: p2)
                path.addLine(to: p3)
                path.addLine(to: p4)
                path.closeSubpath()
                return path
            }

            // Top-left facet
            context.fill(
                diamond(
                    CGPoint(x: w * 0.25, y: h * 0.05),
                    CGPoint(x: w * 0.50, y: h * 0.24),
                    CGPoint(x: w * 0.25, y: h * 0.43),
                    CGPoint(x: w * 0.00, y: h * 0.24)
                ), with: .color(dropboxBlue))

            // Top-right facet
            context.fill(
                diamond(
                    CGPoint(x: w * 0.75, y: h * 0.05),
                    CGPoint(x: w * 1.00, y: h * 0.24),
                    CGPoint(x: w * 0.75, y: h * 0.43),
                    CGPoint(x: w * 0.50, y: h * 0.24)
                ), with: .color(dropboxBlue))

            // Bottom-left facet
            context.fill(
                diamond(
                    CGPoint(x: w * 0.25, y: h * 0.43),
                    CGPoint(x: w * 0.50, y: h * 0.62),
                    CGPoint(x: w * 0.25, y: h * 0.81),
                    CGPoint(x: w * 0.00, y: h * 0.62)
                ), with: .color(dropboxBlue))

            // Bottom-right facet
            context.fill(
                diamond(
                    CGPoint(x: w * 0.75, y: h * 0.43),
                    CGPoint(x: w * 1.00, y: h * 0.62),
                    CGPoint(x: w * 0.75, y: h * 0.81),
                    CGPoint(x: w * 0.50, y: h * 0.62)
                ), with: .color(dropboxBlue))

            // Bottom center diamond
            context.fill(
                diamond(
                    CGPoint(x: w * 0.50, y: h * 0.67),
                    CGPoint(x: w * 0.73, y: h * 0.84),
                    CGPoint(x: w * 0.50, y: h * 0.99),
                    CGPoint(x: w * 0.27, y: h * 0.84)
                ), with: .color(dropboxBlue))
        }
    }
}
