import SwiftUI
import MeloRoamCore

struct ThemePickerView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    @State private var previewingOption: AppColorThemeOption?

    private var previewOption: AppColorThemeOption {
        previewingOption ?? store.effectiveColorTheme
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header
                previewSection(for: previewOption)
                paletteSection
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.section)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .onDisappear {
            previewingOption = nil
        }
    }

    private var header: some View {
        ZStack {
            HStack {
                CarbonIconButton(
                    systemName: "chevron.left",
                    accessibilityLabel: "Back",
                    size: 40,
                    foreground: theme.onSurface
                ) {
                    dismiss()
                }
                Spacer()
            }

            Text("Color Theme")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func previewSection(for option: AppColorThemeOption) -> some View {
        let previewTheme = store.appearance.theme.library(for: option)
        let isLocked = option.requiresPro && !store.pro.isPro

        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack(alignment: .firstTextBaseline) {
                Text("Preview")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Spacer()
                Text(option.displayName)
                    .font(Theme.Typography.monoMd)
                    .foregroundStyle(previewTheme.accent)
                    .lineLimit(1)
            }

            if isLocked {
                Button {
                    presentThemePaywall(option)
                } label: {
                    previewCard(for: option, previewTheme: previewTheme, isLocked: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Apply \(option.displayName) · Unlock Pro")
            } else {
                previewCard(for: option, previewTheme: previewTheme, isLocked: false)
            }
        }
    }

    private func presentThemePaywall(_ option: AppColorThemeOption) {
        store.pro.presentPaywall(.theme, previewTheme: option) {
            store.selectedColorTheme = option
            previewingOption = nil
        }
    }

    private func previewCard(
        for option: AppColorThemeOption, previewTheme: AppTheme, isLocked: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                ArtworkView(
                    id: store.player.current?.coverArt ?? store.songs.first?.coverArt,
                    size: 128,
                    cornerRadius: Theme.Radius.md
                )
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Midnight Echoes")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(previewTheme.onSurface)
                        .lineLimit(1)
                    Text("Haruki Sato · Lossless")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(previewTheme.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Circle()
                    .fill(previewTheme.accent)
                    .frame(width: 42, height: 42)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(previewTheme.background)
                            .offset(x: 1)
                    }
                    .accessibilityHidden(true)
            }

            VStack(spacing: 6) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(previewTheme.elevated)
                        Capsule()
                            .fill(previewTheme.accent)
                            .frame(width: proxy.size.width * 0.56)
                    }
                }
                .frame(height: 4)

                HStack {
                    Text("01:24")
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(previewTheme.accent)
                    Spacer()
                    Text("03:54")
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(previewTheme.secondary)
                }
            }

            if isLocked {
                Text("Apply \(option.displayName) · Unlock Pro")
                    .font(Theme.Typography.labelLg)
                    .foregroundStyle(previewTheme.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(previewTheme.accent))
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
        }
        .padding(Theme.Spacing.gutterLG)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                .fill(previewTheme.surface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                .strokeBorder(previewTheme.border, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
    }

    private var paletteSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            HStack(alignment: .firstTextBaseline) {
                Text("Palette")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Spacer()
                Text(L("\(AppColorThemeOption.allCases.count) Themes"))
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
            }

            VStack(spacing: Theme.Spacing.gutterMD) {
                ForEach(AppColorThemeOption.allCases) { option in
                    themeCard(option)
                }
            }
        }
    }

    private func themeCard(_ option: AppColorThemeOption) -> some View {
        let previewTheme = store.appearance.theme.library(for: option)
        let isApplied = store.effectiveColorTheme == option
        let isSelectedForPreview = previewOption == option
        let isLocked = option.requiresPro && !store.pro.isPro

        return Button {
            withAnimation(Theme.Motion.stateChange) {
                previewingOption = option
                if !isLocked {
                    store.selectColorTheme(option)
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.gutterMD) {
                swatchPair(for: previewTheme)

                VStack(alignment: .leading, spacing: 3) {
                    Text(option.displayName)
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)

                    Text(option.subtitle)
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    if option == .systemDefault {
                        badge("Default", color: previewTheme.accent, horizontalPadding: 8)
                    } else if isLocked {
                        badge("PRO", color: previewTheme.accent, horizontalPadding: 7)
                    }

                    if isSelectedForPreview {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(previewTheme.accent)
                    } else {
                        Image(systemName: "circle")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(theme.onSurfaceVariant.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.gutterLG)
            .padding(.vertical, Theme.Spacing.gutterMD)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .fill(theme.surfaceContainer)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .strokeBorder(
                        isSelectedForPreview ? previewTheme.accent : theme.outlineVariant,
                        lineWidth: isSelectedForPreview ? 1.5 : 1
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isApplied ? .isSelected : [])
    }

    private func badge(_ text: String, color: Color, horizontalPadding: CGFloat) -> some View {
        Text(text)
            .font(Theme.Typography.labelSm)
            .foregroundStyle(color)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
    }

    private func swatchPair(for target: AppTheme) -> some View {
        HStack(spacing: -8) {
            Circle()
                .fill(target.background)
                .overlay { Circle().strokeBorder(target.border, lineWidth: 1) }
                .frame(width: 28, height: 28)
            Circle()
                .fill(target.accent)
                .frame(width: 28, height: 28)
        }
        .accessibilityHidden(true)
    }
}

extension AppColorThemeOption {
    var displayName: String {
        switch self {
        case .systemDefault: L("Carbon Ember")
        case .midnight: L("Midnight Studio")
        case .velvetVinyl: L("Velvet Vinyl")
        case .sageMatcha: L("Sage Matcha")
        case .rosewood: L("Rosewood")
        case .goldenHour: L("Golden Hour")
        }
    }

    var subtitle: String {
        switch self {
        case .systemDefault: L("Carbon black & ember orange")
        case .midnight: L("Deep navy slate & studio blue")
        case .velvetVinyl: L("Obsidian plum & soft violet")
        case .sageMatcha: L("Moss charcoal & muted sage green")
        case .rosewood: L("Oxblood umber & rose pink")
        case .goldenHour: L("Espresso charcoal & champagne gold")
        }
    }
}
