import SwiftUI
import UIKit
import MeloRoamCore

struct ShareImportView: View {
    let viewModel: ShareImportViewModel
    let onDone: () -> Void
    let onCancel: () -> Void

    private let theme = ShareTheme.current
    @State private var expandReadyDetails = false
    @State private var expandDuplicateDetails = false
    @State private var expandFailedDetails = false

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                switch viewModel.phase {
                case .receiving:
                    if viewModel.showsProgressScreen {
                        receivingContent
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .completed:
                    completedContent
                case .partial:
                    partialContent
                case .failed(let message):
                    failedContent(message: message)
                }
            }
            .animation(.easeOut(duration: 0.18), value: viewModel.phase)
            .animation(.easeOut(duration: 0.18), value: viewModel.showsProgressScreen)
        }
        .preferredColorScheme(ShareTheme.preferredColorScheme)
        .environment(\.locale, ShareLocalization.locale)
    }

    // MARK: - 02 Receiving

    private var receivingContent: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    onCancel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(theme.surface))
                        .overlay(Circle().strokeBorder(theme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SL("Cancel"))
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            appBadge
                .padding(.top, 12)

            VStack(spacing: 6) {
                Text(SL("Receiving Music"))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.onSurface)
                Text(
                    viewModel.totalCount == 1
                        ? SL("Saving 1 song for MeloRoam…")
                        : SL("Saving \(viewModel.totalCount) songs for MeloRoam…")
                )
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
            }
            .padding(.top, 18)
            .padding(.horizontal, 24)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Divider().overlay(theme.border)
                        }
                        fileRow(row)
                    }
                }
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(theme.border, lineWidth: 1)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 20)
            }
            .scrollIndicators(.never)

            VStack(spacing: 10) {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.elevated)
                        Capsule()
                            .fill(theme.accent)
                            .frame(width: max(12, width * viewModel.overallProgress))
                            .animation(.easeOut(duration: 0.2), value: viewModel.overallProgress)
                    }
                }
                .frame(height: 8)

                Text(SL("Receiving… \(viewModel.completedCount) / \(viewModel.totalCount)"))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }

    private func fileRow(_ row: ShareReceiveRow) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.elevated)
                    .frame(width: 38, height: 38)
                Image(systemName: "music.note")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(row.filename)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let size = row.fileSize {
                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(theme.secondary)
                } else {
                    Text(statusSubtitle(for: row.status))
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            rowIndicator(for: row.status)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func statusSubtitle(for status: ShareReceiveRow.Status) -> String {
        switch status {
        case .waiting: return SL("Waiting…")
        case .receiving: return SL("Receiving…")
        case .received: return SL("Ready")
        case .duplicate: return SL("Already queued")
        case .failed(let reason): return reason
        }
    }

    @ViewBuilder
    private func rowIndicator(for status: ShareReceiveRow.Status) -> some View {
        switch status {
        case .waiting:
            Circle()
                .stroke(theme.border, lineWidth: 2.5)
                .frame(width: 24, height: 24)
        case .receiving(let progress):
            ZStack {
                Circle()
                    .stroke(theme.elevated, lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(0.15, progress))
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 24, height: 24)
        case .received:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(theme.success)
        case .duplicate:
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(theme.warning)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(theme.error)
        }
    }

    // MARK: - 03 Completed

    private var completedContent: some View {
        VStack(spacing: 0) {
            Spacer()

            statusEmblem(symbol: "checkmark", color: theme.accent)

            VStack(spacing: 10) {
                Text(SL("Ready to Import"))
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(theme.onSurface)

                Text(
                    viewModel.receivedRows.count == 1
                        ? SL("1 song saved for MeloRoam. Open MeloRoam to add it to your library.")
                        : SL(
                            "\(viewModel.receivedRows.count) songs saved for MeloRoam. Open MeloRoam to add them to your library."
                        )
                )
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            }
            .padding(.top, 24)
            .padding(.horizontal, 24)

            Spacer()

            doneButton
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
        }
    }

    // MARK: - 04 Partial

    private var partialContent: some View {
        let readyCount = viewModel.receivedRows.count
        let duplicateCount = viewModel.duplicateRows.count
        let failedCount = viewModel.failedRows.count

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    statusEmblem(symbol: "exclamationmark", color: theme.accent)
                        .padding(.top, 44)

                    VStack(spacing: 8) {
                        Text(SL("Import Finished"))
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(theme.onSurface)

                        Text(partialSummaryText(ready: readyCount, duplicates: duplicateCount, failed: failedCount))
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(theme.secondary)
                            .multilineTextAlignment(.center)

                        if readyCount > 0 {
                            Text(SL("Open MeloRoam to add ready songs to your library."))
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(theme.secondary.opacity(0.85))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 24)

                    VStack(spacing: 0) {
                        if readyCount > 0 {
                            summaryDisclosureRow(
                                icon: "checkmark.circle.fill",
                                iconColor: theme.success,
                                title: readyCount == 1 ? SL("1 ready") : SL("\(readyCount) ready"),
                                expanded: $expandReadyDetails,
                                rows: viewModel.receivedRows
                            )
                        }
                        if duplicateCount > 0 {
                            if readyCount > 0 { Divider().overlay(theme.border) }
                            summaryDisclosureRow(
                                icon: "minus.circle.fill",
                                iconColor: theme.warning,
                                title: duplicateCount == 1
                                    ? SL("1 already queued")
                                    : SL("\(duplicateCount) already queued"),
                                expanded: $expandDuplicateDetails,
                                rows: viewModel.duplicateRows
                            )
                        }
                        if failedCount > 0 {
                            if readyCount > 0 || duplicateCount > 0 { Divider().overlay(theme.border) }
                            summaryDisclosureRow(
                                icon: "exclamationmark.circle.fill",
                                iconColor: theme.error,
                                title: failedCount == 1 ? SL("1 failed") : SL("\(failedCount) failed"),
                                expanded: $expandFailedDetails,
                                rows: viewModel.failedRows
                            )
                        }
                    }
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.border, lineWidth: 1)
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.never)

            doneButton
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
        }
    }

    private func partialSummaryText(ready: Int, duplicates: Int, failed: Int) -> String {
        var parts: [String] = []
        if ready > 0 {
            parts.append(ready == 1 ? SL("1 song ready") : SL("\(ready) songs ready"))
        }
        if duplicates > 0 {
            parts.append(duplicates == 1 ? SL("1 duplicate skipped") : SL("\(duplicates) duplicates skipped"))
        }
        if failed > 0 {
            parts.append(failed == 1 ? SL("1 failed") : SL("\(failed) failed"))
        }
        return parts.joined(separator: ", ") + "."
    }

    private func summaryDisclosureRow(
        icon: String,
        iconColor: Color,
        title: String,
        expanded: Binding<Bool>,
        rows: [ShareReceiveRow]
    ) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    expanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 20))
                        .foregroundStyle(iconColor)

                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.onSurface)

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                        .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded.wrappedValue {
                Divider().overlay(theme.border)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.filename)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(theme.onSurface)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if case .failed(let reason) = row.status {
                                Text(reason)
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(theme.secondary)
                            } else if let size = row.fileSize {
                                Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(theme.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(theme.elevated.opacity(0.45))
            }
        }
    }

    // MARK: - Failed

    private func failedContent(message: String?) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    statusEmblem(symbol: "exclamationmark", color: theme.error)
                        .padding(.top, 56)

                    VStack(spacing: 8) {
                        Text(SL("Couldn’t Receive Music"))
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(theme.onSurface)

                        Text(
                            message
                                ?? SL(
                                    "None of the shared files could be saved. Supported formats: MP3, AAC, M4A, ALAC, FLAC, WAV, AIFF."
                                )
                        )
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(theme.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 300)
                    }
                    .padding(.horizontal, 24)

                    if !viewModel.failedRows.isEmpty {
                        VStack(spacing: 0) {
                            summaryDisclosureRow(
                                icon: "exclamationmark.circle.fill",
                                iconColor: theme.error,
                                title: viewModel.failedRows.count == 1
                                    ? SL("1 failed")
                                    : SL("\(viewModel.failedRows.count) failed"),
                                expanded: $expandFailedDetails,
                                rows: viewModel.failedRows
                            )
                        }
                        .background(theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(theme.border, lineWidth: 1)
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.never)

            doneButton
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
        }
    }

    // MARK: - Shared Components

    private var appBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.surface)
                .frame(width: 64, height: 64)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(theme.border, lineWidth: 1)
                }

            if let uiImage = UIImage(named: "AppIcon") {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
        }
        .accessibilityHidden(true)
    }

    private func statusEmblem(symbol: String, color: Color) -> some View {
        ZStack {
            Circle()
                .stroke(color, lineWidth: 3)
                .frame(width: 68, height: 68)
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(color)
        }
        .accessibilityHidden(true)
    }

    private var doneButton: some View {
        Button(action: onDone) {
            Text(SL("Done"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accentForeground)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.accent)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
