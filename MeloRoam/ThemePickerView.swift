import SwiftUI
import MeloRoamCore

struct ThemePickerView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @AppStorage("appearance") private var appearance = AppearanceMode.system

    @State private var previewingOption: AppColorThemeOption?

    private var previewOption: AppColorThemeOption {
        previewingOption ?? store.effectiveColorTheme
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                livePreviewCard(for: previewOption)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Appearance Mode")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.secondary)
                        .textCase(.uppercase)
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Color Theme")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.secondary)
                        .textCase(.uppercase)

                    ForEach(AppColorThemeOption.allCases) { option in
                        themeCard(option)
                    }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.never)
        .navigationTitle("Color Theme")
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .onDisappear {
            previewingOption = nil
        }
    }

    private func livePreviewCard(for option: AppColorThemeOption) -> some View {
        let previewTheme = store.appearance.theme.library(for: option)
        let locked = option.requiresPro && !store.pro.isPro

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(option.displayName)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                if locked {
                    Text("Preview · Pro")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(previewTheme.accent)
                } else if store.effectiveColorTheme == option {
                    Label("Active", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(previewTheme.accent)
                }
            }

            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(previewTheme.accent.opacity(0.22))
                    .frame(width: 48, height: 48)
                    .overlay {
                        Image(systemName: "music.note")
                            .foregroundStyle(previewTheme.accent)
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Midnight Echoes")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Local Library · Lossless")
                        .font(.caption)
                        .foregroundStyle(previewTheme.secondary)
                }
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(previewTheme.accent)
            }
            .padding(12)
            .background(previewTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(previewTheme.border, lineWidth: 1)
            }

            if locked {
                Button {
                    store.pro.presentPaywall(.theme) {
                        store.selectedColorTheme = option
                        previewingOption = nil
                    }
                } label: {
                    Text("Apply \(option.displayName) · Unlock Pro")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(previewTheme.accent)
            }
        }
        .padding(16)
        .background(previewTheme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(previewTheme.border, lineWidth: 1.5)
        }
    }

    private func themeCard(_ option: AppColorThemeOption) -> some View {
        let previewTheme = store.appearance.theme.library(for: option)
        let isApplied = store.effectiveColorTheme == option
        let isSelectedForPreview = previewOption == option
        let isLocked = option.requiresPro && !store.pro.isPro

        return Button {
            previewingOption = option
            if !isLocked {
                store.selectColorTheme(option)
            }
        } label: {
            HStack(spacing: 14) {
                swatchStack(for: previewTheme)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(option.displayName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        if isLocked {
                            Text("PRO")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accent.opacity(0.18), in: Capsule())
                                .foregroundStyle(theme.accent)
                        }
                    }
                    Text(option.subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                }

                Spacer()

                if isApplied {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(theme.accent)
                } else if isLocked {
                    Image(systemName: isSelectedForPreview ? "eye.fill" : "lock.fill")
                        .font(.subheadline)
                        .foregroundStyle(isSelectedForPreview ? theme.accent : theme.secondary)
                }
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isApplied || isSelectedForPreview ? theme.accent : theme.border,
                        lineWidth: isApplied || isSelectedForPreview ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func swatchStack(for target: AppTheme) -> some View {
        HStack(spacing: -8) {
            Circle().fill(target.background)
                .overlay { Circle().strokeBorder(target.border, lineWidth: 1) }
                .frame(width: 28, height: 28)
            Circle().fill(target.surface)
                .overlay { Circle().strokeBorder(target.border, lineWidth: 1) }
                .frame(width: 28, height: 28)
            Circle().fill(target.accent)
                .frame(width: 28, height: 28)
        }
        .accessibilityHidden(true)
    }
}

extension AppColorThemeOption {
    var displayName: String {
        switch self {
        case .systemDefault: String(localized: "Default")
        case .warmPaper: String(localized: "Warm Paper")
        case .midnight: String(localized: "Midnight")
        }
    }

    var subtitle: String {
        switch self {
        case .systemDefault: String(localized: "Pure light and dark with brand indigo")
        case .warmPaper: String(localized: "Soft parchment tones for relaxed listening")
        case .midnight: String(localized: "Deep navy canvas with crisp blue accents")
        }
    }
}
