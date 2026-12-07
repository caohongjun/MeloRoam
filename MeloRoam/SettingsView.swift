import SwiftUI
import MeloRoamCore

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @AppStorage("appearance") private var appearance = AppearanceMode.system

    @State private var showingStylePicker = false
    @State private var restoreAlertMessage: String?

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            proStatusSection
            musicSection
            appearanceSection
            supportSection
        }
        .scrollIndicators(.never)
        .listSectionSpacing(.compact)
        .navigationTitle("Settings")
        .pageBackground()
        .sheet(isPresented: $showingStylePicker) {
            PlayerStylePickerView(coverArt: store.player.current?.coverArt)
                .environment(store)
                .environment(\.appTheme, theme)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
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
    }

    // MARK: 1. Pro Status Card

    private var proStatusSection: some View {
        Section {
            if store.pro.isPro {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title2)
                        .foregroundStyle(theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MeloRoam Pro")
                            .font(.headline)
                        Text(String(localized: "One-time purchase active · \(countedSongs(store.currentTrackCount))"))
                            .font(.caption)
                            .foregroundStyle(theme.secondary)
                            .monospacedDigit()
                    }
                }
                .padding(.vertical, 4)
            } else if store.pro.status == .unknown {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Purchase status unavailable", systemImage: "exclamationmark.triangle")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Retry") {
                            Task { await store.pro.refreshEntitlements() }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }
                    trackQuotaBar
                }
                .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Free Plan")
                                .font(.headline)
                            Text("\(store.currentTrackCount) / \(FeatureAccessPolicy.maxFreeTracks) songs")
                                .font(.subheadline)
                                .foregroundStyle(theme.secondary)
                                .monospacedDigit()
                        }
                        Spacer()
                        Button("Upgrade to Pro") {
                            store.pro.presentPaywall(.manualUpgrade)
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                    }
                    trackQuotaBar
                }
                .padding(.vertical, 4)
            }
        }
        .listRowBackground(theme.surface)
    }

    private var trackQuotaBar: some View {
        let ratio = min(1.0, Double(store.currentTrackCount) / Double(FeatureAccessPolicy.maxFreeTracks))
        return ProgressView(value: ratio)
            .tint(store.currentTrackCount >= FeatureAccessPolicy.maxFreeTracks ? .orange : theme.accent)
    }

    // MARK: 2. Music

    private var musicSection: some View {
        Section("Music") {
            Button {
                store.requestImportFiles()
            } label: {
                Label("Import Music", systemImage: "plus")
                    .foregroundStyle(.primary)
            }
            .disabled(store.libraryBusy)

            NavigationLink {
                MusicFoldersView()
            } label: {
                HStack {
                    Label("Music Folders", systemImage: "folder")
                    Spacer()
                    Text(folderLimitLabel)
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                        .monospacedDigit()
                }
            }

            Button {
                Task { await store.refreshLibraryFromDisk() }
            } label: {
                HStack {
                    Label("Refresh Library", systemImage: "arrow.clockwise")
                        .foregroundStyle(.primary)
                    Spacer()
                    if store.refreshingLibrary { ProgressView() }
                }
            }
            .disabled(store.libraryBusy)

            Button {
                Task { await store.refreshImportedMetadata(force: true) }
            } label: {
                HStack {
                    Label("Refresh Metadata", systemImage: "arrow.clockwise")
                        .foregroundStyle(.primary)
                    Spacer()
                    if store.refreshingMetadata { ProgressView() }
                }
            }
            .disabled(store.libraryBusy)

            if FeatureAccessPolicy.canUseDuplicateReview(status: store.pro.status) {
                NavigationLink {
                    DuplicateReviewView()
                } label: {
                    Label("Duplicate Review", systemImage: "square.on.square")
                }
                .disabled(store.libraryBusy)
            } else {
                Button {
                    store.pro.presentPaywall(.duplicateReview)
                } label: {
                    HStack {
                        Label("Duplicate Review", systemImage: "square.on.square")
                            .foregroundStyle(.primary)
                        Spacer()
                        proPill
                    }
                }
                .disabled(store.libraryBusy)
            }

            LibraryProgressRow()
        }
        .listRowBackground(theme.surface)
    }

    private var folderLimitLabel: String {
        if store.pro.isPro {
            return "\(store.linkedFolders.count)"
        }
        return "\(store.linkedFolders.count) / \(FeatureAccessPolicy.maxFreeLinkedFolders)"
    }

    // MARK: 3. Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Appearance Mode", selection: $appearance) {
                ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            NavigationLink {
                ThemePickerView()
            } label: {
                HStack {
                    Label("Color Theme", systemImage: "paintpalette")
                    Spacer()
                    Text(store.effectiveColorTheme.displayName)
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                }
            }

            Button {
                showingStylePicker = true
            } label: {
                HStack {
                    Label("Player Style", systemImage: "opticaldisc")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(store.effectivePlayerStyle.displayName)
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.secondary.opacity(0.6))
                }
            }
        }
        .listRowBackground(theme.surface)
    }

    // MARK: 4. Support & About

    private var supportSection: some View {
        Section("Support & About") {
            Button {
                Task {
                    await store.pro.restorePurchases()
                    if let message = store.pro.statusMessage {
                        restoreAlertMessage = message
                        store.pro.clearStatusMessage()
                    }
                }
            } label: {
                HStack {
                    Label("Restore Purchases", systemImage: "arrow.counterclockwise")
                        .foregroundStyle(.primary)
                    Spacer()
                    if store.pro.isRestoring { ProgressView() }
                }
            }
            .disabled(store.pro.isRestoring || store.pro.isPurchasing)

            Button {
                openURL(LegalLinks.privacyPolicy)
            } label: {
                Label("Privacy Policy", systemImage: "hand.raised")
                    .foregroundStyle(.primary)
            }
            Button {
                openURL(LegalLinks.termsOfUse)
            } label: {
                Label("Terms of Use", systemImage: "doc.text")
                    .foregroundStyle(.primary)
            }
            Button {
                openURL(LegalLinks.contact)
            } label: {
                Label("Contact / Feedback", systemImage: "envelope")
                    .foregroundStyle(.primary)
            }

            NavigationLink {
                OpenSourceLicensesView()
            } label: {
                Label("Open-source Licenses", systemImage: "doc.plaintext")
            }

            HStack {
                Label("Version", systemImage: "info.circle")
                Spacer()
                Text(appVersionText)
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .monospacedDigit()
            }
        }
        .listRowBackground(theme.surface)
    }

    private var proPill: some View {
        Text("PRO")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(theme.accent.opacity(0.18), in: Capsule())
            .foregroundStyle(theme.accent)
    }
}

/// What an import or library refresh is doing, shown while one runs.
struct LibraryProgressRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    var body: some View {
        if store.importing || store.refreshingLibrary {
            HStack {
                ProgressView()
                Text(store.importProgress).foregroundStyle(theme.secondary)
            }
        }
    }
}
