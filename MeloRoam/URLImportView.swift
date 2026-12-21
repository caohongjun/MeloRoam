import SwiftUI
import MeloRoamCore

struct URLImportView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var viewModel = URLImportViewModel()
    @FocusState private var isURLFieldFocused: Bool


    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterXL)
                .padding(.bottom, Theme.Spacing.gutterMD)

            ScrollView {
                VStack(spacing: Theme.Spacing.gutterXL) {
                    switch viewModel.phase {
                    case .completed(let result):
                        completedContent(result)
                    case .batchCompleted(let cancelled):
                        batchSummary(cancelled: cancelled)
                    default:
                        inputAndStatusContent
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterMD)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)
            .scrollDismissesKeyboard(.interactively)

            bottomBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterMD)
                .padding(.bottom, Theme.Spacing.gutterXL)
        }
        .animation(Theme.Motion.stateChange, value: viewModel.phase)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .onAppear {
            if let paused = store.pausedURLImport {
                store.pausedURLImport = nil
                viewModel = paused
            }
        }
        .onDisappear {
            viewModel.cancel()
            if viewModel.batch.quotaReached || (viewModel.phase == .idle && viewModel.canStart) {
                store.pausedURLImport = viewModel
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
                viewModel.cancel()
                dismiss()
            }

            Text("Import from URL")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .center)

            Color.clear
                .frame(width: 44, height: 44)
        }
    }

    // MARK: - Input & Progress

    private var inputAndStatusContent: some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            VStack(spacing: Theme.Spacing.gutterMD) {
                ZStack {
                    Circle()
                        .fill(theme.accentSoft.opacity(0.8))
                        .frame(width: 68, height: 68)
                        .overlay(Circle().strokeBorder(theme.accent.opacity(0.45), lineWidth: 1))
                    Image(systemName: "link")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .padding(.top, Theme.Spacing.gutterSM)

                VStack(spacing: Theme.Spacing.gutterXS) {
                    if viewModel.isWorking {
                        if viewModel.batch.links.count > 1 {
                            Text(L("Importing \(viewModel.batch.processed + 1) of \(viewModel.batch.links.count)…"))
                                .font(Theme.Typography.headlineMd)
                                .foregroundStyle(theme.onSurface)
                        }
                        Text("Keep this screen open while downloading.")
                    } else {
                        Text("Direct Audio Links")
                            .font(Theme.Typography.headlineMd)
                            .foregroundStyle(theme.onSurface)
                        Text("Paste HTTPS audio links or Dropbox file links, one per line.")
                    }
                }
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 310)
            }

            if !viewModel.isWorking {
                urlInputCard
            }

            switch viewModel.phase {
            case .downloading(let filename, let receivedBytes, let totalBytes):
                downloadingCard(filename: filename, receivedBytes: receivedBytes, totalBytes: totalBytes)
            case .importing(let filename):
                importingCard(filename: filename)
            case .failed(let message):
                errorCard(message: message)
            case .idle:
                idleFooter
            case .completed, .batchCompleted:
                EmptyView()
            }
        }
    }

    private var urlInputCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack {
                    Text("Audio URLs")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                    Spacer()
                    Button {
                        viewModel.pasteFromClipboard()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Paste")
                                .font(Theme.Typography.labelSm)
                        }
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(theme.accentSoft))
                        .overlay(Capsule().strokeBorder(theme.accent.opacity(0.30), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                HStack(alignment: .top, spacing: Theme.Spacing.gutterSM) {
                    TextField(
                        "https://example.com/song.mp3",
                        text: $viewModel.urlInput,
                        axis: .vertical
                    )
                    .lineLimit(4...8)
                    .accessibilityLabel("Audio URLs")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurface)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($isURLFieldFocused)

                    if !viewModel.urlInput.isEmpty {
                        Button {
                            viewModel.urlInput = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear URLs")
                    }
                }
                .padding(.horizontal, Theme.Spacing.gutterMD)
                .padding(.vertical, Theme.Spacing.gutterMD)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                        .fill(theme.surfaceContainerLow)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                        .strokeBorder(
                            viewModel.validationError != nil ? Theme.error : theme.outlineVariant,
                            lineWidth: 1
                        )
                }

                if let error = viewModel.validationError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 13))
                        Text(error)
                            .font(Theme.Typography.labelSm)
                    }
                    .foregroundStyle(Theme.error)
                }
            }
        }
    }

    private func downloadingCard(filename: String?, receivedBytes: Int64, totalBytes: Int64) -> some View {
        let hasTotal = totalBytes > 0
        let progress = hasTotal ? min(1, max(0, Double(receivedBytes) / Double(totalBytes))) : 0
        let receivedText = ByteCountFormatter.string(fromByteCount: receivedBytes, countStyle: .file)
        let detailText: String = {
            if hasTotal {
                let totalText = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
                return "\(receivedText) / \(totalText)"
            }
            return receivedText
        }()

        return CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.accent)
                    Text("Downloading…")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    Spacer()
                    if hasTotal {
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(Theme.Typography.monoMd)
                            .monospacedDigit()
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                }

                if let filename, !filename.isEmpty {
                    Text(filename)
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if hasTotal {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.surfaceContainerHigh)
                            Capsule()
                                .fill(theme.accent)
                                .frame(width: max(0, geo.size.width * progress))
                        }
                    }
                    .frame(height: 6)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(theme.accent)
                }

                Text(detailText)
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
            }
        }
    }

    private func importingCard(filename: String) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                ProgressView()
                    .tint(theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Importing to library…")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    Text(filename)
                        .font(Theme.Typography.labelSm)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func errorCard(message: String) -> some View {
        CarbonCard(
            padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl, borderColor: Theme.error.opacity(0.4)
        ) {
            HStack(alignment: .top, spacing: Theme.Spacing.gutterMD) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.error)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Import Failed")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    Text(message)
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var idleFooter: some View {
        if let remaining = store.remainingFreeSlots, remaining <= 0 {
            let maxTracks = FeatureAccessPolicy.maxFreeTracks
            quotaBanner(
                message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to import more music.")
            )
        }

        Text(verbatim: WiFiTransferFormat.displayList)
            .font(Theme.Typography.monoMd)
            .foregroundStyle(theme.onSurfaceVariant.opacity(0.8))
            .multilineTextAlignment(.center)
    }

    // MARK: - Completed

    private func completedContent(_ result: URLImportViewModel.CompletedResult) -> some View {
        let sizeText = ByteCountFormatter.string(fromByteCount: result.sizeBytes, countStyle: .file)
        let detail = result.format.isEmpty ? sizeText : "\(sizeText) · \(result.format)"

        let symbol: String
        let accentColor: Color
        let title: LocalizedStringKey
        let subtitle: String
        switch result.outcome {
        case .added:
            symbol = "checkmark"
            accentColor = theme.accent
            title = "Import Complete"
            subtitle = L("1 song added to your library.")
        case .duplicate:
            symbol = "exclamationmark"
            accentColor = Theme.warning
            title = "Already in Library"
            subtitle = L("Skipped duplicate. This song is already in your library.")
        case .quotaReached:
            symbol = "lock.fill"
            accentColor = Theme.warning
            title = "Free Library Limit Reached"
            subtitle = L("Upgrade to Pro to add more than \(FeatureAccessPolicy.maxFreeTracks) songs.")
        }

        return VStack(spacing: Theme.Spacing.gutterXL) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.16))
                    .frame(width: 84, height: 84)
                Circle()
                    .strokeBorder(accentColor, lineWidth: 2)
                    .frame(width: 72, height: 72)
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(accentColor)
            }
            .padding(.top, Theme.Spacing.gutterXL)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text(title)
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text(subtitle)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }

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
                        Text(result.filename)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(detail)
                            .font(Theme.Typography.monoMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }

            if result.outcome == .quotaReached && !store.pro.isPro {
                let maxTracks = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to add more songs.")
                )
            }
        }
    }

    private func batchSummary(cancelled: Bool) -> some View {
        let batch = viewModel.batch
        let failures = batch.failures.count
        let title: LocalizedStringKey =
            cancelled
            ? "Import Cancelled" : (failures == batch.links.count ? "Import Failed" : "Import Complete")
        return VStack(spacing: Theme.Spacing.gutterLG) {
            Image(systemName: batch.added > 0 ? "checkmark.circle" : "exclamationmark.circle")
                .font(.system(size: 56, weight: .medium))
                .foregroundStyle(batch.added > 0 ? theme.accent : Theme.warning)
            Text(title)
                .font(Theme.Typography.headlineMd)
                .foregroundStyle(theme.onSurface)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text(
                    batch.added > 0
                        ? L("\(countedSongs(batch.added)) added to your library.")
                        : L("No new songs were added to your library."))
                if batch.duplicates > 0 {
                    Text(batch.duplicates == 1 ? L("1 duplicate skipped") : L("\(batch.duplicates) duplicates skipped"))
                }
                if failures > 0 {
                    Text(failures == 1 ? L("1 failed") : L("\(failures) failed"))
                        .foregroundStyle(Theme.error)
                }
                if batch.links.count > batch.processed {
                    Text(L("Remaining links: \(batch.links.count - batch.processed)"))
                }
            }
            .font(Theme.Typography.bodyMd)
            .foregroundStyle(theme.onSurfaceVariant)
            .multilineTextAlignment(.center)

            if batch.quotaReached && !store.pro.isPro {
                let limit = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Some songs weren’t added because the free limit of \(limit) songs was reached."))
            }

            LazyVStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                ForEach(batch.failures, id: \.link.line) { failure in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Line \(failure.link.line)"))
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(Theme.error)
                        Text(failure.reason)
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                }
            }
        }
    }

    // MARK: - Bottom Bar

    @ViewBuilder
    private var bottomBar: some View {
        switch viewModel.phase {
        case .idle, .failed:
            VStack(spacing: 0) {
                ImportAllowanceLabel(selected: URLImportBatch(viewModel.urlInput).links.count)
                Button {
                    isURLFieldFocused = false
                    let selected = URLImportBatch(viewModel.urlInput).links.filter {
                        if case .valid = $0.validation { return true }
                        return false
                    }
                    store.requestBatchImport(count: selected.count) {
                        viewModel.startImport(store: store)
                    }
                } label: {
                    Text(viewModel.isRetry ? "Try Again" : "Download & Import")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canStart || store.libraryBusy)
                .opacity((!viewModel.canStart || store.libraryBusy) ? 0.5 : 1)
            }

        case .importing where viewModel.batch.processed + 1 == viewModel.batch.links.count:
            EmptyView()

        case .downloading, .importing:
            Button {
                viewModel.cancel()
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

        case .completed(let result):
            completionActions(added: result.outcome == .added, hasRemaining: result.outcome == .quotaReached)
        case .batchCompleted:
            let batch = viewModel.batch
            completionActions(added: batch.added > 0, hasRemaining: batch.added + batch.duplicates < batch.links.count)
        }
    }

    private func completionActions(added: Bool, hasRemaining: Bool) -> some View {
        VStack(spacing: Theme.Spacing.gutterSM) {
            if added {
                ViewImportedSongsButton(songIDs: viewModel.importedSongIDs)
            }

            Button {
                viewModel.resetForAnother(remainingOnly: hasRemaining)
            } label: {
                Text(hasRemaining ? "Review Remaining Links" : "Import Another")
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
                    if viewModel.batch.quotaReached {
                        let count = viewModel.batch.links.count - viewModel.batch.processed
                        store.pro.presentPaywall(.songLimit, selectedCount: count) {
                            viewModel.resumeAfterUpgrade(store: store)
                        }
                    } else if viewModel.canStart {
                        store.pro.presentPaywall(.songLimit) { viewModel.startImport(store: store) }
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
