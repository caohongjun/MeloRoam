import SwiftUI
import MeloRoamCore

struct ProPaywallView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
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
        .task {
            if pro.product == nil && !pro.isLoadingProduct {
                await pro.loadProduct()
            }
        }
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
            benefitRow(symbol: "music.note.list", title: String(localized: "Unlimited songs & playlists"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "folder.badge.plus", title: String(localized: "Unlimited music folders"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "paintpalette", title: String(localized: "Exclusive player styles & themes"))
            Divider().overlay(theme.outlineVariant)
            benefitRow(symbol: "square.on.square", title: String(localized: "Advanced duplicate management"))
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
            } else if pro.status == .unknown {
                VStack(spacing: Theme.Spacing.gutterMD) {
                    Text("Unable to confirm your purchase status right now.")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await pro.refreshEntitlements() }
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
                    Task { await pro.purchase() }
                } label: {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        if pro.isPurchasing {
                            ProgressView().tint(theme.inverseOnSurface)
                        }
                        Text(String(localized: "Unlock Pro · \(price)"))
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
            } else if pro.isLoadingProduct {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    ProgressView().tint(theme.accent)
                    Text("Loading price…")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
            } else {
                VStack(spacing: Theme.Spacing.gutterMD) {
                    Text("Unable to load App Store price.")
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await pro.loadProduct() }
                    } label: {
                        Text("Retry")
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.inverseOnSurface)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(.plain)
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
                Task { await pro.restorePurchases() }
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
            .disabled(pro.isRestoring || pro.isPurchasing)

            HStack(spacing: Theme.Spacing.gutterMD) {
                Button("Privacy Policy") { openURL(LegalLinks.privacyPolicy) }
                Text("·").foregroundStyle(theme.onSurfaceVariant.opacity(0.6))
                Button("Terms of Use") { openURL(LegalLinks.termsOfUse) }
            }
            .font(Theme.Typography.labelMd)
            .foregroundStyle(theme.onSurfaceVariant)
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.gutterSM)
    }

    private var contextMessage: String? {
        if let detail = context.detailMessage, !detail.isEmpty {
            return detail
        }
        switch context.reason {
        case .songLimit:
            return String(localized: "Your free library is full (100 songs).")
        case .playlistLimit:
            return String(localized: "Free libraries can include up to 3 custom playlists.")
        case .folderLimit:
            return String(localized: "Free libraries can link 1 music folder.")
        case .playerStyle:
            return String(localized: "Vinyl player style is included in MeloRoam Pro.")
        case .theme:
            return String(localized: "Exclusive color themes are included in MeloRoam Pro.")
        case .duplicateReview:
            return String(localized: "Advanced duplicate management is included in MeloRoam Pro.")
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
        case .manualUpgrade: "sparkles"
        }
    }
}

private struct MinimalVinylEmblem: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: 0x262626), Color(hex: 0x0E0E0E)],
                        center: .center, startRadius: 8, endRadius: 48)
                )
            Circle()
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                .padding(8)
            Circle()
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                .padding(18)
            Circle()
                .fill(theme.accent)
                .frame(width: 32, height: 32)
            Circle()
                .fill(theme.background)
                .frame(width: 7, height: 7)
        }
        .accessibilityHidden(true)
    }
}
