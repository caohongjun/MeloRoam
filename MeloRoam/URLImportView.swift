import SwiftUI
import MeloRoamCore

struct URLImportView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var viewModel = URLImportViewModel()
    @FocusState private var isURLFieldFocused: Bool

    private var remainingFreeSlots: Int? {
        FeatureAccessPolicy.remainingTrackSlots(
            existingTrackCount: store.currentTrackCount,
            status: store.pro.status
        )
    }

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
                    default:
                        inputAndStatusContent
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterMD)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)

            bottomBar
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterMD)
                .padding(.bottom, Theme.Spacing.gutterXL)
        }
        .animation(Theme.Motion.stateChange, value: viewModel.phase)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .onDisappear {
            viewModel.cancel()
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
                    Text("Direct Audio Link")
                        .font(Theme.Typography.headlineMd)
                        .foregroundStyle(theme.onSurface)
                    Text("Paste an HTTPS link to an audio file to download and import it offline.")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 310)
                }
            }

            urlInputCard

            switch viewModel.phase {
            case .downloading(let filename, let receivedBytes, let totalBytes):
                downloadingCard(filename: filename, receivedBytes: receivedBytes, totalBytes: totalBytes)
            case .importing(let filename):
                importingCard(filename: filename)
            case .failed(let message):
                errorCard(message: message)
            case .idle:
                idleFooter
            case .completed:
                EmptyView()
            }
        }
    }

    private var urlInputCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack {
                    Text("Audio URL")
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
                    .disabled(viewModel.isWorking)
                }

                HStack(spacing: Theme.Spacing.gutterSM) {
                    TextField(
                        "https://example.com/song.mp3",
                        text: $viewModel.urlInput
                    )
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurface)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($isURLFieldFocused)
                    .disabled(viewModel.isWorking)
                    .onSubmit {
                        isURLFieldFocused = false
                        viewModel.startImport(store: store)
                    }

                    if !viewModel.urlInput.isEmpty && !viewModel.isWorking {
                        Button {
                            viewModel.clearInput()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear URL")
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
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl, borderColor: Theme.error.opacity(0.4)) {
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
        if let remaining = remainingFreeSlots, remaining <= 0 {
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

            if result.outcome == .quotaReached {
                let maxTracks = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to add more songs.")
                )
            }
        }
    }

    // MARK: - Bottom Bar

    @ViewBuilder
    private var bottomBar: some View {
        switch viewModel.phase {
        case .idle:
            Button {
                isURLFieldFocused = false
                viewModel.startImport(store: store)
            } label: {
                Text("Download & Import")
                    .font(Theme.Typography.titleMd)
                    .foregroundStyle(theme.inverseOnSurface)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canStart || store.libraryBusy)
            .opacity((!viewModel.canStart || store.libraryBusy) ? 0.5 : 1)

        case .downloading:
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

        case .importing:
            EmptyView()

        case .failed:
            Button {
                isURLFieldFocused = false
                viewModel.retry(store: store)
            } label: {
                Text("Try Again")
                    .font(Theme.Typography.titleMd)
                    .foregroundStyle(theme.inverseOnSurface)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(store.libraryBusy)

        case .completed(let result):
            VStack(spacing: Theme.Spacing.gutterSM) {
                if result.outcome == .added {
                    Button {
                        dismiss()
                        store.pageRequest = .songs
                    } label: {
                        Text("View in Library")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    viewModel.resetForAnother()
                } label: {
                    Text("Import Another")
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
}
