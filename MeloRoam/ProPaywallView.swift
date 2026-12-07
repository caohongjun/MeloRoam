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
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    heroHeader
                    if let banner = contextMessage {
                        contextBanner(banner)
                    }
                    benefitsCard
                    actionSection
                    footerLinks
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)
            .pageBackground()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        pro.dismissPaywall()
                        dismiss()
                    }
                }
            }
        }
        .task {
            if pro.product == nil && !pro.isLoadingProduct {
                await pro.loadProduct()
            }
        }
    }

    private var heroHeader: some View {
        VStack(spacing: 14) {
            MinimalVinylEmblem()
                .frame(width: 84, height: 84)
            VStack(spacing: 6) {
                Text("MeloRoam Pro")
                    .font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Pay once. Make it yours forever.")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 8)
    }

    private func contextBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: contextIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        }
    }

    private var benefitsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            benefitRow(symbol: "music.note.list", title: String(localized: "Unlimited songs & playlists"))
            Divider().overlay(theme.border)
            benefitRow(symbol: "folder.badge.plus", title: String(localized: "Unlimited music folders"))
            Divider().overlay(theme.border)
            benefitRow(symbol: "paintpalette", title: String(localized: "Exclusive player styles & themes"))
            Divider().overlay(theme.border)
            benefitRow(symbol: "square.on.square", title: String(localized: "Advanced duplicate management"))
        }
        .padding(18)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        }
    }

    private func benefitRow(symbol: String, title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(theme.accent)
                .frame(width: 28)
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var actionSection: some View {
        VStack(spacing: 12) {
            if pro.isPro {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(theme.accent)
                    Text("Pro is active")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(theme.accent.opacity(0.45), lineWidth: 1)
                }
            } else if pro.status == .unknown {
                VStack(spacing: 10) {
                    Text("Unable to confirm your purchase status right now.")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await pro.refreshEntitlements() }
                    } label: {
                        Text("Retry Verification")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                    .disabled(pro.isRestoring || pro.isPurchasing)
                }
            } else if let price = pro.displayPrice {
                Button {
                    Task { await pro.purchase() }
                } label: {
                    HStack(spacing: 8) {
                        if pro.isPurchasing {
                            ProgressView().tint(.white)
                        }
                        Text(String(localized: "Unlock Pro · \(price)"))
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .disabled(pro.isPurchasing || pro.isRestoring || pro.isPendingPurchase)

                Text("One-time purchase. No subscription.")
                    .font(.caption)
                    .foregroundStyle(theme.secondary)
                    .multilineTextAlignment(.center)
            } else if pro.isLoadingProduct {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading price…")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
            } else {
                VStack(spacing: 10) {
                    Text("Unable to load App Store price.")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await pro.loadProduct() }
                    } label: {
                        Text("Retry")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                }
            }

            if let message = pro.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(pro.statusIsError ? .orange : theme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
        }
    }

    private var footerLinks: some View {
        VStack(spacing: 10) {
            Button {
                Task { await pro.restorePurchases() }
            } label: {
                HStack(spacing: 6) {
                    if pro.isRestoring {
                        ProgressView().controlSize(.small)
                    }
                    Text("Restore Purchases")
                        .font(.subheadline.weight(.medium))
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.accent)
            .disabled(pro.isRestoring || pro.isPurchasing)

            HStack(spacing: 18) {
                Button("Privacy Policy") { openURL(LegalLinks.privacyPolicy) }
                    .frame(minHeight: 44)
                Text("·").foregroundStyle(theme.secondary.opacity(0.6))
                Button("Terms of Use") { openURL(LegalLinks.termsOfUse) }
                    .frame(minHeight: 44)
            }
            .font(.caption)
            .foregroundStyle(theme.secondary)
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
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
                        colors: [Color(white: 0.20), Color(white: 0.08), Color(white: 0.14), Color(white: 0.05)],
                        center: .center, startRadius: 8, endRadius: 42)
                )
            Circle()
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
            Circle()
                .strokeBorder(.white.opacity(0.08), lineWidth: 0.75)
                .padding(10)
            Circle()
                .strokeBorder(.white.opacity(0.07), lineWidth: 0.75)
                .padding(18)
            Circle()
                .fill(theme.accent)
                .frame(width: 28, height: 28)
            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: 7, height: 7)
        }
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        .accessibilityHidden(true)
    }
}
