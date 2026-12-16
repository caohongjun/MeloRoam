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
        }
    }

    /// Player backdrop and controls theme, combining cover colors with any active Pro theme.
    func player(for option: AppColorThemeOption) -> AppTheme {
        switch option {
        case .systemDefault:
            return self
        case .midnight:
            return AppTheme(
                background: Color(hex: 0x0B1220),
                surface: Color(hex: 0x162238),
                elevated: Color(hex: 0x223352),
                accent: Color(hex: 0x5CA4FF),
                secondary: Color(hex: 0x94A3B8),
                border: Color(hex: 0x263859),
                playerPrimary: playerPrimary.mix(with: Color(hex: 0x223352), by: 0.50),
                playerSecondary: playerSecondary.mix(with: Color(hex: 0x0B1220), by: 0.60),
                usesSolidPageBackground: false)
        case .velvetVinyl:
            return AppTheme(
                background: Color(hex: 0x15111E),
                surface: Color(hex: 0x221B33),
                elevated: Color(hex: 0x2D2442),
                accent: Color(hex: 0xB68CFF),
                secondary: Color(hex: 0xA79EC2),
                border: Color(hex: 0x352A4D),
                playerPrimary: playerPrimary.mix(with: Color(hex: 0x352A4D), by: 0.50),
                playerSecondary: playerSecondary.mix(with: Color(hex: 0x15111E), by: 0.60),
                usesSolidPageBackground: false)
        case .sageMatcha:
            return AppTheme(
                background: Color(hex: 0x111715),
                surface: Color(hex: 0x1C2622),
                elevated: Color(hex: 0x24332D),
                accent: Color(hex: 0x6FD09C),
                secondary: Color(hex: 0x92ABA0),
                border: Color(hex: 0x2D3D37),
                playerPrimary: playerPrimary.mix(with: Color(hex: 0x24332D), by: 0.50),
                playerSecondary: playerSecondary.mix(with: Color(hex: 0x111715), by: 0.60),
                usesSolidPageBackground: false)
        }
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
            let r = min(1, CGFloat(pixels[offset]) / 255 / alpha)
            let g = min(1, CGFloat(pixels[offset + 1]) / 255 / alpha)
            let b = min(1, CGFloat(pixels[offset + 2]) / 255 / alpha)
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let brightness = maxC
            let saturation = maxC > 0 ? delta / maxC : 0
            guard saturation > 0.12, brightness > 0.12 else { continue }
            var hue: CGFloat = 0
            if delta > 0 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) / 6
                } else if maxC == g {
                    hue = ((b - r) / delta + 2) / 6
                } else {
                    hue = ((r - g) / delta + 4) / 6
                }
                if hue < 0 { hue += 1 }
            }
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
        // PlayerBackdrop blurs this image with radius 65 and AppTheme samples at 32×32, so 256px
        // looks identical while using ~22× less memory than decoding a 1200px full cover.
        let image = await cache.image(id: coverArt, library: library, size: 256)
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
    /// sits a level above and stays dark.
    @MainActor func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.windowLevel == .normal {
                window.overrideUserInterfaceStyle = interfaceStyle
            }
        }
    }
}
