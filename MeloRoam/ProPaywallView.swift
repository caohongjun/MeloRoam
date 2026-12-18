import SwiftUI
import MeloRoamCore

struct ProPaywallView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var networkAccessPrompt: NetworkAccessPrompt?
    let context: PaywallPresentationContext

    private var pro: ProEntitlementStore { store.pro }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.section) {
                HStack {
                    Spacer()
                    CarbonIconButton(
                        systemName: "xmark",
                        accessibilityLabel: "Close Pro unlock screen",
                        size: 40,
                        foreground: theme.accent
                    ) {
                        pro.dismissPaywall()
                        dismiss()
                    }
                }

                heroHeader

                if let banner = contextMessage {
                    contextBanner(banner)
                }

                benefitsCard
                actionSection
                footerLinks
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.section)
        }
        .scrollIndicators(.never)
        .background(theme.background.ignoresSafeArea())
        .networkAccessAlert($networkAccessPrompt)
    }

    private var heroHeader: some View {
        VStack(spacing: Theme.Spacing.gutterMD) {
            MinimalVinylEmblem()
                .frame(width: 96, height: 96)
            VStack(spacing: Theme.Spacing.gutterXS) {
                Text("MeloRoam Pro")
                    .font(Theme.Typography.displayLgMobile)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                Text("Pay once. Make it yours forever.")
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func contextBanner(_ message: String) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.lg) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Image(systemName: contextIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(message)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var benefitsCard: some View {
        CarbonGroupedList {
            benefitRow(symbol: "music.note.list", title: L("Unlimited songs & playlists"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "folder.badge.plus", title: L("Unlimited music folders"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "paintpalette", title: L("Exclusive player styles & themes"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "square.on.square", title: L("Advanced duplicate management"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "slider.vertical.3", title: L("Advanced EQ & Audio Effects"))
        }
    }

    private func benefitRow(symbol: String, title: String) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(theme.accent)
                .frame(width: 28)
            Text(title)
                .font(Theme.Typography.bodyLg)
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterLG)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var actionSection: some View {
        VStack(spacing: Theme.Spacing.gutterMD) {
            if pro.isPro {
                CarbonCard(
                    padding: Theme.Spacing.gutterLG,
                    cornerRadius: Theme.Radius.xl,
                    borderColor: theme.accent.opacity(0.5)
                ) {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title3)
                            .foregroundStyle(theme.accent)
                        Text("Pro is active")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else if pro.isLoadingProduct {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    ProgressView().tint(theme.accent)
                    Text("Loading price…")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
            } else if pro.status == .unknown {
                VStack(spacing: Theme.Spacing.gutterMD) {
                    Text("Unable to confirm your purchase status right now.")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    Button {
                        confirmAppStore { await pro.loadPurchaseOptions() }
                    } label: {
                        Text("Retry Verification")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                    .disabled(pro.isRestoring || pro.isPurchasing)
                }
            } else if let price = pro.displayPrice {
                Button {
                    confirmAppStore { await pro.purchase() }
                } label: {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        if pro.isPurchasing {
                            ProgressView().tint(theme.inverseOnSurface)
                        }
                        Text(L("Unlock Pro · \(price)"))
                            .font(Theme.Typography.titleMd)
                            .monospacedDigit()
                    }
                    .foregroundStyle(theme.inverseOnSurface)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)
                .disabled(pro.isPurchasing || pro.isRestoring || pro.isPendingPurchase)

                Text("One-time purchase. No subscription.")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            } else {
                VStack(spacing: Theme.Spacing.gutterMD) {
                    if pro.productLoadFailed {
                        Text("Unable to load App Store price.")
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        confirmAppStore { await pro.loadPurchaseOptions() }
                    } label: {
                        Text(
                            pro.productLoadFailed ? L("Retry") : L("View App Store Price")
                        )
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
                    .disabled(pro.isRestoring || pro.isPurchasing)
                }
            }

            if let message = pro.statusMessage {
                Text(message)
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(pro.statusIsError ? Theme.warning : theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
        }
    }

    private var footerLinks: some View {
        VStack(spacing: Theme.Spacing.gutterLG) {
            Button {
                confirmAppStore { await pro.restorePurchases() }
            } label: {
                HStack(spacing: 6) {
                    if pro.isRestoring {
                        ProgressView().controlSize(.small).tint(theme.accent)
                    }
                    Text("Restore Purchases")
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.accent)
                }
            }
            .buttonStyle(.plain)
            .disabled(pro.isRestoring || pro.isPurchasing || pro.isLoadingProduct)

            HStack(spacing: Theme.Spacing.gutterMD) {
                Button("Privacy Policy") { confirmExternalLink(LegalLinks.privacyPolicy) }
                Text("·").foregroundStyle(theme.onSurfaceVariant.opacity(0.6))
                Button("Terms of Use") { confirmExternalLink(LegalLinks.termsOfUse) }
            }
            .font(Theme.Typography.labelMd)
            .foregroundStyle(theme.onSurfaceVariant)
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.gutterSM)
    }

    private func confirmAppStore(_ action: @escaping @MainActor () async -> Void) {
        networkAccessPrompt = NetworkAccessPrompt(purpose: .appStore) {
            Task { await action() }
        }
    }

    private func confirmExternalLink(_ url: URL) {
        networkAccessPrompt = NetworkAccessPrompt(purpose: .externalLink) { openURL(url) }
    }

    private var contextMessage: String? {
        if let detail = context.detailMessage, !detail.isEmpty {
            return detail
        }
        switch context.reason {
        case .songLimit:
            return L("Your free library is full (100 songs).")
        case .playlistLimit:
            return L("Free libraries can include up to 3 custom playlists.")
        case .folderLimit:
            return L("Free libraries can link 1 music folder.")
        case .playerStyle:
            return L("Vinyl player style is included in MeloRoam Pro.")
        case .theme:
            return L("Exclusive color themes are included in MeloRoam Pro.")
        case .duplicateReview:
            return L("Advanced duplicate management is included in MeloRoam Pro.")
        case .audioEffects:
            return L("Advanced equalizer, presets, reverb, preamp & bass boost are included in MeloRoam Pro.")
        case .manualUpgrade:
            return nil
        }
    }

    private var contextIcon: String {
        switch context.reason {
        case .songLimit: "music.note"
        case .playlistLimit: "music.note.list"
        case .folderLimit: "folder"
        case .playerStyle: "opticaldisc"
        case .theme: "paintpalette"
        case .duplicateReview: "square.on.square"
        case .audioEffects: "slider.vertical.3"
        case .manualUpgrade: "sparkles"
        }
    }
}

private struct MinimalVinylEmblem: View {
    var body: some View {
        Image("VinylRecordPlaceholder")
            .resizable()
            .scaledToFill()
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}
