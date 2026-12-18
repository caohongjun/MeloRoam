import SwiftUI
import os

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"

    static let storageKey = "appLanguage"

    private struct CacheState: @unchecked Sendable {
        var current: AppLanguage?
        var bundles: [AppLanguage: Bundle] = [:]
    }

    private static let cache = OSAllocatedUnfairLock(initialState: CacheState())

    var id: Self { self }

    var nativeName: String {
        switch self {
        case .english: "English"
        case .japanese: "日本語"
        case .korean: "한국어"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        }
    }

    var locale: Locale {
        Locale(identifier: rawValue)
    }

    var bundle: Bundle {
        Self.cache.withLock { state in
            if let cached = state.bundles[self] {
                return cached
            }
            let resolved: Bundle
            if let path = Bundle.main.path(forResource: rawValue, ofType: "lproj"),
                let langBundle = Bundle(path: path)
            {
                resolved = langBundle
            } else {
                resolved = .main
            }
            state.bundles[self] = resolved
            return resolved
        }
    }

    static var systemDefault: AppLanguage {
        resolve(preferredLanguage: Locale.preferredLanguages.first)
    }

    static func resolve(preferredLanguage: String?) -> AppLanguage {
        guard let preferredLanguage, !preferredLanguage.isEmpty else { return .english }
        let normalized = preferredLanguage.replacingOccurrences(of: "_", with: "-").lowercased()
        let components = Locale.Components(identifier: preferredLanguage)
        let languageCode = components.languageComponents.languageCode?.identifier.lowercased()

        if languageCode == "ja" || normalized.hasPrefix("ja-") || normalized == "ja" {
            return .japanese
        }
        if languageCode == "ko" || normalized.hasPrefix("ko-") || normalized == "ko" {
            return .korean
        }
        if languageCode == "zh" || normalized.hasPrefix("zh-") || normalized == "zh" {
            let script = components.languageComponents.script?.identifier.lowercased()
            let region = components.languageComponents.region?.identifier.uppercased()
            if script == "hans" || normalized.contains("hans") {
                return .simplifiedChinese
            }
            if script == "hant"
                || region == "TW" || region == "HK" || region == "MO"
                || normalized.contains("hant")
                || normalized.hasSuffix("-tw") || normalized.hasSuffix("-hk") || normalized.hasSuffix("-mo")
            {
                return .traditionalChinese
            }
            return .simplifiedChinese
        }
        return .english
    }

    static var current: AppLanguage {
        cache.withLock { state in
            if let cached = state.current {
                return cached
            }
            let resolved: AppLanguage
            if let stored = UserDefaults.standard.string(forKey: storageKey),
                let language = AppLanguage(rawValue: stored)
            {
                resolved = language
            } else {
                resolved = systemDefault
            }
            state.current = resolved
            return resolved
        }
    }

    static func setCurrent(_ language: AppLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: storageKey)
        cache.withLock { $0.current = language }
    }
}

/// Resolves a localized string immediately using the user's selected in-app language.
func L(_ key: String.LocalizationValue) -> String {
    let language = AppLanguage.current
    return String(localized: key, bundle: language.bundle, locale: language.locale)
}

struct LanguagePickerView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            ScrollView {
                CarbonGroupedList {
                    ForEach(Array(AppLanguage.allCases.enumerated()), id: \.element.id) { index, language in
                        if index > 0 {
                            Divider().overlay(theme.outlineVariant)
                        }
                        languageRow(language)
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterLG)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)
            .navigationTitle("Language")
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground(reservesBottomChrome: false)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }

    private func languageRow(_ language: AppLanguage) -> some View {
        let isSelected = store.appLanguage == language
        return Button {
            withAnimation(Theme.Motion.stateChange) {
                store.appLanguage = language
            }
            dismiss()
        } label: {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Text(language.nativeName)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurface)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(theme.accent)
                } else {
                    Image(systemName: "circle")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(theme.onSurfaceVariant.opacity(0.6))
                }
            }
            .padding(.horizontal, Theme.Spacing.gutterLG)
            .padding(.vertical, Theme.Spacing.gutterMD)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
