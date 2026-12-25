import SwiftUI
import UIKit
import MeloRoamCore

struct WiFiTransferView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var store
    @State private var viewModel = WiFiTransferViewModel()
    @State private var pulse = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.top, Theme.Spacing.gutterXL)
                    .padding(.bottom, Theme.Spacing.gutterMD)

                ScrollView {
                    VStack(spacing: Theme.Spacing.gutterXL) {
                        switch viewModel.phase {
                        case .starting:
                            startingContent
                        case .ready(let url, _, _):
                            readyContent(url: url)
                        case .connected(let deviceName, _):
                            transferringContent(deviceName: deviceName)
                        case .completed(let deviceName):
                            completedContent(deviceName: deviceName)
                        case .error(let failure):
                            errorContent(failure: failure)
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

            if let pending = viewModel.pendingApproval {
                approvalOverlay(pending)
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.stateChange, value: viewModel.pendingApproval)
        .animation(Theme.Motion.stateChange, value: viewModel.phase)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .onAppear {
            viewModel.start(store: store)
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onDisappear {
            viewModel.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                viewModel.suspend()
            } else if phase == .active {
                viewModel.resumeIfNeeded()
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
                viewModel.stop()
                dismiss()
            }

            Text("Wi-Fi Transfer")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .center)

            Color.clear
                .frame(width: 44, height: 44)
        }
    }

    // MARK: - Starting

    private var startingContent: some View {
        VStack(spacing: Theme.Spacing.gutterLG) {
            ProgressView()
                .tint(theme.accent)
                .scaleEffect(1.2)
            Text("Starting Wi-Fi service…")
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 96)
    }

    // MARK: - Ready to Connect

    private func readyContent(url: String) -> some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            wifiEmblem(icon: "wifi", active: true)
                .padding(.top, Theme.Spacing.gutterLG)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text("Ready to connect")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text("Connect your computer and iPhone to the same Wi-Fi network.")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }

            CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.accent)
                        Text("Open this address on your computer")
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                    }

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Text(verbatim: url)
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)

                        Button {
                            viewModel.copyAddress(url)
                        } label: {
                            Image(systemName: viewModel.copiedFeedback ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(viewModel.copiedFeedback ? Theme.success : theme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                                        .fill(theme.surfaceContainerHigh)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                                        .strokeBorder(theme.outlineVariant, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(viewModel.copiedFeedback ? "Copied" : "Copy address")
                    }
                    .padding(.horizontal, Theme.Spacing.gutterMD)
                    .padding(.vertical, Theme.Spacing.gutterMD)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .fill(theme.surfaceContainerLow)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .strokeBorder(theme.outlineVariant, lineWidth: 1)
                    }

                    Text("Page won’t open? Check your browser’s local network access. On a Mac, try Safari.")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let remaining = viewModel.remainingFreeSlots, remaining <= 0 {
                let maxTracks = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to transfer more music.")
                )
            } else if let remaining = viewModel.remainingFreeSlots {
                CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(theme.accent)
                        Text(L("\(countedSongs(remaining)) remaining in your free library."))
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text("Keep this screen open while transferring.")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)

                HStack(spacing: Theme.Spacing.gutterSM) {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 8, height: 8)
                    Text("Waiting for connection…")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                }
            }
            .padding(.top, Theme.Spacing.gutterXS)

            Text(verbatim: WiFiTransferFormat.displayList)
                .font(Theme.Typography.monoMd)
                .foregroundStyle(theme.onSurfaceVariant.opacity(0.8))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Connected / Transferring

    private func transferringContent(deviceName: String) -> some View {
        let isTransferring = !viewModel.items.isEmpty
        let percent = Int((viewModel.overallProgress * 100).rounded())

        return VStack(spacing: Theme.Spacing.gutterXL) {
            wifiEmblem(icon: "wifi", active: viewModel.hasActiveTransfers)
                .padding(.top, Theme.Spacing.gutterSM)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text(isTransferring ? "Transferring music" : "Connected")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                Text(
                    isTransferring
                        ? "Keep this screen open."
                        : "Select or drop music files in your computer’s browser."
                )
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurfaceVariant)
                .multilineTextAlignment(.center)

                HStack(spacing: 6) {
                    Circle()
                        .fill(Theme.success)
                        .frame(width: 8, height: 8)
                    Text(L("Connected · \(deviceName)"))
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .padding(.top, 2)
            }

            if viewModel.quotaReachedHit && !store.pro.isPro {
                let maxTracks = FeatureAccessPolicy.maxFreeTracks
                quotaBanner(
                    message: L("Free limit of \(maxTracks) songs reached. Upgrade to Pro to add the remaining songs.")
                )
            }

            if viewModel.storageFullHit {
                storageBanner
            }

            if isTransferring {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    HStack {
                        Text(L("\(viewModel.importedCount) of \(viewModel.items.count) songs imported"))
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

                    if viewModel.duplicateCount > 0 || viewModel.failedCount > 0 || viewModel.quotaSkippedCount > 0 {
                        transferCountPills
                    }

                    CarbonGroupedList {
                        ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                Divider().overlay(theme.outlineVariant)
                            }
                            transferItemRow(item)
                        }
                    }
                }
            } else {
                CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
                    VStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "arrow.up.doc")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(theme.accent)
                        Text("Ready to receive music")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                        Text(verbatim: WiFiTransferFormat.displayList)
                            .font(Theme.Typography.monoMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.gutterSM)
                }
            }
        }
    }

    // MARK: - Completed

    private func completedContent(deviceName: String) -> some View {
        let imported = viewModel.importedCount
        let totalSizeText = ByteCountFormatter.string(
            fromByteCount: viewModel.totalBytesImported, countStyle: .file)
        let summaryDetail =
            viewModel.importedFormatsSummary.isEmpty
            ? totalSizeText
            : "\(totalSizeText) · \(viewModel.importedFormatsSummary)"
        let problemItems = viewModel.items.filter { !$0.status.isImported }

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
                Text("Transfer Complete")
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
                    message: L(
                        "Some songs weren’t added because the free limit of \(maxTracks) songs was reached.")
                )
            }

            if viewModel.storageFullHit {
                storageBanner
            }

            if !problemItems.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                    transferCountPills
                    CarbonGroupedList {
                        ForEach(Array(problemItems.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                Divider().overlay(theme.outlineVariant)
                            }
                            transferItemRow(item)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Error

    private func errorContent(failure: WiFiTransferServerFailure) -> some View {
        let icon: String
        let title: LocalizedStringKey
        let message: LocalizedStringKey
        let showSettings: Bool

        switch failure {
        case .noWiFi:
            icon = "wifi.slash"
            title = "Not on Wi-Fi"
            message = "Connect your iPhone and computer to the same Wi-Fi network, then try again."
            showSettings = true
        case .localNetworkDenied:
            icon = "lock.shield"
            title = "Local Network Access Required"
            message = "Allow MeloRoam to access your local network in Settings to transfer music over Wi-Fi."
            showSettings = true
        case .portsUnavailable:
            icon = "exclamationmark.triangle"
            title = "Connection failed"
            message = "The transfer ports (1234–1236) are currently busy. Close other local servers and try again."
            showSettings = false
        case .networkInterrupted:
            icon = "wifi.exclamationmark"
            title = "Network interrupted"
            message = "Your Wi-Fi connection changed or disconnected. Reconnect to Wi-Fi and try again."
            showSettings = false
        case .startFailed:
            icon = "exclamationmark.circle"
            title = "Connection failed"
            message = "Couldn’t start the local transfer service. Check your Wi-Fi connection and try again."
            showSettings = false
        }

        return VStack(spacing: Theme.Spacing.gutterXL) {
            ZStack {
                Circle()
                    .fill(Theme.error.opacity(0.14))
                    .frame(width: 84, height: 84)
                Image(systemName: icon)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Theme.error)
            }
            .padding(.top, 56)

            VStack(spacing: Theme.Spacing.gutterSM) {
                Text(title)
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
            }

            VStack(spacing: Theme.Spacing.gutterMD) {
                Button {
                    viewModel.restart()
                } label: {
                    Text("Try Again")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)

                if showSettings {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text("Open Settings")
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
            .padding(.top, Theme.Spacing.gutterSM)
        }
    }

    // MARK: - Approval Modal Overlay

    private func approvalOverlay(_ pending: WiFiTransferViewModel.PendingApproval) -> some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl, elevated: true) {
                VStack(spacing: Theme.Spacing.gutterLG) {
                    RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                        .fill(theme.accentSoft)
                        .frame(width: 52, height: 52)
                        .overlay {
                            Image(systemName: "laptopcomputer")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }

                    VStack(spacing: Theme.Spacing.gutterXS) {
                        Text("Allow Connection?")
                            .font(Theme.Typography.headlineMd)
                            .foregroundStyle(theme.onSurface)
                        Text("A device is trying to connect to your iPhone to transfer music.")
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                    }

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(theme.onSurfaceVariant)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pending.deviceName)
                                .font(Theme.Typography.titleMd)
                                .foregroundStyle(theme.onSurface)
                                .lineLimit(1)
                            Text(verbatim: pending.clientIP)
                                .font(Theme.Typography.monoMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Theme.Spacing.gutterMD)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .fill(theme.surfaceContainer)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .strokeBorder(theme.outlineVariant, lineWidth: 1)
                    }

                    VStack(spacing: Theme.Spacing.gutterSM) {
                        Button {
                            viewModel.approvePendingConnection()
                        } label: {
                            Text("Allow")
                                .font(Theme.Typography.titleMd)
                                .foregroundStyle(theme.inverseOnSurface)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Capsule().fill(theme.accent))
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.declinePendingConnection()
                        } label: {
                            Text("Decline")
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
            .padding(.horizontal, Theme.Spacing.pageMargin)
        }
    }

    // MARK: - Bottom Bar

    @ViewBuilder
    private var bottomBar: some View {
        switch viewModel.phase {
        case .completed:
            VStack(spacing: Theme.Spacing.gutterSM) {
                if viewModel.importedCount > 0 {
                    ViewImportedSongsButton(songIDs: viewModel.importedSongIDs)
                } else {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    viewModel.transferAgain()
                } label: {
                    Text("Transfer Again")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(theme.surfaceContainer))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

        case .ready, .connected, .starting:
            Button {
                viewModel.stop()
                dismiss()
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

        case .error:
            EmptyView()
        }
    }

    // MARK: - Reusable Subviews

    private func wifiEmblem(icon: String, active: Bool) -> some View {
        ZStack {
            Circle()
                .fill(theme.accent.opacity(active ? (pulse ? 0.16 : 0.08) : 0.08))
                .frame(width: 96, height: 96)
                .scaleEffect(active && pulse ? 1.08 : 0.96)
            Circle()
                .fill(theme.accentSoft.opacity(0.8))
                .frame(width: 68, height: 68)
                .overlay(Circle().strokeBorder(theme.accent.opacity(0.45), lineWidth: 1))
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.accent)
        }
    }

    private var transferCountPills: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            if viewModel.duplicateCount > 0 {
                countPill(
                    text: L("\(viewModel.duplicateCount) duplicate"),
                    color: Theme.warning
                )
            }
            if viewModel.quotaSkippedCount > 0 {
                countPill(
                    text: L("\(viewModel.quotaSkippedCount) limit reached"),
                    color: Theme.warning
                )
            }
            if viewModel.failedCount > 0 {
                countPill(
                    text: L("\(viewModel.failedCount) failed"),
                    color: Theme.error
                )
            }
            Spacer(minLength: 0)
        }
    }

    private func countPill(text: String, color: Color) -> some View {
        Text(text)
            .font(Theme.Typography.labelSm)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    private func transferItemRow(_ item: WiFiTransferItem) -> some View {
        let sizeText = ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file)

        return HStack(spacing: Theme.Spacing.gutterMD) {
            RoundedRectangle(cornerRadius: Theme.Radius.sm + 2, style: .continuous)
                .fill(theme.surfaceContainerHigh)
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.onSurfaceVariant)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.filename)
                    .font(Theme.Typography.bodyMd.weight(.medium))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)

                Text(itemSubtitle(item: item, sizeText: sizeText))
                    .font(Theme.Typography.labelSm)
                    .monospacedDigit()
                    .foregroundStyle(itemSubtitleColor(for: item.status))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            itemStatusBadge(item)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
    }

    private func itemSubtitle(item: WiFiTransferItem, sizeText: String) -> String {
        switch item.status {
        case .waiting:
            return "\(sizeText) · \(L("Waiting"))"
        case .uploading:
            let pct = Int((item.progress * 100).rounded())
            return "\(sizeText) · \(pct)%"
        case .importing:
            return "\(sizeText) · \(L("Importing…"))"
        case .imported:
            return sizeText
        case .duplicate:
            return "\(sizeText) · \(L("Duplicate skipped"))"
        case .unsupported:
            return L("Unsupported format")
        case .quotaReached:
            return L("Free library limit reached")
        case .storageFull:
            return L("Not enough storage")
        case .failed:
            return L("Transfer failed")
        }
    }

    private func itemSubtitleColor(for status: WiFiTransferItem.Status) -> Color {
        switch status {
        case .duplicate, .quotaReached: Theme.warning
        case .unsupported, .storageFull, .failed: Theme.error
        default: theme.onSurfaceVariant
        }
    }

    @ViewBuilder
    private func itemStatusBadge(_ item: WiFiTransferItem) -> some View {
        switch item.status {
        case .waiting:
            Circle()
                .strokeBorder(theme.outlineVariant, lineWidth: 1.5)
                .frame(width: 20, height: 20)
        case .uploading, .importing:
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
        case .unsupported, .storageFull, .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(Theme.error)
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

    private var storageBanner: some View {
        CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Image(systemName: "internaldrive.fill")
                    .foregroundStyle(Theme.error)
                Text("Not enough storage space on this iPhone to save more songs.")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
