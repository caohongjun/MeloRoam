import SwiftUI
import MessageUI
import MeloRoamCore

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @AppStorage("appearance") private var appearance = AppearanceMode.dark

    @State private var showingStylePicker = false
    @State private var showingLanguagePicker = false
    @State private var showingMailComposer = false
    @State private var restoreAlertMessage: String?
    @State private var networkAccessPrompt: NetworkAccessPrompt?

    private var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header
                proCard
                playbackAudioSection
                appearanceSection
                librarySection
                supportSection
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.section)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .sheet(isPresented: $showingStylePicker) {
            PlayerStylePickerView(coverArt: store.player.current?.coverArt ?? store.songs.first?.coverArt)
                .environment(store)
                .environment(\.appTheme, theme)
                .environment(\.locale, store.appLanguage.locale)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLanguagePicker) {
            LanguagePickerView()
                .environment(store)
                .environment(\.appTheme, theme)
                .environment(\.locale, store.appLanguage.locale)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingMailComposer) {
            MailComposeSheet(
                recipient: LegalLinks.contactEmail,
                subject: feedbackSubject
            )
            .ignoresSafeArea()
        }
        .alert(
            "Restore Purchases",
            isPresented: Binding(
                get: { restoreAlertMessage != nil },
                set: { if !$0 { restoreAlertMessage = nil } })
        ) {
            Button("OK", role: .cancel) { restoreAlertMessage = nil }
        } message: {
            Text(restoreAlertMessage ?? "")
        }
        .networkAccessAlert($networkAccessPrompt)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Settings")
                .font(Theme.Typography.displayLgMobile)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text("v\(shortVersion)")
                .font(Theme.Typography.monoMd)
                .monospacedDigit()
                .foregroundStyle(theme.onSurfaceVariant)
        }
    }

    // MARK: 1. Pro Unlock Card

    @ViewBuilder
    private var proCard: some View {
        if store.pro.isPro {
            CarbonCard(
                padding: Theme.Spacing.gutterXL,
                cornerRadius: Theme.Radius.xl,
                borderColor: theme.accent.opacity(0.5)
            ) {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MeloRoam Pro")
                                .font(Theme.Typography.titleLg)
                                .foregroundStyle(theme.onSurface)
                            Text(L("Lifetime active · \(countedSongs(store.currentTrackCount))"))
                                .font(Theme.Typography.labelMd)
                                .monospacedDigit()
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                        Spacer()
                    }
                    restorePurchasesButton
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack(alignment: .top, spacing: Theme.Spacing.gutterMD) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Image(systemName: "seal.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(theme.accent)
                            Text("MeloRoam Pro")
                                .font(Theme.Typography.titleLg)
                                .foregroundStyle(theme.onSurface)
                        }
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Text("Lifetime")
                                .font(Theme.Typography.labelSm)
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(theme.accentSoft))
                                .overlay(Capsule().strokeBorder(theme.accent.opacity(0.4), lineWidth: 1))
                            Text("Pay once, own forever")
                                .font(Theme.Typography.labelMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if let price = store.pro.displayPrice {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(price)
                                .font(Theme.Typography.headlineMd)
                                .monospacedDigit()
                                .foregroundStyle(theme.onSurface)
                            Text("One-time")
                                .font(Theme.Typography.labelSm)
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                    }
                }

                Divider().overlay(theme.outlineVariant)

                VStack(alignment: .leading, spacing: Theme.Spacing.gutterXS) {
                    proBullet("Unlimited songs, playlists & folders")
                    proBullet("Exclusive player styles & themes")
                    proBullet("Advanced EQ & Audio Effects")
                }

                if store.pro.status == .unknown {
                    Button {
                        store.pro.presentPaywall(.manualUpgrade)
                    } label: {
                        Text("Retry Verification")
                            .font(Theme.Typography.labelLg)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        store.pro.presentPaywall(.manualUpgrade)
                    } label: {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Text(
                                store.pro.displayPrice.map { L("Unlock Pro · \($0)") }
                                    ?? L("Unlock Pro")
                            )
                            .font(Theme.Typography.labelLg)
                            .monospacedDigit()
                            Image(systemName: "arrow.right")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                }
                restorePurchasesButton
            }
            .padding(Theme.Spacing.gutterXL)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [theme.accentSoft.opacity(0.65), theme.surfaceContainer, theme.surfaceContainer],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .strokeBorder(theme.accent.opacity(0.5), lineWidth: 1)
            }
        }
    }

    private var restorePurchasesButton: some View {
        Button {
            networkAccessPrompt = NetworkAccessPrompt(purpose: .appStore) {
                Task {
                    await store.pro.restorePurchases()
                    if let message = store.pro.statusMessage {
                        restoreAlertMessage = message
                        store.pro.clearStatusMessage()
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if store.pro.isRestoring { ProgressView().controlSize(.small) }
                Text("Restore Purchases")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .disabled(store.pro.isRestoring || store.pro.isPurchasing || store.pro.isLoadingProduct)
    }

    private func proBullet(_ text: LocalizedStringKey) -> some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(theme.accent)
            Text(text)
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurface)
        }
    }

    // MARK: 1.5 Playback & Audio

    private var playbackAudioSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            sectionHeader("PLAYBACK & AUDIO")

            CarbonGroupedList {
                PlaybackOptions()
                Divider()
                NavigationLink {
                    EqualizerView()
                } label: {
                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Image(systemName: "slider.vertical.3")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(theme.accent)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Equalizer & Audio Effects")
                                .font(Theme.Typography.bodyMd)
                                .foregroundStyle(theme.onSurface)
                            Text("EQ, presets, reverb & more")
                                .font(Theme.Typography.labelMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(store.audioEffects.isEnabled ? L("On") : L("Off"))
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(
                                store.audioEffects.isEnabled ? theme.accent : theme.onSurfaceVariant
                            )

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
    }

    // MARK: 2. Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            sectionHeader("APPEARANCE")

            CarbonGroupedList {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    Text("Theme")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurface)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach([AppearanceMode.dark, .light, .system]) { mode in
                            let selected = appearance == mode
                            Button {
                                withAnimation(Theme.Motion.stateChange) { appearance = mode }
                            } label: {
                                Text(mode.title)
                                    .font(Theme.Typography.labelSm)
                                    .foregroundStyle(selected ? theme.inverseOnSurface : theme.onSurfaceVariant)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background {
                                        if selected { Capsule().fill(theme.inverseSurface) }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(Capsule().fill(theme.surfaceContainerHigh))
                    .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .padding(.horizontal, Theme.Spacing.gutterLG)
                .padding(.vertical, Theme.Spacing.gutterMD)

                Divider().overlay(theme.outlineVariant)

                NavigationLink {
                    ThemePickerView()
                } label: {
                    settingsRow(title: "Color Theme", trailing: store.effectiveColorTheme.displayName)
                }
                .buttonStyle(.plain)

                Divider().overlay(theme.outlineVariant)

                Button {
                    showingStylePicker = true
                } label: {
                    settingsRow(title: "Player Style", trailing: store.effectivePlayerStyle.displayName)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 3. Library

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            sectionHeader("LIBRARY")

            CarbonGroupedList {
                NavigationLink {
                    MusicFoldersView()
                } label: {
                    settingsRow(title: "Music Folders", trailing: folderLimitLabel)
                }
                .buttonStyle(.plain)

                Divider().overlay(theme.outlineVariant)

                Button {
                    Task { await store.refreshLibraryFromDisk() }
                } label: {
                    HStack {
                        Text("Refresh Library")
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurface)
                        Spacer()
                        if store.refreshingLibrary {
                            ProgressView().controlSize(.small).tint(theme.accent)
                        } else {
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
                .disabled(store.libraryBusy)

                Divider().overlay(theme.outlineVariant)

                Button {
                    Task { await store.refreshImportedMetadata(force: true) }
                } label: {
                    HStack {
                        Text("Refresh Metadata")
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurface)
                        Spacer()
                        if store.refreshingMetadata {
                            ProgressView().controlSize(.small).tint(theme.accent)
                        } else {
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
                .disabled(store.libraryBusy)

                ForEach(Array(store.legacyFavorites.enumerated()), id: \.element) { index, file in
                    Divider().overlay(theme.outlineVariant)
                    ShareLink(item: file) {
                        settingsRow(
                            title: "Export Legacy Favorites",
                            trailing: store.legacyFavorites.count > 1 ? "\(index + 1)" : nil)
                    }
                    .buttonStyle(.plain)
                }

                if store.importing || store.refreshingLibrary {
                    Divider().overlay(theme.outlineVariant)
                    LibraryProgressRow()
                        .padding(.horizontal, Theme.Spacing.gutterLG)
                        .padding(.vertical, Theme.Spacing.gutterMD)
                }
            }
        }
    }

    private var folderLimitLabel: String {
        if store.pro.isPro {
            return "\(store.linkedFolders.count)"
        }
        return "\(store.linkedFolders.count) / \(FeatureAccessPolicy.maxFreeLinkedFolders)"
    }

    // MARK: 4. Support & Legal

    private var feedbackSubject: String {
        "MeloRoam v\(shortVersion) Feedback"
    }

    private func confirmExternalLink(_ url: URL) {
        networkAccessPrompt = NetworkAccessPrompt(purpose: .externalLink) { openURL(url) }
    }

    private func openContactFeedback() {
        networkAccessPrompt = NetworkAccessPrompt(purpose: .externalLink) {
            if MFMailComposeViewController.canSendMail() {
                showingMailComposer = true
            } else {
                openURL(LegalLinks.contactURL(subject: feedbackSubject))
            }
        }
    }

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            sectionHeader("SUPPORT & LEGAL")

            CarbonGroupedList {
                Button {
                    showingLanguagePicker = true
                } label: {
                    settingsRow(title: "Language", trailing: store.appLanguage.nativeName)
                }
                .buttonStyle(.plain)

                Divider().overlay(theme.outlineVariant)

                Button {
                    openContactFeedback()
                } label: {
                    settingsRow(title: "Contact & Feedback", trailing: nil)
                }
                .buttonStyle(.plain)

                Divider().overlay(theme.outlineVariant)

                Button {
                    confirmExternalLink(LegalLinks.privacyPolicy)
                } label: {
                    settingsRow(title: "Privacy Policy", trailing: nil)
                }
                .buttonStyle(.plain)

                Divider().overlay(theme.outlineVariant)

                Button {
                    confirmExternalLink(LegalLinks.termsOfUse)
                } label: {
                    settingsRow(title: "Terms of Use", trailing: nil)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Theme.Typography.labelMd)
            .tracking(0.8)
            .foregroundStyle(theme.onSurfaceVariant)
            .padding(.horizontal, 4)
    }

    private func settingsRow(title: LocalizedStringKey, trailing: String?) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Text(title)
                .font(Theme.Typography.bodyMd)
                .foregroundStyle(theme.onSurface)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(Theme.Typography.labelMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .contentShape(Rectangle())
    }

    private var proPill: some View {
        Text("PRO")
            .font(Theme.Typography.labelSm)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(theme.accentSoft))
            .overlay(Capsule().strokeBorder(theme.accent.opacity(0.4), lineWidth: 1))
            .foregroundStyle(theme.accent)
    }
}

/// What an import or library refresh is doing, shown while one runs.
struct LibraryProgressRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    var body: some View {
        if store.importing || store.refreshingLibrary {
            HStack(spacing: Theme.Spacing.gutterSM) {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.accent)
                Text(store.importProgress)
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
            }
        }
    }
}

private struct MailComposeSheet: UIViewControllerRepresentable {
    let recipient: String
    let subject: String

    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients([recipient])
        vc.setSubject(subject)
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            dismiss()
        }
    }
}
