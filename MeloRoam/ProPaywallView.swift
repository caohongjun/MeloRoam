import SwiftUI
import MeloRoamCore

struct ProWordmark: View {
    @Environment(\.appTheme) private var theme
    var font = Theme.Typography.headlineMd

    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: "MeloRoam").foregroundStyle(theme.onSurface)
            Text(verbatim: "Pro").italic().foregroundStyle(theme.accent)
        }
        .font(font.bold()).tracking(-0.7).lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }
}

/// Unified crown entry for the top-right of first-level pages.
struct ProEntryBadge: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "crown.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [theme.accent, theme.accent.mix(with: .white, by: 0.35)],
                        startPoint: .top, endPoint: .bottom))
                .overlay {
                    if !reduceMotion {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .white.opacity(0.9), location: 0.5),
                                        .init(color: .clear, location: 1),
                                    ],
                                    startPoint: .leading, endPoint: .trailing))
                            .frame(width: 12)
                            .rotationEffect(.degrees(20))
                            .offset(x: sweeping ? 22 : -22)
                            .mask {
                                Image(systemName: "crown.fill")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                    }
                }
                .frame(width: 44, height: 44)
                .background(Capsule().fill(theme.accent.opacity(0.10)))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Explore Pro")
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) { sweeping = false }
                withAnimation(.linear(duration: 0.8)) { sweeping = true }
                try? await Task.sleep(for: .seconds(0.8))
                guard !Task.isCancelled else { break }
                withTransaction(reset) { sweeping = false }
                try? await Task.sleep(for: .seconds(4.2))
            }
        }
    }
}

private struct ProArtwork: View {
    @Environment(\.appTheme) private var theme
    let coverArt: String?
    let diameter: CGFloat

    var body: some View {
        ZStack {
            VinylArtworkView(coverArt: coverArt, isPlaying: false, isExpanded: false, diameter: diameter)
                .offset(x: diameter * 0.33)
            sleeve
                .frame(width: diameter, height: diameter)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.md).strokeBorder(.white.opacity(0.22)))
                .rotationEffect(.degrees(-8))
                .shadow(color: .black.opacity(0.3), radius: 9, y: 8)
                .offset(x: -diameter * 0.33)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .accessibilityHidden(true)
    }

    private var sleeve: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [theme.accent, theme.accent.mix(with: .white, by: 0.58)],
                           startPoint: .top, endPoint: .bottom)
            Canvas { canvas, size in
                let d = Double(size.width)
                canvas.fill(Path(ellipseIn: CGRect(x: 0.49*d, y: 0.27*d, width: 0.36*d, height: 0.36*d)),
                            with: .color(.white.opacity(0.82)))
                for layer in 0..<5 {
                    let n = Double(layer)
                    var ridge = Path()
                    ridge.move(to: CGPoint(x: 0, y: d))
                    for i in 0...150 {
                        let x = Double(i)/150
                        let y = 0.46 + n*0.077 + 0.082*sin(x*5+n*0.8) + 0.032*cos(x*11+n)
                        let texture = 0.008*sin(x*105+n) + 0.009*cos(x*61-n)
                        ridge.addLine(to: CGPoint(x: x*d, y: (y+texture)*d))
                    }
                    ridge.addLine(to: CGPoint(x: d, y: d))
                    ridge.closeSubpath()
                    let shadow = theme.accent.mix(with: .black, by: 0.42+n*0.13)
                    canvas.fill(ridge, with: .color(shadow.opacity(0.36+n*0.16)))
                }
                for i in 0..<68 {
                    let t = Double(i)/68
                    let x = 0.65 - 0.09*sin(t*5) + 0.18*t*sin(t*791)
                    let rect = CGRect(x: d*x, y: d*(0.69+t*0.31), width: d*(0.025+0.02*cos(t*562)), height: 0.6)
                    canvas.fill(Path(rect), with: .color(.white.opacity(0.38)))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Afterglow").font(.system(size: diameter*0.155, design: .serif).italic())
                Text(verbatim: "M E L O R O A M").font(.system(size: diameter*0.035, weight: .semibold))
                Spacer()
                Text(verbatim: "S T E R E O").font(.system(size: diameter*0.035, design: .monospaced))
            }
            .foregroundStyle(.white).padding(diameter*0.07)
        }
    }
}

struct ProPaywallView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var networkAccessPrompt: NetworkAccessPrompt?
    @State private var comparing = false
    @State private var preview: ProUpgradeReason?
    @State private var sampleTheme: AppColorThemeOption = .systemDefault
    @State private var opened = false
    let context: PaywallPresentationContext

    private enum StoreAction { case price, buy, restore }
    private var pro: ProEntitlementStore { store.pro }
    private var compact: Bool {
        !comparing && !showResult && !typeSize.isAccessibilitySize &&
            [.songLimit, .folderLimit, .playlistLimit, .duplicateReview, .batchEditing, .dailyMix].contains(context.reason)
    }
    private var cover: String? { store.player.current?.coverArt ?? store.songs.first?.coverArt }
    private var freeCount: Int { min(context.selectedCount ?? 0, store.remainingFreeSlots ?? 0) }
    private var showResult: Bool { pro.isPro || pro.isPendingPurchase }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: Theme.Spacing.gutterLG) {
                    if showResult { result }
                    else if comparing { comparison }
                    else if compact { prompt }
                    else { overview }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.vertical, Theme.Spacing.gutterSM)
            }
            .id(comparing)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            footer
        }
        .background {
            theme.background.ignoresSafeArea()
            if !compact && !comparing {
                RadialGradient(colors: [theme.accent.opacity(0.28), .clear],
                               center: UnitPoint(x: 0.46, y: showResult ? 0.38 : 0.16),
                               startRadius: 10, endRadius: 285).ignoresSafeArea()
            }
        }
        .tint(theme.accent)
        .presentationDetents(compact ? [.height(456), .large] : [.large])
        .presentationDragIndicator(compact ? .visible : .hidden)
        .interactiveDismissDisabled(pro.busy)
        .networkAccessAlert($networkAccessPrompt)
        .task {
            guard !opened else { return }
            opened = true
            sampleTheme = context.previewTheme ?? store.effectiveColorTheme
            if context.reason == .playerStyle { preview = .playerStyle }
            if context.restoreOnOpen { perform(.restore) }
        }
    }

    private var header: some View {
        HStack {
            if comparing && !showResult {
                Button { comparing = false } label: { Label("Back", systemImage: "chevron.left") }
            } else if compact {
                Label("MeloRoam Pro", systemImage: contextIcon)
                    .font(Theme.Typography.labelMd)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(theme.accent.opacity(0.13), in: Capsule())
            } else if !showResult {
                Button("Compare benefits") { comparing = true }
            }
            Spacer()
            CarbonIconButton(systemName: "xmark", accessibilityLabel: "Close Pro unlock screen",
                             foreground: theme.onSurface) { pro.dismissPaywall() }
        }
        .buttonStyle(.plain).foregroundStyle(theme.accent).font(Theme.Typography.labelLg)
        .padding(.horizontal, Theme.Spacing.pageMargin).padding(.top, Theme.Spacing.gutterMD)
        .disabled(pro.busy)
    }

    private var overview: some View {
        VStack(spacing: Theme.Spacing.gutterMD) {
            if let preview {
                previewCard(preview)
            } else {
                ProArtwork(coverArt: cover, diameter: pro.statusMessage == nil ? 154 : 116)
            }
            ProWordmark(font: Theme.Typography.displayLgMobile)
            Text(contextMessage).font(Theme.Typography.bodyMd).foregroundStyle(theme.onSurfaceVariant)
                .multilineTextAlignment(.center)
            VStack(spacing: 0) {
                benefit(.songLimit, "infinity", "Unlimited library", "Unlimited songs, playlists & folders")
                benefit(.playerStyle, "opticaldisc", "Player styles & themes", "Preview Vinyl, Cassette and exclusive colors.")
                benefit(.audioEffects, "waveform", "Advanced EQ & Audio Effects", "Presets, bass boost, reverb and preamp")
                benefit(.dailyMix, "sun.max.fill", "Your Daily Mix", "A fresh mix from your library every day.")
                benefit(.duplicateReview, "square.on.square", "Advanced duplicate management", "Compare copies and choose which to keep.")
            }
        }
    }

    private func benefit(_ reason: ProUpgradeReason, _ icon: String, _ name: LocalizedStringKey,
                         _ description: LocalizedStringKey) -> some View {
        Button {
            if reason == .songLimit || reason == .duplicateReview || reason == .dailyMix {
                comparing = true
            } else {
                preview = preview == reason ? nil : reason
            }
        } label: {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(theme.accent).frame(width: 40, height: 40)
                    .background(theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: Theme.Radius.md))
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(Theme.Typography.bodyLg.weight(.semibold)).foregroundStyle(theme.onSurface)
                    Text(description).font(Theme.Typography.labelMd).foregroundStyle(theme.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: preview == reason ? "chevron.down" : "chevron.right")
                    .font(.caption).foregroundStyle(theme.onSurfaceVariant)
            }
            .padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func previewCard(_ reason: ProUpgradeReason) -> some View {
        if reason == .playerStyle {
            let colors = store.appearance.theme.library(for: sampleTheme)
            VStack(spacing: Theme.Spacing.gutterXS) {
                HStack(spacing: 16) {
                    VinylArtworkView(coverArt: cover, isPlaying: true, isExpanded: true, diameter: 96)
                    CassetteArtworkView(coverArt: cover, caption: store.player.current?.album ?? "MeloRoam",
                                        isPlaying: true)
                        .frame(maxWidth: 160)
                        .environment(\.appTheme, colors)
                }
                .padding(.horizontal, 12)
                Text(sampleTheme.displayName).font(Theme.Typography.titleMd).foregroundStyle(colors.accent)
                HStack(spacing: 2) {
                    ForEach(AppColorThemeOption.allCases) { option in
                        Button { sampleTheme = option } label: {
                            Circle().fill(store.appearance.theme.library(for: option).accent)
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if option == sampleTheme { Image(systemName: "checkmark").foregroundStyle(colors.background) }
                                }
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(option.displayName)
                        .accessibilityAddTraits(option == sampleTheme ? .isSelected : [])
                    }
                }
            }
            .frame(maxWidth: .infinity).padding(.top, Theme.Spacing.gutterMD)
            .background(colors.background, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
        } else {
            CarbonCard(padding: Theme.Spacing.gutterLG) {
                VStack {
                    Text("Audio Presets").font(Theme.Typography.titleMd)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(0..<AudioEffectsConfiguration.bandCount, id: \.self) { index in
                            Capsule().fill(theme.accent).frame(height: 38 + CGFloat(AudioEffectPreset.vocal.bandGains[index]) * 6)
                        }
                    }
                    Text(AudioEffectPreset.vocal.localizedTitle).font(Theme.Typography.labelMd)
                }.foregroundStyle(theme.onSurface)
            }
        }
    }

    private var comparison: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Compare benefits").font(Theme.Typography.headlineLg).padding(.bottom, 12)
            comparisonRow("MeloRoam", L("Free"), "Pro")
            comparisonRow("Songs", String(FeatureAccessPolicy.maxFreeTracks), L("Unlimited"))
            comparisonRow("Playlists", String(FeatureAccessPolicy.maxFreePlaylists), L("Unlimited"))
            comparisonRow("Music Folders", String(FeatureAccessPolicy.maxFreeLinkedFolders), L("Unlimited"))
            comparisonRow("Offline playback", "✓", "✓")
            comparisonRow("Player Style", PlayerStyleOption.classic.displayName, L("Classic, Vinyl & Cassette"))
            comparisonRow("Color Theme", AppColorThemeOption.systemDefault.displayName, L("All themes"))
            comparisonRow("Equalizer", L("Basic"), L("Advanced"))
            comparisonRow("Batch Tags & Artwork", L("Preview"), L("Apply"))
            comparisonRow("Your Daily Mix", "—", "✓")
            comparisonRow("Duplicates", L("Detection"), L("Management"))
        }
        .foregroundStyle(theme.onSurface)
    }

    private func comparisonRow(_ title: LocalizedStringKey, _ standard: String, _ paid: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Text(standard).foregroundStyle(theme.onSurfaceVariant).frame(maxWidth: .infinity)
                Text(paid).foregroundStyle(theme.accent).fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .multilineTextAlignment(.center).font(Theme.Typography.bodyMd)
            .padding(.vertical, 12).frame(minHeight: 47)
            .accessibilityElement(children: .combine)
            Divider().overlay(theme.outlineVariant)
        }
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            Text(contextTitle).font(Theme.Typography.headlineMd)
                .foregroundStyle(theme.onSurface).accessibilityAddTraits(.isHeader)
            Text(contextMessage).font(Theme.Typography.bodyMd).foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            if context.reason == .songLimit {
                HStack {
                    Text("Free library")
                    Spacer()
                    Text(verbatim: "\(store.currentTrackCount) / \(FeatureAccessPolicy.maxFreeTracks)").monospacedDigit()
                }
                .font(Theme.Typography.labelLg).foregroundStyle(theme.onSurface)
                ProgressView(value: Double(min(store.currentTrackCount, FeatureAccessPolicy.maxFreeTracks)),
                             total: Double(FeatureAccessPolicy.maxFreeTracks))
            }
            Button("Compare benefits") { comparing = true }
                .frame(maxWidth: .infinity, minHeight: 44).font(Theme.Typography.labelLg)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var result: some View {
        VStack(spacing: Theme.Spacing.gutterLG) {
            ProArtwork(coverArt: cover, diameter: 150).padding(.top, 46)
            Image(systemName: pro.isPro ? "checkmark" : "clock")
                .font(.title3.bold()).foregroundStyle(theme.accent)
                .frame(width: 48, height: 48).background(theme.accent.opacity(0.13), in: Circle())
            Text(pro.isPro ? (pro.restored ? L("MeloRoam Pro has been restored.") : L("MeloRoam Pro unlocked"))
                           : L("Waiting for approval"))
                .font(Theme.Typography.headlineMd).foregroundStyle(theme.onSurface)
            Text(pro.isPro ? L("One-time purchase. No subscription.")
                           : L("Purchase is pending approval. Pro will unlock automatically once approved."))
                .font(Theme.Typography.bodyMd).foregroundStyle(theme.onSurfaceVariant)
        }
        .multilineTextAlignment(.center)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if !pro.isPro, let message = pro.statusMessage, !pro.isPendingPurchase || pro.statusIsError {
                Text(message).font(Theme.Typography.labelMd)
                    .foregroundStyle(pro.statusIsError ? Theme.error : theme.onSurface)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(10)
                    .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
            }
            if pro.busy {
                ProgressView().frame(height: 52).accessibilityLabel("Loading")
            } else if pro.isPro {
                primary(continueTitle) { pro.finishPaywall(context.id) }
                if context.onUnlocked != nil {
                    Button("Done") { pro.dismissPaywall() }.frame(minHeight: 40)
                }
            } else if pro.isPendingPurchase {
                primary(L("Done")) { pro.dismissPaywall() }
                Button("Retry Verification") { perform(.price) }.frame(minHeight: 44)
            } else {
                if pro.status == .unknown {
                    primary(L("Retry Verification")) { perform(.price) }
                } else if let price = pro.displayPrice {
                    primary(L("One-time purchase · \(price)")) { perform(.buy) }
                } else {
                    if pro.productLoadFailed {
                        Text("Unable to load App Store price.").foregroundStyle(Theme.error)
                    }
                    primary(pro.productLoadFailed ? L("Retry") : L("View App Store Price")) { perform(.price) }
                }
                if compact && context.onFreeImport != nil && freeCount > 0 {
                    Button(L("Import up to \(countedSongs(freeCount)) for free")) {
                        pro.finishPaywall(context.id, freeImport: true)
                    }
                    .font(Theme.Typography.labelLg).frame(minHeight: 44)
                } else if compact {
                    Button("Not now") { pro.dismissPaywall() }.frame(minHeight: 40)
                } else {
                    Text("One-time purchase. No subscription.")
                        .foregroundStyle(theme.onSurfaceVariant).multilineTextAlignment(.center)
                }
                ViewThatFits {
                    HStack(spacing: 14) { links }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 0) { links }
                }
            }
        }
        .buttonStyle(.plain).font(Theme.Typography.labelMd)
        .foregroundStyle(theme.onSurfaceVariant)
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.top, Theme.Spacing.gutterSM)
        .padding(.bottom, Theme.Spacing.gutterXS)
    }

    @ViewBuilder private var links: some View {
        Button("Restore Purchases") { perform(.restore) }.frame(minHeight: 40)
        Button("Privacy Policy") { external(LegalLinks.privacyPolicy) }.frame(minHeight: 40)
        Button("Terms of Use") { external(LegalLinks.termsOfUse) }.frame(minHeight: 40)
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.Typography.titleMd.weight(.semibold))
                .foregroundStyle(theme.inverseOnSurface)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(theme.accent, in: Capsule()).contentShape(.capsule)
        }
    }

    private func perform(_ action: StoreAction) {
        guard !pro.busy else { return }
        if !pro.appStoreAccessAllowed {
            networkAccessPrompt = NetworkAccessPrompt(purpose: .appStore) {
                guard pro.paywallContext?.id == context.id else { return }
                pro.allowAppStoreAccess()
                perform(action)
            }
            return
        }
        Task {
            guard pro.paywallContext?.id == context.id else { return }
            switch action {
            case .price: await pro.loadPurchaseOptions()
            case .buy: await pro.purchase()
            case .restore: await pro.restorePurchases()
            }
        }
    }

    private func external(_ url: URL) {
        networkAccessPrompt = NetworkAccessPrompt(purpose: .externalLink) { openURL(url) }
    }

    private var continueTitle: String {
        guard context.onUnlocked != nil else { return L("Done") }
        switch context.reason {
        case .songLimit:
            if let count = context.selectedCount { return L("Continue importing \(countedSongs(count))") }
            return L("Continue")
        case .playlistLimit: return L("New Playlist")
        case .folderLimit: return L("Link Folder…")
        case .playerStyle, .theme, .audioEffects: return L("Apply")
        default: return L("Continue")
        }
    }

    private var contextTitle: String {
        switch context.reason {
        case .playlistLimit: L("Create more playlists")
        case .folderLimit: L("Link another music folder")
        case .dailyMix: L("Your Daily Mix")
        case .batchEditing: L("Batch Tags & Artwork")
        case .duplicateReview: L("Compare duplicate songs")
        case .songLimit: freeCount > 0 ? L("Import up to \(countedSongs(freeCount)) for free") : L("Unlimited library")
        default: L("MeloRoam Pro")
        }
    }

    private var contextMessage: String {
        if let detail = context.detailMessage { return detail }
        switch context.reason {
        case .songLimit:
            if let count = context.selectedCount { return L("Selected: \(countedSongs(count)). Unlock Pro to import without a limit.") }
            return L("Your free library is full (100 songs).")
        case .playlistLimit: return L("Free libraries can include up to 3 custom playlists.")
        case .folderLimit: return L("Free libraries can link 1 music folder.")
        case .playerStyle: return L("MeloRoam Pro includes the Vinyl and Cassette player styles.")
        case .theme: return L("Exclusive color themes are included in MeloRoam Pro.")
        case .dailyMix: return L("Rediscover favorites and find new songs in your library with a fresh mix every day.")
        case .batchEditing: return L("Edit folder tags and set album artwork with Pro.")
        case .duplicateReview: return L("Compare copies and choose which to keep.")
        case .audioEffects: return L("Advanced equalizer, presets, reverb, preamp & bass boost are included in MeloRoam Pro.")
        case .manualUpgrade: return L("Unlimited library · Player styles · Advanced EQ")
        }
    }

    private var contextIcon: String {
        switch context.reason {
        case .playlistLimit: "music.note.list"
        case .folderLimit: "folder"
        case .dailyMix: "sun.max.fill"
        case .batchEditing: "tag"
        case .duplicateReview: "square.on.square"
        default: "infinity"
        }
    }
}
