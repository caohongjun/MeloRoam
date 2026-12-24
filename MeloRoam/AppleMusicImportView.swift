import SwiftUI
import UIKit
import MeloRoamCore

struct AppleMusicImportView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var viewModel = AppleMusicImportViewModel()


    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterXL)
                .padding(.bottom, Theme.Spacing.gutterMD)

            switch viewModel.mode {
            case .permissionPrompt:
                ScrollView {
                    permissionPromptContent
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, Theme.Spacing.gutterMD)
                        .padding(.bottom, Theme.Spacing.section)
                }
                .scrollIndicators(.never)

            case .permissionDenied:
                ScrollView {
                    permissionDeniedContent
                        .padding(.horizontal, Theme.Spacing.pageMargin)
                        .padding(.top, Theme.Spacing.gutterMD)
                        .padding(.bottom, Theme.Spacing.section)
                }
                .scrollIndicators(.never)

            case .loading:
                loadingContent

            case .browsing:
                browsingContent

            case .importing:
                ScrollView {
                    importingContent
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
            if let paused = store.pausedAppleImport {
                store.pausedAppleImport = nil
                viewModel = paused
            }
            await viewModel.checkAuthorizationAndLoad()
        }
        .onDisappear {
            viewModel.cancelImport()
            if viewModel.quotaSkippedCount > 0 || (viewModel.mode == .browsing && viewModel.selectedCount > 0) {
                store.pausedAppleImport = viewModel
            }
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
                viewModel.cancelImport()
                dismiss()
            }

            Text(verbatim: "Apple Music")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .center)

            if viewModel.mode == .browsing {
                CarbonIconButton(
                    systemName: "arrow.clockwise",
                    accessibilityLabel: "Refresh",
                    size: 44,
                    foreground: theme.onSurface
                ) {
                    Task { await viewModel.loadSongs() }
                }
            } else {
                Color.clear
                    .frame(width: 44, height: 44)
            }
        }
    }

    // MARK: - Permission Prompt

    private var permissionPromptContent: some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            AppleMusicIconBadge(size: 72, cornerRadius: Theme.Radius.xl)
                .padding(.top, 36)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text("Access Your Music Library")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text("Choose downloaded, DRM-free songs from your iPhone’s Music library to import into MeloRoam.")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
            }

            CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    infoBullet(
                        symbol: "checkmark.seal",
                        text: "Imports DRM-free purchased or synced songs stored on this iPhone"
                    )
                    Divider().overlay(theme.outlineVariant)
                    infoBullet(
                        symbol: "lock.slash",
                        text: "Protected songs can’t be exported. Download cloud-only songs in Music first."
                    )
                    Divider().overlay(theme.outlineVariant)
                    infoBullet(
                        symbol: "doc.on.doc",
                        text: "Original files in the Music app are never modified or deleted"
                    )
                }
            }
        }
    }

    private func infoBullet(symbol: String, text: LocalizedStringKey) -> some View {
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

    // MARK: - Permission Denied

    private var permissionDeniedContent: some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            ZStack {
                Circle()
                    .fill(Theme.error.opacity(0.14))
                    .frame(width: 84, height: 84)
                Image(systemName: "lock.shield")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Theme.error)
            }
            .padding(.top, 56)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text("Music Library Access Required")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text("Allow MeloRoam to access Media & Apple Music in Settings to browse and import your local songs.")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
            }
        }
    }

    // MARK: - Loading

    private var loadingContent: some View {
        VStack(spacing: Theme.Spacing.gutterMD) {
            ProgressView()
                .tint(theme.accent)
                .scaleEffect(1.1)
            Text("Reading Music library…")
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Browsing

    private var browsingContent: some View {
        VStack(spacing: 0) {
            if !viewModel.tracks.isEmpty {
                searchBar
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.bottom, Theme.Spacing.gutterSM)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    if let remaining = store.remainingFreeSlots, remaining <= 0 {
                        let maxTracks = FeatureAccessPolicy.maxFreeTracks
                        quotaBanner(
                            message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to import more music.")
                        )
                    }

                    if let notice = viewModel.unavailableNotice {
                        CarbonCard(
                            padding: Theme.Spacing.gutterMD,
                            cornerRadius: Theme.Radius.lg,
                            borderColor: Theme.warning.opacity(0.4)
                        ) {
                            HStack(spacing: Theme.Spacing.gutterSM) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(Theme.warning)
                                Text(notice)
                                    .font(Theme.Typography.labelMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    if viewModel.tracks.isEmpty {
                        emptyLibraryState(
                            title: "No songs in Music library",
                            message: "Songs synced from your computer or purchased DRM-free in the Music app will appear here."
                        )
                    } else if viewModel.importableTracks.isEmpty && viewModel.unavailableTracks.isEmpty {
                        emptyLibraryState(
                            title: "No matching songs",
                            message: "Try a different search term."
                        )
                    } else {
                        if !viewModel.importableTracks.isEmpty {
                            HStack {
                                Text(L("Ready to Import · \(countedSongs(viewModel.importableTracks.count))"))
                                    .font(Theme.Typography.labelMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                Spacer()
                                Button {
                                    viewModel.toggleSelectAllVisible()
                                } label: {
                                    Text(viewModel.allVisibleImportableSelected ? "Deselect All" : "Select All")
                                        .font(Theme.Typography.labelMd)
                                        .foregroundStyle(theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, Theme.Spacing.gutterXS)

                            CarbonGroupedList(lazy: true) {
                                ForEach(Array(viewModel.importableTracks.enumerated()), id: \.element.id) { index, track in
                                    if index > 0 {
                                        Divider().overlay(theme.outlineVariant)
                                    }
                                    trackRow(track)
                                }
                            }
                        } else if viewModel.totalImportableCount == 0 {
                            emptyLibraryState(
                                title: "No exportable songs found",
                                message: "All songs found in your Music library are DRM-protected or not downloaded to this iPhone."
                            )
                        }

                        if !viewModel.unavailableTracks.isEmpty {
                            VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                                Text(L("Unavailable · \(countedSongs(viewModel.unavailableTracks.count))"))
                                    .font(Theme.Typography.labelMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .padding(.horizontal, Theme.Spacing.gutterXS)
                                    .padding(.top, Theme.Spacing.gutterSM)

                                CarbonGroupedList(lazy: true) {
                                    ForEach(Array(viewModel.unavailableTracks.enumerated()), id: \.element.id) { index, track in
                                        if index > 0 {
                                            Divider().overlay(theme.outlineVariant)
                                        }
                                        trackRow(track)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterSM)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await viewModel.loadSongs()
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.onSurfaceVariant)
            TextField("Search songs, artists, albums", text: $viewModel.searchQuery)
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurface)
                .autocorrectionDisabled()
            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.Spacing.gutterMD)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(theme.surfaceContainer)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        }
    }

    private func emptyLibraryState(title: LocalizedStringKey, message: LocalizedStringKey) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
            VStack(spacing: Theme.Spacing.gutterSM) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(theme.onSurfaceVariant)
                Text(title)
                    .font(Theme.Typography.titleMd)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.gutterMD)
        }
        .padding(.top, 16)
    }

    private func trackRow(_ track: AppleMusicTrackCandidate) -> some View {
        let selected = viewModel.isSelected(track)
        let importable = track.isImportable

        return Button {
            viewModel.toggleSelection(track)
        } label: {
            HStack(spacing: Theme.Spacing.gutterMD) {
                RoundedRectangle(cornerRadius: Theme.Radius.sm + 2, style: .continuous)
                    .fill(selected ? theme.accentSoft : theme.surfaceContainerHigh)
                    .frame(width: 38, height: 38)
                    .overlay {
                        Image(systemName: importable ? "music.note" : unavailableIcon(for: track.eligibility))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(
                                selected ? theme.accent : (importable ? theme.onSurfaceVariant : Theme.warning)
                            )
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(Theme.Typography.bodyMd.weight(.medium))
                        .foregroundStyle(importable ? theme.onSurface : theme.onSurfaceVariant)
                        .lineLimit(1)

                    Text(importable ? trackSubtitle(track) : viewModel.reasonText(for: track.eligibility))
                        .font(Theme.Typography.labelSm)
                        .foregroundStyle(importable ? theme.onSurfaceVariant : Theme.warning)
                        .lineLimit(importable ? 1 : 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if importable {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 21, weight: selected ? .semibold : .light))
                        .foregroundStyle(selected ? theme.accent : theme.onSurfaceVariant.opacity(0.6))
                } else {
                    Text(unavailableBadgeText(for: track.eligibility))
                        .font(Theme.Typography.labelSm)
                        .foregroundStyle(Theme.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.warning.opacity(0.14)))
                }
            }
            .padding(.horizontal, Theme.Spacing.gutterLG)
            .padding(.vertical, Theme.Spacing.gutterMD)
            .background(selected ? theme.surfaceContainerHigh.opacity(0.6) : Color.clear)
            .opacity(importable ? 1 : 0.78)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func trackSubtitle(_ track: AppleMusicTrackCandidate) -> String {
        var parts: [String] = []
        if !track.artist.isEmpty { parts.append(track.artist) }
        if !track.album.isEmpty { parts.append(track.album) }
        if track.duration > 0 {
            parts.append(TimeLabel.clock(track.duration))
        }
        return parts.isEmpty ? L("Unknown artist") : parts.joined(separator: " · ")
    }

    private func unavailableIcon(for eligibility: AppleMusicItemEligibility) -> String {
        switch eligibility {
        case .drmProtected: "lock.fill"
        case .notDownloaded: "icloud.and.arrow.down"
        case .unexportable: "exclamationmark.triangle"
        case .importable: "music.note"
        }
    }

    private func unavailableBadgeText(for eligibility: AppleMusicItemEligibility) -> LocalizedStringKey {
        switch eligibility {
        case .drmProtected: "Protected"
        case .notDownloaded: "Not downloaded"
        case .unexportable: "Unavailable"
        case .importable: ""
        }
    }

    // MARK: - Importing

    private var importingContent: some View {
        let percent = Int((viewModel.overallProgress * 100).rounded())
        return VStack(spacing: Theme.Spacing.gutterXL) {
            VStack(spacing: Theme.Spacing.gutterSM) {
                AppleMusicIconBadge(size: 64, cornerRadius: Theme.Radius.lg)
                    .padding(.top, Theme.Spacing.gutterSM)

                Text("Importing music")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text("Keep this screen open while exporting.")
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
                    Text(L("\(viewModel.importedCount) of \(viewModel.importItems.count) songs imported"))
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
                    ForEach(Array(viewModel.importItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider().overlay(theme.outlineVariant)
                        }
                        importItemRow(item)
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
        let problemItems = viewModel.importItems.filter { !$0.status.isImported }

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
                        importItemRow(item)
                    }
                }
            }
        }
    }

    private func importItemRow(_ item: AppleMusicImportItem) -> some View {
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
                Text(item.track.title)
                    .font(Theme.Typography.bodyMd.weight(.medium))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)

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

    private func itemSubtitle(_ item: AppleMusicImportItem) -> String {
        switch item.status {
        case .waiting:
            return L("Waiting")
        case .exporting(let progress):
            let pct = Int((progress * 100).rounded())
            return L("Exporting… \(min(100, max(0, pct)))%")
        case .importing:
            return L("Importing…")
        case .imported:
            return ByteCountFormatter.string(fromByteCount: item.exportedSizeBytes, countStyle: .file)
        case .duplicate:
            return L("Duplicate skipped")
        case .quotaReached:
            return L("Free library limit reached")
        case .failed(let message):
            return message
        }
    }

    private func itemSubtitleColor(_ status: AppleMusicImportItem.Status) -> Color {
        switch status {
        case .duplicate, .quotaReached: Theme.warning
        case .failed: Theme.error
        default: theme.onSurfaceVariant
        }
    }

    @ViewBuilder
    private func itemStatusBadge(_ item: AppleMusicImportItem) -> some View {
        switch item.status {
        case .waiting:
            Circle()
                .strokeBorder(theme.outlineVariant, lineWidth: 1.5)
                .frame(width: 20, height: 20)
        case .exporting, .importing:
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
        case .permissionPrompt:
            Button {
                Task { await viewModel.requestAuthorization() }
            } label: {
                Text("Allow Access to Music")
                    .font(Theme.Typography.titleMd)
                    .foregroundStyle(theme.inverseOnSurface)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(.plain)

        case .permissionDenied:
            VStack(spacing: Theme.Spacing.gutterSM) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Open Settings")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)

                Button {
                    Task { await viewModel.checkAuthorizationAndLoad() }
                } label: {
                    Text("Try Again")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(theme.surfaceContainer))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

        case .loading:
            EmptyView()

        case .browsing:
            VStack(spacing: 0) {
                ImportAllowanceLabel(selected: viewModel.selectedCount)
                if viewModel.selectedCount > 0 {
                    Button {
                        store.requestBatchImport(count: viewModel.selectedCount) {
                            viewModel.startImport(store: store)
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

        case .importing:
            Button {
                viewModel.cancelImport()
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
                            viewModel.startImport(store: store)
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

/// Crisp Apple Music icon badge matching the Library design screenshot.
struct AppleMusicIconBadge: View {
    @Environment(\.appTheme) private var theme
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
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: 0xFB5C74), Color(hex: 0xFA233B), Color(hex: 0x6B5CE7)],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )
                    )
            }
            .accessibilityHidden(true)
    }
}
