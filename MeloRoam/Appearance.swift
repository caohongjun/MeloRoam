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
                playerPrimary: playerPrimary,
                playerSecondary: playerSecondary,
                usesSolidPageBackground: true)

        case .warmPaper:
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0.094, green: 0.082, blue: 0.071, alpha: 1),  // #181512
                    light: UIColor(red: 0.969, green: 0.949, blue: 0.906, alpha: 1)),  // #F7F2E7
                surface: Self.adaptive(
                    dark: UIColor(red: 0.133, green: 0.114, blue: 0.094, alpha: 1),  // #221D18
                    light: UIColor(red: 0.929, green: 0.898, blue: 0.835, alpha: 1)),  // #EDE5D5
                elevated: Self.adaptive(
                    dark: UIColor(red: 0.176, green: 0.149, blue: 0.122, alpha: 1),
                    light: UIColor(red: 0.886, green: 0.843, blue: 0.757, alpha: 1)),
                accent: Self.adaptive(
                    dark: UIColor(red: 0.871, green: 0.494, blue: 0.376, alpha: 1),  // #DE7E60
                    light: UIColor(red: 0.714, green: 0.325, blue: 0.212, alpha: 1)),  // #B65336
                secondary: Self.adaptive(
                    dark: UIColor(red: 0.690, green: 0.643, blue: 0.580, alpha: 1),
                    light: UIColor(red: 0.416, green: 0.380, blue: 0.329, alpha: 1)),
                border: Self.adaptive(
                    dark: UIColor(red: 0.957, green: 0.922, blue: 0.867, alpha: 0.10),
                    light: UIColor(red: 0.176, green: 0.141, blue: 0.094, alpha: 0.10)),
                playerPrimary: Self.color(hue: 0.09, saturation: 0.36, brightness: 0.30),
                playerSecondary: Self.color(hue: 0.70, saturation: 0.28, brightness: 0.22),
                usesSolidPageBackground: true)

        case .midnight:
            AppTheme(
                background: Self.adaptive(
                    dark: UIColor(red: 0.043, green: 0.063, blue: 0.106, alpha: 1),  // #0B101B
                    light: UIColor(red: 0.929, green: 0.945, blue: 0.973, alpha: 1)),  // #EDF1F8
                surface: Self.adaptive(
                    dark: UIColor(red: 0.075, green: 0.106, blue: 0.173, alpha: 1),  // #131B2C
                    light: UIColor(red: 0.878, green: 0.906, blue: 0.953, alpha: 1)),  // #E0E7F3
                elevated: Self.adaptive(
                    dark: UIColor(red: 0.106, green: 0.149, blue: 0.239, alpha: 1),
                    light: UIColor(red: 0.824, green: 0.863, blue: 0.925, alpha: 1)),
                accent: Self.adaptive(
                    dark: UIColor(red: 0.494, green: 0.608, blue: 0.878, alpha: 1),  // #7E9BE0
                    light: UIColor(red: 0.267, green: 0.369, blue: 0.608, alpha: 1)),  // #445E9B
                secondary: Self.adaptive(
                    dark: UIColor(red: 0.565, green: 0.627, blue: 0.741, alpha: 1),
                    light: UIColor(red: 0.310, green: 0.365, blue: 0.471, alpha: 1)),
                border: Self.adaptive(
                    dark: UIColor(red: 0.647, green: 0.737, blue: 0.922, alpha: 0.12),
                    light: UIColor(red: 0.114, green: 0.169, blue: 0.282, alpha: 0.10)),
                playerPrimary: Self.color(hue: 0.61, saturation: 0.50, brightness: 0.36),
                playerSecondary: Self.color(hue: 0.64, saturation: 0.58, brightness: 0.18),
                usesSolidPageBackground: true)
        }
    }

    /// Player backdrop and controls theme, combining cover colors with any active Pro theme.
    func player(for option: AppColorThemeOption) -> AppTheme {
        switch option {
        case .systemDefault:
            return self
        case .warmPaper:
            return AppTheme(
                background: Color(red: 0.11, green: 0.095, blue: 0.08),
                surface: Color(red: 0.16, green: 0.14, blue: 0.115),
                elevated: Color(red: 0.22, green: 0.19, blue: 0.155),
                accent: Color(red: 0.86, green: 0.81, blue: 0.72),
                secondary: Color(red: 0.74, green: 0.69, blue: 0.61),
                border: Color.white.opacity(0.14),
                playerPrimary: playerPrimary.mix(with: Color(red: 0.46, green: 0.36, blue: 0.26), by: 0.45),
                playerSecondary: playerSecondary.mix(with: Color(red: 0.22, green: 0.17, blue: 0.13), by: 0.55),
                usesSolidPageBackground: false)
        case .midnight:
            return AppTheme(
                background: Color(red: 0.043, green: 0.063, blue: 0.106),
                surface: Color(red: 0.075, green: 0.106, blue: 0.173),
                elevated: Color(red: 0.11, green: 0.155, blue: 0.245),
                accent: Color(red: 0.62, green: 0.73, blue: 0.96),
                secondary: Color(red: 0.64, green: 0.71, blue: 0.84),
                border: Color.white.opacity(0.13),
                playerPrimary: playerPrimary.mix(with: Color(red: 0.16, green: 0.25, blue: 0.45), by: 0.50),
                playerSecondary: playerSecondary.mix(with: Color(red: 0.07, green: 0.10, blue: 0.19), by: 0.60),
                usesSolidPageBackground: false)
        }
    }

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark })
    }

    /// For pages filled with a cover's colour: separators and secondary text are translucent white,
    /// so they stay visible and take on the colour beneath, as in Apple Music.
    var onCoverColor: AppTheme {
        AppTheme(
            background: background, surface: surface, elevated: elevated, accent: .white,
            secondary: .white.opacity(0.64), border: .white.opacity(0.2), playerPrimary: playerPrimary,
            playerSecondary: playerSecondary, usesSolidPageBackground: usesSolidPageBackground)
    }

    static let fallback = AppTheme(
        background: Theme.background, surface: Theme.surface, elevated: Theme.elevated,
        accent: Theme.accent, secondary: Theme.secondary, border: Theme.border,
        playerPrimary: Color(hex: 0x3A2014),
        playerSecondary: Color(hex: 0x121212))

    private static func color(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> Color {
        Color(uiColor: UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1))
    }

    init(hue: CGFloat, secondaryHue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        usesSolidPageBackground = false
        // Lower saturation slightly compared to raw cover colors so white player foreground stays clear.
        let chroma = saturation < 0.12 ? 0 : min(0.82, max(0.45, saturation * 1.15))
        background = Self.color(hue: hue, saturation: chroma * 0.85, brightness: 0.12)
        surface = Self.color(hue: hue, saturation: chroma * 0.78, brightness: 0.20)
        elevated = Self.color(hue: hue, saturation: chroma * 0.85, brightness: 0.30)
        accent = Theme.defaultAccent
        secondary = Self.color(hue: hue, saturation: chroma * 0.14, brightness: 0.82)
        border = Self.color(hue: hue, saturation: chroma * 0.55, brightness: 1).opacity(0.14)
        playerPrimary = Self.color(
            hue: hue, saturation: chroma, brightness: chroma == 0 ? 0.34 : min(0.80, max(0.50, brightness)))
        playerSecondary = Self.color(hue: secondaryHue, saturation: chroma, brightness: chroma == 0 ? 0.16 : 0.52)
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

    init(image: UIImage) {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let source = image.cgImage else {
            self = .fallback
            return
        }
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                    bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else {
            self = .fallback
            return
        }
        var weights = [CGFloat](repeating: 0, count: 12)
        var hues = weights, saturations = weights, brightnesses = weights
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = CGFloat(pixels[offset + 3]) / 255
            guard alpha > 0.5 else { continue }
            let color = UIColor(
                red: CGFloat(pixels[offset]) / 255 / alpha,
                green: CGFloat(pixels[offset + 1]) / 255 / alpha,
                blue: CGFloat(pixels[offset + 2]) / 255 / alpha, alpha: 1)
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
            color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
            guard saturation > 0.12, brightness > 0.12 else { continue }
            let bucket = min(11, Int(hue * 12))
            let weight = saturation * saturation * brightness
            weights[bucket] += weight
            hues[bucket] += hue * weight
            saturations[bucket] += saturation * weight
            brightnesses[bucket] += brightness * weight
        }
        guard let dominant = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[dominant] > 0 else {
            self.init(hue: 0, secondaryHue: 0, saturation: 0, brightness: 0.34)
            return
        }
        let contrasting =
            weights.indices.filter {
                let distance = abs($0 - dominant)
                return min(distance, 12 - distance) >= 3 && weights[$0] > weights[dominant] * 0.08
            }.max(by: { weights[$0] < weights[$1] }) ?? dominant
        self.init(
            hue: hues[dominant] / weights[dominant], secondaryHue: hues[contrasting] / weights[contrasting],
            saturation: saturations[dominant] / weights[dominant],
            brightness: brightnesses[dominant] / weights[dominant])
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
    @Published private(set) var theme = AppTheme.fallback
    @Published private(set) var image: UIImage?
    private var revision = UUID()
    private weak var appliedLibrary: LocalMusicLibrary?
    private var appliedCoverArt: String?

    func update(coverArt: String?, library: LocalMusicLibrary?, cache: ArtworkCache, reduceMotion: Bool) async {
        let request = UUID()
        revision = request
        guard let coverArt, let library else {
            appliedLibrary = nil
            appliedCoverArt = nil
            apply(nil, reduceMotion: reduceMotion)
            return
        }
        // Opening/closing the player must not reapply an identical palette to the native accessory.
        if library === appliedLibrary, coverArt == appliedCoverArt, image != nil { return }
        let image = await cache.image(id: coverArt, library: library, size: 1200)
        // Sampling the cover's colours draws it into a small bitmap, which is kept off the main thread.
        let theme = await Task.detached(priority: .userInitiated) { image.map(AppTheme.init) }.value
        guard revision == request, !Task.isCancelled else { return }
        appliedLibrary = library
        appliedCoverArt = coverArt
        apply(image, theme: theme, reduceMotion: reduceMotion)
    }

    private func apply(_ image: UIImage?, theme: AppTheme? = nil, reduceMotion: Bool) {
        let theme = theme ?? .fallback
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) {
            self.image = image
            self.theme = theme
        }
    }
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
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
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
    /// sits a level above and stays dark.
    @MainActor func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.windowLevel == .normal {
                window.overrideUserInterfaceStyle = interfaceStyle
            }
        }
    }
}
