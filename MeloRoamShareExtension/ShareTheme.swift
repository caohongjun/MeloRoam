import SwiftUI
import UIKit
import MeloRoamCore

/// Lightweight theme & localization mirror for the Share Extension, matching the main app's
/// Carbon & Ember (and Pro) palettes plus in-app language selection via App Group UserDefaults.
struct ShareTheme {
    let background: Color
    let surface: Color
    let elevated: Color
    let accent: Color
    let accentForeground: Color
    let onSurface: Color
    let secondary: Color
    let border: Color
    let success: Color
    let warning: Color
    let error: Color

    static let current: ShareTheme = {
        let shared = UserDefaults(suiteName: ShareImportConstants.appGroupID)
        let rawTheme = shared?.string(forKey: ShareImportConstants.SharedDefaultsKey.colorTheme) ?? ""
        let option = AppColorThemeOption(rawValue: rawTheme) ?? .systemDefault
        return make(for: option)
    }()

    static var preferredColorScheme: ColorScheme? {
        let shared = UserDefaults(suiteName: ShareImportConstants.appGroupID)
        switch shared?.string(forKey: ShareImportConstants.SharedDefaultsKey.appearance) {
        case "dark": return .dark
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    private static func make(for option: AppColorThemeOption) -> ShareTheme {
        let onSurface = adaptive(
            dark: UIColor(red: 0.961, green: 0.961, blue: 0.961, alpha: 1),
            light: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1))
        let success = Color(red: 0.204, green: 0.780, blue: 0.349)  // #34C759
        let warning = Color(red: 1.000, green: 0.624, blue: 0.039)  // #FF9F0A
        let error = Color(red: 1.000, green: 0.271, blue: 0.227)  // #FF453A

        switch option {
        case .systemDefault:
            return ShareTheme(
                background: adaptive(
                    dark: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1),
                    light: UIColor(red: 0.969, green: 0.969, blue: 0.973, alpha: 1)),
                surface: adaptive(
                    dark: UIColor(red: 0.118, green: 0.118, blue: 0.118, alpha: 1),
                    light: .white),
                elevated: adaptive(
                    dark: UIColor(red: 0.157, green: 0.157, blue: 0.157, alpha: 1),
                    light: UIColor(red: 0.937, green: 0.937, blue: 0.945, alpha: 1)),
                accent: adaptive(
                    dark: UIColor(red: 0.976, green: 0.427, blue: 0.169, alpha: 1),
                    light: UIColor(red: 0.784, green: 0.294, blue: 0.055, alpha: 1)),
                accentForeground: adaptive(
                    dark: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1),
                    light: .white),
                onSurface: onSurface,
                secondary: adaptive(
                    dark: UIColor(red: 0.604, green: 0.604, blue: 0.604, alpha: 1),
                    light: UIColor(red: 0.388, green: 0.388, blue: 0.400, alpha: 1)),
                border: adaptive(
                    dark: UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1),
                    light: UIColor(red: 0.898, green: 0.898, blue: 0.918, alpha: 1)),
                success: success,
                warning: warning,
                error: error)
        case .midnight:
            return ShareTheme(
                background: adaptive(
                    dark: UIColor(red: 0x0B / 255.0, green: 0x12 / 255.0, blue: 0x20 / 255.0, alpha: 1),
                    light: UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1)),
                surface: adaptive(
                    dark: UIColor(red: 0x16 / 255.0, green: 0x22 / 255.0, blue: 0x38 / 255.0, alpha: 1),
                    light: .white),
                elevated: adaptive(
                    dark: UIColor(red: 0x22 / 255.0, green: 0x33 / 255.0, blue: 0x52 / 255.0, alpha: 1),
                    light: UIColor(red: 0.886, green: 0.910, blue: 0.941, alpha: 1)),
                accent: adaptive(
                    dark: UIColor(red: 0x5C / 255.0, green: 0xA4 / 255.0, blue: 0xFF / 255.0, alpha: 1),
                    light: UIColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1)),
                accentForeground: adaptive(
                    dark: UIColor(red: 0x0B / 255.0, green: 0x12 / 255.0, blue: 0x20 / 255.0, alpha: 1),
                    light: .white),
                onSurface: onSurface,
                secondary: adaptive(
                    dark: UIColor(red: 0x94 / 255.0, green: 0xA3 / 255.0, blue: 0xB8 / 255.0, alpha: 1),
                    light: UIColor(red: 0.278, green: 0.333, blue: 0.412, alpha: 1)),
                border: adaptive(
                    dark: UIColor(red: 0x26 / 255.0, green: 0x38 / 255.0, blue: 0x59 / 255.0, alpha: 1),
                    light: UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1)),
                success: success,
                warning: warning,
                error: error)
        case .velvetVinyl:
            return ShareTheme(
                background: adaptive(
                    dark: UIColor(red: 0x15 / 255.0, green: 0x11 / 255.0, blue: 0x1E / 255.0, alpha: 1),
                    light: UIColor(red: 0.961, green: 0.953, blue: 1.000, alpha: 1)),
                surface: adaptive(
                    dark: UIColor(red: 0x22 / 255.0, green: 0x1B / 255.0, blue: 0x33 / 255.0, alpha: 1),
                    light: .white),
                elevated: adaptive(
                    dark: UIColor(red: 0x2D / 255.0, green: 0x24 / 255.0, blue: 0x42 / 255.0, alpha: 1),
                    light: UIColor(red: 0.914, green: 0.894, blue: 0.980, alpha: 1)),
                accent: adaptive(
                    dark: UIColor(red: 0xB6 / 255.0, green: 0x8C / 255.0, blue: 0xFF / 255.0, alpha: 1),
                    light: UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1)),
                accentForeground: adaptive(
                    dark: UIColor(red: 0x15 / 255.0, green: 0x11 / 255.0, blue: 0x1E / 255.0, alpha: 1),
                    light: .white),
                onSurface: onSurface,
                secondary: adaptive(
                    dark: UIColor(red: 0xA7 / 255.0, green: 0x9E / 255.0, blue: 0xC2 / 255.0, alpha: 1),
                    light: UIColor(red: 0.369, green: 0.333, blue: 0.471, alpha: 1)),
                border: adaptive(
                    dark: UIColor(red: 0x35 / 255.0, green: 0x2A / 255.0, blue: 0x4D / 255.0, alpha: 1),
                    light: UIColor(red: 0.847, green: 0.816, blue: 0.945, alpha: 1)),
                success: success,
                warning: warning,
                error: error)
        case .sageMatcha:
            return ShareTheme(
                background: adaptive(
                    dark: UIColor(red: 0x11 / 255.0, green: 0x17 / 255.0, blue: 0x15 / 255.0, alpha: 1),
                    light: UIColor(red: 0.949, green: 0.969, blue: 0.957, alpha: 1)),
                surface: adaptive(
                    dark: UIColor(red: 0x1C / 255.0, green: 0x26 / 255.0, blue: 0x22 / 255.0, alpha: 1),
                    light: .white),
                elevated: adaptive(
                    dark: UIColor(red: 0x25 / 255.0, green: 0x33 / 255.0, blue: 0x2E / 255.0, alpha: 1),
                    light: UIColor(red: 0.878, green: 0.925, blue: 0.898, alpha: 1)),
                accent: adaptive(
                    dark: UIColor(red: 0x7A / 255.0, green: 0xD1 / 255.0, blue: 0xA8 / 255.0, alpha: 1),
                    light: UIColor(red: 0.149, green: 0.471, blue: 0.329, alpha: 1)),
                accentForeground: adaptive(
                    dark: UIColor(red: 0x11 / 255.0, green: 0x17 / 255.0, blue: 0x15 / 255.0, alpha: 1),
                    light: .white),
                onSurface: onSurface,
                secondary: adaptive(
                    dark: UIColor(red: 0x99 / 255.0, green: 0xB0 / 255.0, blue: 0xA5 / 255.0, alpha: 1),
                    light: UIColor(red: 0.306, green: 0.396, blue: 0.353, alpha: 1)),
                border: adaptive(
                    dark: UIColor(red: 0x2E / 255.0, green: 0x3F / 255.0, blue: 0x38 / 255.0, alpha: 1),
                    light: UIColor(red: 0.780, green: 0.863, blue: 0.816, alpha: 1)),
                success: success,
                warning: warning,
                error: error)
        case .rosewood:
            return ShareTheme(
                background: adaptive(
                    dark: UIColor(red: 0x17 / 255.0, green: 0x0F / 255.0, blue: 0x12 / 255.0, alpha: 1),
                    light: UIColor(red: 0.984, green: 0.949, blue: 0.957, alpha: 1)),
                surface: adaptive(
                    dark: UIColor(red: 0x22 / 255.0, green: 0x17 / 255.0, blue: 0x1C / 255.0, alpha: 1),
                    light: .white),
                elevated: adaptive(
                    dark: UIColor(red: 0x2E / 255.0, green: 0x1F / 255.0, blue: 0x26 / 255.0, alpha: 1),
                    light: UIColor(red: 0.953, green: 0.882, blue: 0.902, alpha: 1)),
                accent: adaptive(
                    dark: UIColor(red: 0xF2 / 255.0, green: 0x70 / 255.0, blue: 0x8A / 255.0, alpha: 1),
                    light: UIColor(red: 0.745, green: 0.180, blue: 0.322, alpha: 1)),
                accentForeground: adaptive(
                    dark: UIColor(red: 0x17 / 255.0, green: 0x0F / 255.0, blue: 0x12 / 255.0, alpha: 1),
                    light: .white),
                onSurface: onSurface,
                secondary: adaptive(
                    dark: UIColor(red: 0xB9 / 255.0, green: 0x9B / 255.0, blue: 0xA6 / 255.0, alpha: 1),
                    light: UIColor(red: 0.431, green: 0.310, blue: 0.353, alpha: 1)),
                border: adaptive(
                    dark: UIColor(red: 0x3A / 255.0, green: 0x26 / 255.0, blue: 0x30 / 255.0, alpha: 1),
                    light: UIColor(red: 0.906, green: 0.804, blue: 0.839, alpha: 1)),
                success: success,
                warning: warning,
                error: error)
        case .goldenHour:
            return ShareTheme(
                background: adaptive(
                    dark: UIColor(red: 0x14 / 255.0, green: 0x11 / 255.0, blue: 0x0D / 255.0, alpha: 1),
                    light: UIColor(red: 0.984, green: 0.969, blue: 0.933, alpha: 1)),
                surface: adaptive(
                    dark: UIColor(red: 0x1F / 255.0, green: 0x1A / 255.0, blue: 0x13 / 255.0, alpha: 1),
                    light: .white),
                elevated: adaptive(
                    dark: UIColor(red: 0x2B / 255.0, green: 0x24 / 255.0, blue: 0x19 / 255.0, alpha: 1),
                    light: UIColor(red: 0.949, green: 0.914, blue: 0.843, alpha: 1)),
                accent: adaptive(
                    dark: UIColor(red: 0xF0 / 255.0, green: 0xBE / 255.0, blue: 0x62 / 255.0, alpha: 1),
                    light: UIColor(red: 0.604, green: 0.416, blue: 0.071, alpha: 1)),
                accentForeground: adaptive(
                    dark: UIColor(red: 0x14 / 255.0, green: 0x11 / 255.0, blue: 0x0D / 255.0, alpha: 1),
                    light: .white),
                onSurface: onSurface,
                secondary: adaptive(
                    dark: UIColor(red: 0xB3 / 255.0, green: 0xA4 / 255.0, blue: 0x8B / 255.0, alpha: 1),
                    light: UIColor(red: 0.431, green: 0.384, blue: 0.314, alpha: 1)),
                border: adaptive(
                    dark: UIColor(red: 0x3A / 255.0, green: 0x31 / 255.0, blue: 0x22 / 255.0, alpha: 1),
                    light: UIColor(red: 0.894, green: 0.847, blue: 0.753, alpha: 1)),
                success: success,
                warning: warning,
                error: error)
        }
    }
}

enum ShareLocalization {
    static var languageCode: String {
        let shared = UserDefaults(suiteName: ShareImportConstants.appGroupID)
        if let stored = shared?.string(forKey: ShareImportConstants.SharedDefaultsKey.appLanguage),
            ["en", "ja", "ko", "zh-Hans", "zh-Hant"].contains(stored)
        {
            return stored
        }
        return resolveSystemLanguage()
    }

    static var locale: Locale {
        Locale(identifier: languageCode)
    }

    static var bundle: Bundle {
        let code = languageCode
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
            let bundle = Bundle(path: path)
        {
            return bundle
        }
        return .main
    }

    private static func resolveSystemLanguage() -> String {
        guard let preferred = Locale.preferredLanguages.first, !preferred.isEmpty else { return "en" }
        let normalized = preferred.replacingOccurrences(of: "_", with: "-").lowercased()
        let components = Locale.Components(identifier: preferred)
        let code = components.languageComponents.languageCode?.identifier.lowercased()
        if code == "ja" || normalized.hasPrefix("ja") { return "ja" }
        if code == "ko" || normalized.hasPrefix("ko") { return "ko" }
        if code == "zh" || normalized.hasPrefix("zh") {
            let script = components.languageComponents.script?.identifier.lowercased()
            let region = components.languageComponents.region?.identifier.uppercased()
            if script == "hans" || normalized.contains("hans") {
                return "zh-Hans"
            }
            if script == "hant" || region == "TW" || region == "HK" || region == "MO"
                || normalized.contains("hant")
                || normalized.hasSuffix("-tw") || normalized.hasSuffix("-hk") || normalized.hasSuffix("-mo")
            {
                return "zh-Hant"
            }
            return "zh-Hans"
        }
        return "en"
    }
}

func SL(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: ShareLocalization.bundle, locale: ShareLocalization.locale)
}
