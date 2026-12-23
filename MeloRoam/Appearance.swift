import SwiftUI
import MeloRoamCore

struct AppTheme {
    let background: Color
    let surface: Color
    let elevated: Color
    let accent: Color
    let secondary: Color
    let border: Color
    let playerPrimary: Color
    let playerSecondary: Color
    let usesSolidPageBackground: Bool

    // Carbon & Ember semantic aliases (meloroam_design_system.md)
    var surfaceDim: Color {
        Self.adaptive(
            dark: UIColor(red: 0.051, green: 0.051, blue: 0.051, alpha: 1),  // #0D0D0D
            light: UIColor(red: 0.941, green: 0.941, blue: 0.949, alpha: 1))  // #F0F0F2
    }
    var surfaceContainerLow: Color {
        Self.adaptive(
            dark: UIColor(red: 0.094, green: 0.094, blue: 0.094, alpha: 1),  // #181818
            light: UIColor(red: 0.980, green: 0.980, blue: 0.984, alpha: 1))  // #FAFAFB
    }
    var surfaceContainer: Color { surface }
    var surfaceContainerHigh: Color { elevated }
    var surfaceContainerHighest: Color {
        Self.adaptive(
            dark: UIColor(red: 0.200, green: 0.200, blue: 0.200, alpha: 1),  // #333333
            light: UIColor(red: 0.898, green: 0.898, blue: 0.918, alpha: 1))  // #E5E5EA
    }
    var onSurface: Color {
        Self.adaptive(
            dark: UIColor(red: 0.961, green: 0.961, blue: 0.961, alpha: 1),  // #F5F5F5
            light: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1))  // #121212
    }
    var onSurfaceVariant: Color { secondary }
    var outline: Color {
        Self.adaptive(
            dark: UIColor(red: 0.431, green: 0.431, blue: 0.451, alpha: 1),  // #6E6E73
            light: UIColor(red: 0.557, green: 0.557, blue: 0.576, alpha: 1))  // #8E8E93
    }
    var outlineVariant: Color { border }
    var inverseSurface: Color {
        Self.adaptive(
            dark: UIColor(red: 0.961, green: 0.961, blue: 0.961, alpha: 1),  // #F5F5F5
            light: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1))  // #121212
    }
    var inverseOnSurface: Color {
        Self.adaptive(
            dark: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1),  // #121212
            light: UIColor(red: 0.961, green: 0.961, blue: 0.961, alpha: 1))  // #F5F5F5
    }
    var accentSoft: Color {
        Self.adaptive(
            dark: UIColor(red: 0.227, green: 0.125, blue: 0.078, alpha: 1),  // #3A2014
            light: UIColor(red: 0.980, green: 0.910, blue: 0.875, alpha: 1))  // soft ember tint
    }

    // Native switch thumbs stay light, so their tracks need a darker accent.
    var switchTint: Color { accent.mix(with: .black, by: 0.45) }

    // The play button uses the inverse surface in both appearance modes.
    var transportAccent: Color { accent.mix(with: background, by: 0.24) }

    /// The library pages' theme according to the selected color theme.
    func library(for option: AppColorThemeOption) -> AppTheme {
        switch option {
        case .systemDefault:
            // Carbon & Ember Audio (meloroam_design_system.md)
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1),  // #121212
                    light: UIColor(red: 0.969, green: 0.969, blue: 0.973, alpha: 1)),  // #F7F7F8
                surface: Self.adaptive(
                    dark: UIColor(red: 0.118, green: 0.118, blue: 0.118, alpha: 1),  // #1E1E1E
                    light: .white),  // #FFFFFF
                elevated: Self.adaptive(
                    dark: UIColor(red: 0.157, green: 0.157, blue: 0.157, alpha: 1),  // #282828
                    light: UIColor(red: 0.937, green: 0.937, blue: 0.945, alpha: 1)),  // #EFEFF1
                accent: Self.adaptive(
                    dark: UIColor(red: 0.976, green: 0.427, blue: 0.169, alpha: 1),  // #F96D2B
                    light: UIColor(red: 0.784, green: 0.294, blue: 0.055, alpha: 1)),  // #C84B0E
                secondary: Self.adaptive(
                    dark: UIColor(red: 0.604, green: 0.604, blue: 0.604, alpha: 1),  // #9A9A9A
                    light: UIColor(red: 0.388, green: 0.388, blue: 0.400, alpha: 1)),  // #636366
                border: Self.adaptive(
                    dark: UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1),  // #2C2C2E
                    light: UIColor(red: 0.898, green: 0.898, blue: 0.918, alpha: 1)),  // #E5E5EA
                playerPrimary: Color(hex: 0x3A2014),
                playerSecondary: Color(hex: 0x121212),
                usesSolidPageBackground: true)

        case .midnight:
            // Midnight Studio — Deep navy slate & studio blue
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0x0B / 255.0, green: 0x12 / 255.0, blue: 0x20 / 255.0, alpha: 1),  // #0B1220
                    light: UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1)),  // #F1F5F9
                surface: Self.adaptive(
                    dark: UIColor(red: 0x16 / 255.0, green: 0x22 / 255.0, blue: 0x38 / 255.0, alpha: 1),  // #162238
                    light: .white),
                elevated: Self.adaptive(
                    dark: UIColor(red: 0x22 / 255.0, green: 0x33 / 255.0, blue: 0x52 / 255.0, alpha: 1),  // #223352
                    light: UIColor(red: 0.886, green: 0.910, blue: 0.941, alpha: 1)),
                accent: Self.adaptive(
                    dark: UIColor(red: 0x5C / 255.0, green: 0xA4 / 255.0, blue: 0xFF / 255.0, alpha: 1),  // #5CA4FF
                    light: UIColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1)),
                secondary: Self.adaptive(
                    dark: UIColor(red: 0x94 / 255.0, green: 0xA3 / 255.0, blue: 0xB8 / 255.0, alpha: 1),  // #94A3B8
                    light: UIColor(red: 0.278, green: 0.333, blue: 0.412, alpha: 1)),
                border: Self.adaptive(
                    dark: UIColor(red: 0x26 / 255.0, green: 0x38 / 255.0, blue: 0x59 / 255.0, alpha: 1),  // #263859
                    light: UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1)),
                playerPrimary: Self.color(hue: 0.60, saturation: 0.55, brightness: 0.36),
                playerSecondary: Self.color(hue: 0.62, saturation: 0.60, brightness: 0.18),
                usesSolidPageBackground: true)

        case .velvetVinyl:
            // Velvet Vinyl — Obsidian plum & soft violet
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0x15 / 255.0, green: 0x11 / 255.0, blue: 0x1E / 255.0, alpha: 1),  // #15111E
                    light: UIColor(red: 0.961, green: 0.953, blue: 1.000, alpha: 1)),  // #F5F3FF
                surface: Self.adaptive(
                    dark: UIColor(red: 0x22 / 255.0, green: 0x1B / 255.0, blue: 0x33 / 255.0, alpha: 1),  // #221B33
                    light: .white),
                elevated: Self.adaptive(
                    dark: UIColor(red: 0x2D / 255.0, green: 0x24 / 255.0, blue: 0x42 / 255.0, alpha: 1),  // #2D2442
                    light: UIColor(red: 0.914, green: 0.894, blue: 0.980, alpha: 1)),
                accent: Self.adaptive(
                    dark: UIColor(red: 0xB6 / 255.0, green: 0x8C / 255.0, blue: 0xFF / 255.0, alpha: 1),  // #B68CFF
                    light: UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1)),
                secondary: Self.adaptive(
                    dark: UIColor(red: 0xA7 / 255.0, green: 0x9E / 255.0, blue: 0xC2 / 255.0, alpha: 1),  // #A79EC2
                    light: UIColor(red: 0.369, green: 0.333, blue: 0.471, alpha: 1)),
                border: Self.adaptive(
                    dark: UIColor(red: 0x35 / 255.0, green: 0x2A / 255.0, blue: 0x4D / 255.0, alpha: 1),  // #352A4D
                    light: UIColor(red: 0.847, green: 0.816, blue: 0.945, alpha: 1)),
                playerPrimary: Self.color(hue: 0.74, saturation: 0.48, brightness: 0.36),
                playerSecondary: Self.color(hue: 0.76, saturation: 0.52, brightness: 0.18),
                usesSolidPageBackground: true)

        case .sageMatcha:
            // Sage Matcha — Moss charcoal & muted sage green
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0x11 / 255.0, green: 0x17 / 255.0, blue: 0x15 / 255.0, alpha: 1),  // #111715
                    light: UIColor(red: 0.949, green: 0.969, blue: 0.957, alpha: 1)),  // #F2F7F4
                surface: Self.adaptive(
                    dark: UIColor(red: 0x1C / 255.0, green: 0x26 / 255.0, blue: 0x22 / 255.0, alpha: 1),  // #1C2622
                    light: .white),
                elevated: Self.adaptive(
                    dark: UIColor(red: 0x24 / 255.0, green: 0x33 / 255.0, blue: 0x2D / 255.0, alpha: 1),  // #24332D
                    light: UIColor(red: 0.878, green: 0.922, blue: 0.898, alpha: 1)),
                accent: Self.adaptive(
                    dark: UIColor(red: 0x6F / 255.0, green: 0xD0 / 255.0, blue: 0x9C / 255.0, alpha: 1),  // #6FD09C
                    light: UIColor(red: 0.118, green: 0.541, blue: 0.349, alpha: 1)),
                secondary: Self.adaptive(
                    dark: UIColor(red: 0x92 / 255.0, green: 0xAB / 255.0, blue: 0xA0 / 255.0, alpha: 1),  // #92ABA0
                    light: UIColor(red: 0.306, green: 0.396, blue: 0.357, alpha: 1)),
                border: Self.adaptive(
                    dark: UIColor(red: 0x2D / 255.0, green: 0x3D / 255.0, blue: 0x37 / 255.0, alpha: 1),  // #2D3D37
                    light: UIColor(red: 0.788, green: 0.855, blue: 0.820, alpha: 1)),
                playerPrimary: Self.color(hue: 0.42, saturation: 0.42, brightness: 0.34),
                playerSecondary: Self.color(hue: 0.44, saturation: 0.46, brightness: 0.16),
                usesSolidPageBackground: true)

        case .rosewood:
            // Rosewood — Oxblood umber & rose pink
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0x17 / 255.0, green: 0x0F / 255.0, blue: 0x12 / 255.0, alpha: 1),  // #170F12
                    light: UIColor(red: 0.984, green: 0.949, blue: 0.957, alpha: 1)),  // #FBF2F4
                surface: Self.adaptive(
                    dark: UIColor(red: 0x22 / 255.0, green: 0x17 / 255.0, blue: 0x1C / 255.0, alpha: 1),  // #22171C
                    light: .white),
                elevated: Self.adaptive(
                    dark: UIColor(red: 0x2E / 255.0, green: 0x1F / 255.0, blue: 0x26 / 255.0, alpha: 1),  // #2E1F26
                    light: UIColor(red: 0.953, green: 0.882, blue: 0.902, alpha: 1)),  // #F3E1E6
                accent: Self.adaptive(
                    dark: UIColor(red: 0xF2 / 255.0, green: 0x70 / 255.0, blue: 0x8A / 255.0, alpha: 1),  // #F2708A
                    light: UIColor(red: 0.745, green: 0.180, blue: 0.322, alpha: 1)),  // #BE2E52
                secondary: Self.adaptive(
                    dark: UIColor(red: 0xB9 / 255.0, green: 0x9B / 255.0, blue: 0xA6 / 255.0, alpha: 1),  // #B99BA6
                    light: UIColor(red: 0.431, green: 0.310, blue: 0.353, alpha: 1)),  // #6E4F5A
                border: Self.adaptive(
                    dark: UIColor(red: 0x3A / 255.0, green: 0x26 / 255.0, blue: 0x30 / 255.0, alpha: 1),  // #3A2630
                    light: UIColor(red: 0.906, green: 0.804, blue: 0.839, alpha: 1)),  // #E7CDD6
                playerPrimary: Self.color(hue: 0.96, saturation: 0.60, brightness: 0.34),
                playerSecondary: Self.color(hue: 0.96, saturation: 0.55, brightness: 0.16),
                usesSolidPageBackground: true)

        case .goldenHour:
            // Golden Hour — Espresso charcoal & champagne gold
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0x14 / 255.0, green: 0x11 / 255.0, blue: 0x0D / 255.0, alpha: 1),  // #14110D
                    light: UIColor(red: 0.984, green: 0.969, blue: 0.933, alpha: 1)),  // #FBF7EE
                surface: Self.adaptive(
                    dark: UIColor(red: 0x1F / 255.0, green: 0x1A / 255.0, blue: 0x13 / 255.0, alpha: 1),  // #1F1A13
                    light: .white),
                elevated: Self.adaptive(
                    dark: UIColor(red: 0x2B / 255.0, green: 0x24 / 255.0, blue: 0x19 / 255.0, alpha: 1),  // #2B2419
                    light: UIColor(red: 0.949, green: 0.914, blue: 0.843, alpha: 1)),  // #F2E9D7
                accent: Self.adaptive(
                    dark: UIColor(red: 0xF0 / 255.0, green: 0xBE / 255.0, blue: 0x62 / 255.0, alpha: 1),  // #F0BE62
                    light: UIColor(red: 0.604, green: 0.416, blue: 0.071, alpha: 1)),  // #9A6A12
                secondary: Self.adaptive(
                    dark: UIColor(red: 0xB3 / 255.0, green: 0xA4 / 255.0, blue: 0x8B / 255.0, alpha: 1),  // #B3A48B
                    light: UIColor(red: 0.431, green: 0.384, blue: 0.314, alpha: 1)),  // #6E6250
                border: Self.adaptive(
                    dark: UIColor(red: 0x3A / 255.0, green: 0x31 / 255.0, blue: 0x22 / 255.0, alpha: 1),  // #3A3122
                    light: UIColor(red: 0.894, green: 0.847, blue: 0.753, alpha: 1)),  // #E4D8C0
                playerPrimary: Self.color(hue: 0.105, saturation: 0.72, brightness: 0.32),
                playerSecondary: Self.color(hue: 0.10, saturation: 0.50, brightness: 0.15),
                usesSolidPageBackground: true)
        }
    }

    /// The player resolves adaptive colors against its current presentation style.
    func player(for option: AppColorThemeOption) -> AppTheme {
        library(for: option)
    }

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark })
    }

    static let fallback = AppTheme(
        background: Theme.background, surface: Theme.surface, elevated: Theme.elevated,
        accent: Theme.accent, secondary: Theme.secondary, border: Theme.border,
        playerPrimary: Color(hex: 0x3A2014),
        playerSecondary: Color(hex: 0x121212))

    private static func color(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> Color {
        Color(uiColor: UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1))
    }

    private init(
        background: Color, surface: Color, elevated: Color, accent: Color, secondary: Color, border: Color,
        playerPrimary: Color, playerSecondary: Color, usesSolidPageBackground: Bool = false
    ) {
        self.background = background
        self.surface = surface
        self.elevated = elevated
        self.accent = accent
        self.secondary = secondary
        self.border = border
        self.playerPrimary = playerPrimary
        self.playerSecondary = playerSecondary
        self.usesSolidPageBackground = usesSolidPageBackground
    }
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue = AppTheme.fallback
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

@MainActor
final class ArtworkAppearance: ObservableObject {
    let theme = AppTheme.fallback
}

struct AppBackground: View {
    @Environment(\.appTheme) private var theme
    var body: some View {
        Group {
            if theme.usesSolidPageBackground {
                theme.background
            } else {
                LinearGradient(
                    colors: [theme.elevated, theme.surface, theme.background],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .background(theme.background)
            }
        }.ignoresSafeArea()
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The appearance chosen in Settings. Defaults to following the system on fresh installs.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self {
        case .system: L("System")
        case .light: L("Light")
        case .dark: L("Dark")
        }
    }
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: .unspecified
        }
    }

    /// Applied to the app's window directly: `preferredColorScheme(nil)` doesn't reliably return to
    /// the system setting after a fixed scheme, and sheets follow their window. The player's window
    /// inherits this override when it is presented.
    @MainActor func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.windowLevel == .normal {
                window.overrideUserInterfaceStyle = interfaceStyle
            }
        }
    }
}
