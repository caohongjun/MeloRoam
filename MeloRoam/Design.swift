import SwiftUI
import MeloRoamCore

enum Theme {
    // Carbon & Ember dark palette (meloroam_design_system.md)
    static let accent = Color(hex: 0xF96D2B)
    static let accentLight = Color(hex: 0xC84B0E)
    static let accentSoft = Color(hex: 0x3A2014)
    static let success = Color(hex: 0x34C759)
    static let warning = Color(hex: 0xFF9F0A)
    static let error = Color(hex: 0xFF453A)

    static let background = Color(hex: 0x121212)
    static let surfaceDim = Color(hex: 0x0D0D0D)
    static let surfaceContainerLow = Color(hex: 0x181818)
    static let surface = Color(hex: 0x1E1E1E)
    static let elevated = Color(hex: 0x282828)
    static let surfaceContainerHighest = Color(hex: 0x333333)
    static let onSurface = Color(hex: 0xF5F5F5)
    static let secondary = Color(hex: 0x9A9A9A)
    static let outline = Color(hex: 0x6E6E73)
    static let border = Color(hex: 0x2C2C2E)
    static let inverseSurface = Color(hex: 0xF5F5F5)
    static let inverseOnSurface = Color(hex: 0x121212)

    static let brandIndigo = Color(red: 0.384, green: 0.349, blue: 0.788)  // #6259C9
    static let artworkCornerRadius: CGFloat = Radius.md
    static let playerArtworkCornerRadius: CGFloat = Radius.xl

    enum Radius {
        static let sm: CGFloat = 6
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    static let albumColumns = [
        GridItem(.adaptive(minimum: 140, maximum: 240), spacing: Spacing.gutterMD, alignment: .top)
    ]

    enum Spacing {
        static let gutterXS: CGFloat = 4
        static let gutterSM: CGFloat = 8
        static let gutterMD: CGFloat = 12
        static let gutterLG: CGFloat = 16
        static let gutterXL: CGFloat = 20
        static let section: CGFloat = 28
        static let pageMargin: CGFloat = 20
    }

    enum Typography {
        static let displayLg = Font.system(size: 40, weight: .semibold)
        static let displayLgMobile = Font.system(size: 32, weight: .semibold)
        static let headlineLg = Font.system(size: 28, weight: .semibold)
        static let headlineMd = Font.system(size: 22, weight: .semibold)
        static let titleLg = Font.system(size: 18, weight: .semibold)
        static let titleMd = Font.system(size: 16, weight: .medium)
        static let bodyLg = Font.system(size: 15, weight: .regular)
        static let bodyMd = Font.system(size: 14, weight: .regular)
        static let labelLg = Font.system(size: 14, weight: .semibold)
        static let labelMd = Font.system(size: 12, weight: .medium)
        static let labelSm = Font.system(size: 11, weight: .medium)
        static let monoMd = Font.system(size: 12, weight: .medium, design: .monospaced)
    }

    enum Motion {
        static let stateChange = Animation.easeOut(duration: 0.12)
        static let surfaceEnter = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.24)
        static let surfaceExit = Animation.timingCurve(0.3, 0, 1, 1, duration: 0.16)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha)
    }
}

/// Reusable Carbon & Ember surface card with tonal layering and 1pt ghost hairline border.
struct CarbonCard<Content: View>: View {
    @Environment(\.appTheme) private var theme
    var padding: CGFloat = Theme.Spacing.gutterXL
    var cornerRadius: CGFloat = Theme.Radius.xl
    var elevated: Bool = false
    var borderColor: Color? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(elevated ? theme.surfaceContainerHigh : theme.surfaceContainer)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor ?? theme.outlineVariant, lineWidth: 1)
            }
    }
}

/// Reusable grouped list container with rounded-xl surface and 1pt outline-variant border.
struct CarbonGroupedList<Content: View>: View {
    @Environment(\.appTheme) private var theme
    var cornerRadius: CGFloat = Theme.Radius.xl
    var lazy: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        Group {
            if lazy {
                LazyVStack(spacing: 0) {
                    content()
                }
            } else {
                VStack(spacing: 0) {
                    content()
                }
            }
        }
        .background(theme.surfaceContainer)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        }
    }
}

/// Reusable circular icon button matching Carbon & Ember's 44pt ghost icon button.
struct CarbonIconButton: View {
    @Environment(\.appTheme) private var theme
    let systemName: String
    var accessibilityLabel: LocalizedStringKey
    var size: CGFloat = 44
    var foreground: Color? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(foreground ?? theme.accent)
                .frame(width: size, height: size)
                .background(Circle().fill(theme.surfaceContainer))
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Carbon & Ember pill button used by custom popovers and cards.
struct CarbonCapsuleButtonStyle: ButtonStyle {
    enum Kind {
        case primary, secondary, destructive
    }

    @Environment(\.appTheme) private var theme
    var kind: Kind = .primary
    /// Stretch across the available width, with the label leading-aligned.
    var expands = false

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color
        let foreground: Color
        let border: Color
        let borderWidth: CGFloat
        switch kind {
        case .primary:
            fill = theme.inverseSurface
            foreground = theme.inverseOnSurface
            border = .clear
            borderWidth = 0
        case .secondary:
            fill = theme.surfaceContainer
            foreground = theme.onSurface
            border = theme.outlineVariant
            borderWidth = 1
        case .destructive:
            fill = Theme.error.opacity(0.14)
            foreground = Theme.error
            border = Theme.error.opacity(0.4)
            borderWidth = 1
        }
        return configuration.label
            .font(Theme.Typography.labelLg)
            .foregroundStyle(foreground)
            .padding(.horizontal, Theme.Spacing.gutterLG)
            .frame(minHeight: 44)
            .frame(maxWidth: expands ? .infinity : nil, alignment: expands ? .leading : .center)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(border, lineWidth: borderWidth))
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Theme.Motion.stateChange, value: configuration.isPressed)
    }
}

/// Invisible anchor at a screen-space rect that presents a compact popover pointing back at
/// the control that opened it. Keeps the anchor view mounted so changes to `anchor` do not
/// recreate the presentation.
struct AnchoredPopoverAnchor<Content: View>: View {
    let anchor: CGRect
    let isPresented: Binding<Bool>
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.frame(in: .global)
            let local = CGRect(
                x: anchor.minX - bounds.minX, y: anchor.minY - bounds.minY,
                width: max(anchor.width, 1), height: max(anchor.height, 1))
            Color.clear
                .frame(width: local.width, height: local.height)
                .allowsHitTesting(false)
                .popover(isPresented: isPresented, attachmentAnchor: .rect(.bounds)) {
                    content()
                        .presentationCompactAdaptation(.popover)
                }
                .position(x: local.midX, y: local.midY)
        }
    }
}

enum LegalLinks {
    static let privacyPolicy = URL(string: "https://caohongjun.github.io/MeloRoam_official_website/privacy.html")!
    static let termsOfUse = URL(string: "https://caohongjun.github.io/MeloRoam_official_website/terms.html")!
    static let contactEmail = "caohongjun666@gmail.com"
    static let contact = contactURL()

    static func contactURL(subject: String = "MeloRoam Feedback") -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = contactEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject)
        ]
        return components.url ?? URL(string: "mailto:\(contactEmail)")!
    }
}

struct NetworkAccessPrompt {
    enum Purpose {
        case appStore, linkedFolders, externalLink

        var message: String {
            switch self {
            case .appStore:
                L("Allow App Store access for prices, purchases and restores until you quit MeloRoam?")
            case .linkedFolders:
                L("Linked folders may use the internet to download songs and stay up to date, including when you reopen MeloRoam.")
            case .externalLink:
                L("This link opens outside MeloRoam and may use the internet.")
            }
        }
    }

    let purpose: Purpose
    let proceed: @MainActor () -> Void
}

extension EnvironmentValues {
    /// Height reserved for the floating bottom chrome (mini player + tab bar), injected by `RootView`
    /// so every scrollable page inside a `NavigationStack` can scroll its bottom content above the bar.
    @Entry var bottomChromeInset: CGFloat = 0
}

extension View {
    func networkAccessAlert(_ request: Binding<NetworkAccessPrompt?>) -> some View {
        alert(
            "Internet Access",
            isPresented: Binding(
                get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }),
            presenting: request.wrappedValue
        ) { prompt in
            Button("Cancel", role: .cancel) {}
            Button("Got It") {
                request.wrappedValue = nil
                Task { @MainActor in
                    await Task.yield()
                    prompt.proceed()
                }
            }
        } message: { prompt in
            Text(prompt.purpose.message)
        }
    }

    func pageBackground(reservesBottomChrome: Bool = true) -> some View {
        modifier(PageBackground(reservesBottomChrome: reservesBottomChrome))
    }
}

private struct PageBackground: ViewModifier {
    @Environment(\.bottomChromeInset) private var bottomChromeInset
    var reservesBottomChrome: Bool = true

    func body(content: Content) -> some View {
        let inset = reservesBottomChrome ? bottomChromeInset : 0
        let base = content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if inset > 0 {
                    Color.clear
                        .frame(height: inset)
                        .allowsHitTesting(false)
                }
            }
            .background(AppBackground())
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .all)
        #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                base
                    .toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
                    // Bars still shrink on scroll, but the page's insets stay put. Otherwise a swipe back that starts
                    // with shrunk bars loops forever (iOS 27): new insets move the scroll offset, which resizes the bars.
                    .toolbarMinimizationSafeAreaAdjustment(.disabled, for: .navigationBar)
                    .toolbarMinimizationSafeAreaAdjustment(.disabled, for: .tabBar)
            } else {
                base
            }
        #else
            base
        #endif
    }
}

extension PlaybackInterfaceState {
    /// The library and mini player stay mounted behind the expanded player.
    func artworkMeter(for song: Song, inPlayer: Bool = false) -> AudioLevelMeter? {
        guard expanded == inPlayer, isPlaying, !buffering, current?.id == song.id else { return nil }
        return levels
    }
}

struct ArtworkView: View {
    enum Presentation {
        case standard, miniPlayer
    }

    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let id: String?
    var size: Int = 600
    var cornerRadius: CGFloat = Theme.artworkCornerRadius
    /// The faint outline that keeps small covers distinct; large covers draw their own edge.
    var bordered = true
    var waveformMeter: AudioLevelMeter? = nil
    var presentation: Presentation = .standard
    var imageRotation: Angle = .zero
    @State private var loaded: (key: String, image: UIImage)?
    var body: some View {
        let key = "\(store.artworkRevision.uuidString):\(id ?? ""):\(size)"
        let cached = id.flatMap { store.artwork.cachedImage(id: $0, size: size) }
        let shown = cached ?? (loaded?.key == key ? loaded?.image : nil)
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let shown {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                } else if presentation == .miniPlayer {
                    MiniPlayerPlaceholder(meter: waveformMeter)
                        .allowsHitTesting(false)
                } else {
                    ArtworkPlaceholder(meter: waveformMeter)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(
                        theme.border, lineWidth: 1)
                }
            }
            .rotationEffect(shown == nil ? .zero : imageRotation)
            .task(id: key) {
                guard let id, let library = store.library else {
                    loaded = nil
                    return
                }
                if let cached {
                    loaded = (key, cached)
                    return
                }
                loaded = nil
                let result = await store.artwork.image(id: id, library: library, size: size)
                guard !Task.isCancelled, let result else { return }
                loaded = (key, result)
            }
            .accessibilityHidden(true)
    }
}

/// Only the fallback record carries a waveform. Lock-screen and share images omit the meter.
struct ArtworkPlaceholder: View {
    @Environment(\.appTheme) private var theme
    var meter: AudioLevelMeter? = nil

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ diameter: CGFloat) -> Path {
                Path(
                    ellipseIn: CGRect(
                        x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter))
            }
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [theme.elevated, theme.surface]), startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)))
            context.stroke(circle(side * 0.72), with: .color(.white.opacity(0.06)), lineWidth: side * 0.10)
            context.stroke(circle(side * 0.54), with: .color(.white.opacity(0.10)), lineWidth: 1)
            context.fill(circle(side * 0.30), with: .color(.black.opacity(0.35)))
            let note = context.resolve(
                Text(Image(systemName: "music.note")).font(.system(size: max(1, side * 0.14), weight: .medium))
                    .foregroundStyle(.white))
            context.draw(note, at: center, anchor: .center)
        }
        .overlay {
            if let meter { CoverWaveform(meter: meter) }
        }
        .environment(\.colorScheme, .dark)
    }
}

private struct MiniPlayerPlaceholder: View {
    @Environment(\.appTheme) private var theme
    let meter: AudioLevelMeter?

    var body: some View {
        let accent = theme.accent
        LinearGradient(
            colors: [
                Color(white: 0.26).mix(with: accent, by: 0.16),
                Color(white: 0.21).mix(with: accent, by: 0.08),
                Color(white: 0.17).mix(with: accent, by: 0.04),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .overlay { PlaybackWaveform(meter: meter) }
        .environment(\.colorScheme, .dark)
    }
}

private struct CoverWaveform: View {
    let meter: AudioLevelMeter

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(size.height * 0.5, max(48, size.width * 0.28))
            PlaybackWaveform(meter: meter)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.65), radius: 0.9, y: 0.5)
                .shadow(color: .black.opacity(0.30), radius: 3)
                .position(x: size.width / 2, y: size.height - side * 0.32)
        }
    }
}

private struct PlaybackWaveform: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let meter: AudioLevelMeter?

    var body: some View {
        if let meter, !reduceMotion {
            LiveArtworkWaveform(meter: meter)
        } else {
            ArtworkWaveform()
        }
    }
}

private struct LiveArtworkWaveform: View {
    let meter: AudioLevelMeter
    @State private var motion = BarMotion()
    // The expanded player's UIKit window may not inherit SwiftUI's scene phase.
    @State private var active = UIApplication.shared.applicationState == .active

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { tick in
            ArtworkWaveform(
                levels: motion.step(toward: meter.levels, at: tick.date),
                time: tick.date.timeIntervalSinceReferenceDate)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            active = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            active = false
        }
    }
}

private struct ArtworkWaveform: View {
    @Environment(\.appTheme) private var theme
    var levels: [CGFloat] = []
    var time: TimeInterval = 0
    private static let profile: [CGFloat] = [0.060, 0.112, 0.204, 0.140, 0.086, 0.170, 0.116, 0.098, 0.052]

    var body: some View {
        let accent = theme.accent
        let wing = Color(white: 0.68).mix(with: accent, by: 0.16)
        Canvas { context, size in
            let side = min(size.width, size.height)
            let width = side * 0.029
            for (index, base) in Self.profile.enumerated() {
                let offset = index - 4
                let outer = abs(offset) > 2
                var height = base
                var color = outer ? wing : accent
                if !levels.isEmpty {
                    // Five central bars follow bass through treble. The two wings mirror the ends.
                    let band = [1, 0, 0, 1, 2, 3, 4, 4, 3][index]
                    // Keep a subtle travelling pulse even when the audio tap has no samples.
                    let pulse = 0.5 + 0.5 * sin(time * 4.2 - Double(index) * 0.95)
                    let energy = 0.78 * levels[band] + 0.22 * pulse
                    height = base * 0.75 + energy * (outer ? 0.10 : 0.18)
                    color = outer
                        ? color.mix(with: accent, by: energy)
                        : accent.mix(with: .white, by: 0.46 * energy)
                }
                let rect = CGRect(
                    x: (size.width - width) / 2 + CGFloat(offset) * side * 0.054,
                    y: (size.height - height * side) / 2, width: width, height: height * side)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(color))
            }
        }
    }
}

struct AlbumCard: View {
    @Environment(\.appTheme) private var theme
    let album: Album
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ArtworkView(id: album.coverArt)
            Text(album.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
            Text(album.artistName).font(.caption).foregroundStyle(theme.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
    }
}

struct AlbumGrid: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.openAlbum) private var openAlbum
    let albums: [Album]
    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160, maximum: 280), spacing: 12, alignment: .top)],
            alignment: .leading, spacing: 16
        ) {
            ForEach(albums) { album in
                NavigationLink {
                    AlbumDetailView(album: album)
                } label: {
                    AlbumCard(album: album)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    // Tapping a custom preview only closes the menu, so this opens the album instead.
                    if let openAlbum {
                        Button("Go to Album", systemImage: "info.circle") { openAlbum(album) }
                    }
                    SongCollectionActions(
                        songs: store.album(album.id)?.songs ?? album.songs,
                        source: .album(album.id)
                    )
                } preview: {
                    // Previews are drawn outside this view, so hand them what the artwork needs.
                    AlbumPreview(album: album).environment(store).environment(\.appTheme, theme)
                }
            }
        }
    }
}

/// Menu items that play or queue a group of songs: an album, playlist or artist.
struct SongCollectionActions: View {
    @Environment(AppStore.self) private var store
    let songs: [Song]
    var source: PlaybackSource? = nil
    private var player: PlayerStore { store.player }
    var body: some View {
        Section {
            Button("Play", systemImage: "play.fill") { player.play(songs, source: source) }
            Button("Shuffle", systemImage: "shuffle") { player.shuffle(songs, source: source) }
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(songs) }
        }
        .disabled(songs.isEmpty)
        AddToPlaylistMenu(songs: songs)
    }
}

/// The controls under an album, playlist or artist heading, laid out like Apple Music's: a round
/// shuffle button, a wide white Play button and a round `trailing` button, all Liquid Glass.
struct PlaybackButtons<Trailing: View>: View {
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    let songs: [Song]
    /// A round button shown beside the Play button.
    @ViewBuilder var trailing: Trailing

    /// True while the queue is on one of these songs, so the wide button acts on this collection
    /// instead of restarting it: it pauses, and resumes rather than starting over.
    private var isCurrentCollection: Bool {
        guard let current = interface.current else { return false }
        return songs.contains { $0.id == current.id }
    }
    private var showsPause: Bool { isCurrentCollection && interface.isPlaying }
    /// Mirrors the player's mode; reading it from `interface` keeps the icon in step.
    private var playMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 14) {
                Group {
                    Button {
                        store.player.cyclePlayMode(over: songs)
                    } label: {
                        GlassCircle(symbol: playMode.symbol, highlighted: playMode != .sequential)
                    }
                    .accessibilityLabel("Play mode")
                    .accessibilityValue(playMode.localizedName)
                    .accessibilityHint("Tap to cycle, touch and hold to choose")
                    .playModeMenu(playMode) { store.player.setPlayMode($0, over: songs) }
                    Button {
                        if isCurrentCollection {
                            store.player.toggle()
                        } else {
                            store.player.play(songs)
                        }
                    } label: {
                        Image(systemName: showsPause ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(width: 96, height: GlassCircle.side)
                            .contentShape(.capsule)
                            .glassEffect(.regular.tint(.white).interactive(), in: .capsule)
                    }
                    .accessibilityLabel(showsPause ? "Pause" : "Play")
                }
                // Nothing to play yet; the trailing button stays available, for example on an empty playlist.
                .disabled(songs.isEmpty).opacity(songs.isEmpty ? 0.5 : 1)
                trailing
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A round Liquid Glass button face with a symbol, used beside the Play button.
struct GlassCircle: View {
    static let side: CGFloat = 52
    let symbol: String
    /// Filled white, which reads as "this mode is on".
    var highlighted: Bool = false
    var body: some View {
        Image(systemName: symbol).font(.title3.weight(.semibold))
            .foregroundStyle(highlighted ? .black : .white)
            .frame(width: Self.side, height: Self.side)
            .contentShape(.circle)
            .glassEffect(
                highlighted ? .regular.tint(.white).interactive() : .regular.interactive(), in: .circle)
    }
}

extension View {
    /// Long press to pick a play mode directly instead of cycling through them.
    func playModeMenu(_ current: PlayMode, onPick: @escaping (PlayMode) -> Void) -> some View {
        contextMenu {
            ForEach(PlayMode.allCases) { mode in
                Button {
                    onPick(mode)
                } label: {
                    Label(
                        mode.localizedName,
                        systemImage: mode == current ? "checkmark.circle.fill" : mode.symbol)
                }
            }
        }
    }
}

/// "12 songs · 48 min" under an album or playlist.
enum SongSummary {
    static func text(_ songs: [Song]) -> String {
        guard !songs.isEmpty else { return L("Empty") }
        return text(count: songs.count, seconds: TimeLabel.totalSeconds(songs))
    }

    static func text(count: Int, seconds: Int) -> String {
        guard let duration = TimeLabel.localizedDuration(seconds) else { return countedSongs(count) }
        return "\(countedSongs(count)) · \(duration)"
    }
}

extension TimeLabel {
    static func localizedDuration(_ seconds: Int) -> String? {
        guard seconds > 0 else { return nil }
        if seconds < 60 { return L("\(seconds) sec") }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 {
            return L("\(minutes) min")
        }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 {
            return L("\(hours) hr")
        }
        return L("\(hours) hr \(rem) min")
    }
}

extension AlbumOrder {
    var localizedTitle: String {
        switch self {
        case .alphabeticalByName: L("A–Z")
        case .newest: L("Recently added")
        }
    }
}

extension SongSortOrder {
    var localizedTitle: String {
        switch self {
        case .title: L("Title")
        case .artist: L("Artist")
        case .album: L("Album")
        case .recentlyAdded: L("Recently added")
        case .duration: L("Duration")
        }
    }

    var localizedForwardLabel: String {
        switch self {
        case .title, .artist, .album: L("A–Z")
        case .recentlyAdded: L("Newest first")
        case .duration: L("Shortest first")
        }
    }

    var localizedReverseLabel: String {
        switch self {
        case .title, .artist, .album: L("Z–A")
        case .recentlyAdded: L("Oldest first")
        case .duration: L("Longest first")
        }
    }
}

/// Marks the song that's playing with the Dynamic Island's visualizer: five thin bars, bass on the
/// left and treble on the right, that move with the music. They're tinted with the cover's colour
/// and fade to white at the top. Paused, they shrink into five dimmed dots, so the song is still
/// marked; with Reduce Motion they stay as dots.
struct PlayingIndicator: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 17
    @State private var motion = BarMotion()
    /// True briefly after pausing, while the bars shrink into dots.
    @State private var settling = false

    var body: some View {
        let moving = interface.isPlaying && !reduceMotion
        let barWidth = max(1.5, height * 0.13)
        // Every display frame, so the bars glide between the meter's readings and into dots.
        TimelineView(.animation(paused: !moving && !settling)) { context in
            let heights = motion.step(
                toward: moving ? interface.levels.levels : [], at: context.date)
            HStack(spacing: height * 0.15) {
                ForEach(0..<AudioLevelMeter.bands, id: \.self) { band in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [theme.accent, theme.accent.opacity(0.65)],
                                startPoint: .top, endPoint: .bottom)
                        )
                        // At rest a bar is as tall as it is wide: a dot.
                        .frame(width: barWidth, height: barWidth + (height - barWidth) * heights[band])
                }
            }
            .frame(height: height)
        }
        .opacity(interface.isPlaying ? 1 : 0.5)
        .animation(.easeOut(duration: 0.25), value: interface.isPlaying)
        .task(id: moving) {
            // Keep drawing for a moment after a pause, so the bars shrink into dots.
            guard !moving else { return }
            settling = true
            try? await Task.sleep(for: .milliseconds(600))
            settling = false
        }
        .accessibilityElement()
        .accessibilityLabel(interface.isPlaying ? L("Now playing") : L("Paused"))
    }
}

/// The bars' shown heights, eased toward the meter's levels each frame: quick to rise with a beat,
/// slower to fall. Not observed, since the timeline redraws every frame anyway.
private final class BarMotion {
    private var heights = [CGFloat](repeating: 0, count: AudioLevelMeter.bands)
    private var last: Date?

    func step(toward targets: [Float], at date: Date) -> [CGFloat] {
        let elapsed = min(0.1, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        for band in heights.indices {
            let target = band < targets.count ? CGFloat(targets[band]) : 0
            let rate: Double = target > heights[band] ? 28 : 8
            heights[band] += (target - heights[band]) * CGFloat(1 - exp(-rate * elapsed))
        }
        return heights
    }
}

/// Keep the duration and favorite visible even when the artist or album needs truncation.
struct SongMetadataLine: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let song: Song
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Theme.Spacing.gutterXS) {
            Text([song.artistName, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .lineLimit(1)
            if let seconds = song.duration, seconds > 0 {
                Text(verbatim: "· " + TimeLabel.clock(Double(seconds)))
                    .monospacedDigit()
                    .fixedSize()
            }
            if store.favoriteIDs.contains(song.id) {
                Text(verbatim: "·").accessibilityHidden(true)
                Image(systemName: "heart.fill")
                    .foregroundStyle(theme.accent)
                    .accessibilityLabel("In Favorites")
                    .fixedSize()
            }
        }
    }
}

struct SongRow: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var interface: PlaybackInterfaceState
    let song: Song
    /// An extra "Remove from …" item for the row's menu.
    var removal: SongRemoval? = nil
    var action: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Button(action: action) {
                HStack(spacing: 10) {
                    ArtworkView(id: song.coverArt, size: 192, waveformMeter: interface.artworkMeter(for: song))
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).font(.subheadline.weight(.medium)).foregroundStyle(
                            interface.current?.id == song.id ? theme.accent : .primary
                        ).lineLimit(2)
                        SongMetadataLine(song: song).font(.caption).foregroundStyle(theme.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if interface.current?.id == song.id {
                        // The accent is white like every title, so mark the playing song with a symbol.
                        PlayingIndicator()
                    }
                }.frame(minHeight: 44).contentShape(Rectangle()).padding(.vertical, 4)
            }.buttonStyle(.plain)
            SongMenu(song: song, removal: removal)
        }
    }
}

/// A "Remove from …" action offered in a song's menu, such as removing it from a playlist.
struct SongRemoval {
    let title: String
    let action: () -> Void
}

struct FavoriteAction: View {
    @Environment(AppStore.self) private var store
    let song: Song

    var body: some View {
        let selected = store.favoriteIDs.contains(song.id)
        Button(selected ? L("Remove from Favorites") : L("Add to Favorites"),
               systemImage: selected ? "heart.slash" : "heart") {
            store.setFavorite(!selected, songs: [song])
        }
        .disabled(store.playlistsLocked)
    }
}

/// The "…" button at the end of a song row.
struct SongMenu: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let song: Song
    var removal: SongRemoval? = nil
    /// Off on the song's own album page.
    var showsAlbum = true
    var allowsLibraryRemoval = true
    @State private var menuFrame: CGRect = .zero
    var body: some View {
        Menu {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                store.player.playNext([song])
            }
            FavoriteAction(song: song)
            AddToPlaylistMenu(songs: [song])
            Button("Share Song", systemImage: "square.and.arrow.up") {
                store.songShareRequest = song
            }
            if let album = showsAlbum ? store.album(song.albumId) : nil,
                let artist = store.artistPage(for: song)
            {
                Menu {
                    Button("Album", systemImage: "square.stack") { store.pageRequest = .album(album) }
                    Button("Artist", systemImage: "music.microphone") { store.pageRequest = .artist(artist) }
                } label: {
                    Label("Go to", systemImage: "arrow.forward.circle")
                }
            } else if let album = showsAlbum ? store.album(song.albumId) : nil {
                Menu {
                    Button("Album", systemImage: "square.stack") { store.pageRequest = .album(album) }
                } label: {
                    Label("Go to", systemImage: "arrow.forward.circle")
                }
            } else if let artist = store.artistPage(for: song) {
                Menu {
                    Button("Artist", systemImage: "music.microphone") { store.pageRequest = .artist(artist) }
                } label: {
                    Label("Go to", systemImage: "arrow.forward.circle")
                }
            }
            NavigationLink {
                TrackInfoView(song: song)
            } label: {
                Label("Track Info", systemImage: "info.circle")
            }
            if let removal {
                Button(removal.title, systemImage: "minus.circle", action: removal.action)
            }
            if allowsLibraryRemoval {
                Button("Remove from MeloRoam", systemImage: "trash", role: .destructive) {
                    store.presentSongRemoval(song, anchor: menuFrame)
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.body).foregroundStyle(theme.secondary).frame(width: 36, height: 44)
                .contentShape(Rectangle())
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { frame in
                    menuFrame = frame
                }
        }
        .accessibilityLabel("Actions for \(song.title)")
    }
}

/// "Add to Playlist" submenu: existing playlists, newest first, plus a new one.
struct AddToPlaylistMenu: View {
    let songs: [Song]
    var body: some View {
        Menu {
            AddToPlaylistItems { songs }
        } label: {
            Label("Add to Playlist", systemImage: "music.note.list")
        }
        .disabled(songs.isEmpty)
    }
}

/// The choices inside an "Add to Playlist" menu.
struct AddToPlaylistItems: View {
    @Environment(AppStore.self) private var store
    /// Name offered when creating a new playlist from a library folder.
    var suggestedName: String = ""
    let songs: () -> [Song]
    var body: some View {
        Button("New Playlist…", systemImage: "plus") {
            store.requestNewPlaylist(songs: songs(), suggestedName: suggestedName)
        }
        if !store.playlists.isEmpty {
            Section {
                ForEach(store.playlists.reversed()) { playlist in
                    Button(playlist.name, systemImage: "music.note.list") {
                        store.addToPlaylist(songs(), playlist)
                    }
                }
            }
        }
    }
}

/// Keep the allowance next to the action as the selection changes.
struct ImportAllowanceLabel: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    let selected: Int

    var body: some View {
        if let remaining = store.remainingFreeSlots {
            let over = selected > remaining
            Label {
                Text(L("\(countedSongs(remaining)) remaining in your free library."))
            } icon: {
                Image(systemName: over ? "exclamationmark.triangle.fill" : "info.circle")
            }
            .font(Theme.Typography.labelMd)
            .foregroundStyle(over ? Theme.warning : theme.onSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, Theme.Spacing.gutterSM)
        }
    }
}

/// Centered empty page with a direct way to import music.
struct LibraryEmptyState: View {
    @Environment(AppStore.self) private var store
    let title: LocalizedStringKey
    let symbol: String
    let message: LocalizedStringKey
    var importsFolder = false
    var body: some View {
        if store.library == nil {
            ContentUnavailableView(
                "Library unavailable", systemImage: "exclamationmark.triangle",
                description: Text("MeloRoam couldn’t open your music. Restart the app to try again."))
        } else {
            ContentUnavailableView {
                Label(title, systemImage: symbol)
            } description: {
                Text(message)
            } actions: {
                if importsFolder {
                    ImportFolderButton()
                } else {
                    ImportMusicButton()
                }
            }
        }
    }
}

struct ImportMusicButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button {
            store.requestImportFiles()
        } label: {
            if store.importing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Importing…")
                }
            } else {
                Label("Import Local Music", systemImage: "plus")
            }
        }
        .buttonStyle(.glass).controlSize(.large)
        .disabled(store.libraryBusy)
    }
}

struct ImportFolderButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button {
            store.requestImportFolder()
        } label: {
            if store.importing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Importing…")
                }
            } else {
                Label("Import Folder", systemImage: "folder.badge.plus")
            }
        }
        .buttonStyle(.glass).controlSize(.large)
        .disabled(store.libraryBusy)
    }
}

struct SectionTitle: View {
    let title: LocalizedStringKey
    var body: some View {
        Text(title).font(.title3.weight(.bold)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The Play and Play Mode capsule pair under a playlist, album or list heading.
struct ListPlayControls: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var interface: PlaybackInterfaceState
    let songs: [Song]
    var source: PlaybackSource? = nil

    private var playMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                if !songs.isEmpty { store.player.playList(songs, source: source) }
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Play")
                        .font(Theme.Typography.labelLg)
                }
                .foregroundStyle(theme.inverseOnSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(theme.inverseSurface))
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play")

            Button {
                store.player.cyclePlayMode(over: songs, source: source)
            } label: {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: playMode.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text(playMode.localizedName)
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(theme.surfaceContainer))
                .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play mode")
            .accessibilityValue(playMode.localizedName)
            .accessibilityHint("Tap to cycle, touch and hold to choose")
            .playModeMenu(playMode) { store.player.setPlayMode($0, over: songs, source: source) }
        }
        .disabled(songs.isEmpty)
        .opacity(songs.isEmpty ? 0.5 : 1)
    }
}

/// A default cover for a playlist with no artwork, matching the song/album record.
struct PlaylistPlaceholderArt: View {
    let seed: String

    var body: some View {
        ArtworkPlaceholder()
            .aspectRatio(1, contentMode: .fit)
            .clipped()
    }
}
