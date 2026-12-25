import SwiftUI
import MeloRoamCore

/// Layers share the 800 × 510 coordinate space of the printed shell. Only the
/// transport observes the playback clock, so the sleeve never reloads on a tick.
struct CassetteArtworkView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // The player's separate UIKit window doesn't always inherit the SwiftUI scene phase.
    @State private var isAppActive = UIApplication.shared.applicationState == .active
    let coverArt: String?
    let caption: String
    var player: PlayerStore?
    var scrubbingTo: Double?
    var isPlaying = false

    static let ratio: CGFloat = 800 / 510

    var body: some View {
        let accent = theme.accent
        let moving = isPlaying && !reduceMotion && isAppActive
        Image("CassetteShell")
            .resizable()
            .aspectRatio(Self.ratio, contentMode: .fit)
            .shadow(color: .black.opacity(scheme == .dark ? 0.42 : 0.20), radius: 9, y: 7)
            .overlay {
                GeometryReader { proxy in
                    let unit = proxy.size.width / 800
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 34 * unit)
                            .strokeBorder(.white.opacity(scheme == .dark ? 0.25 : 0.05), lineWidth: 3 * unit)
                        VStack(spacing: 0) {
                            accent.mix(with: .white, by: 0.46)
                            accent.mix(with: .white, by: 0.17)
                            accent
                            accent.mix(with: .black, by: 0.32)
                        }
                        .frame(width: 190 * unit, height: 132 * unit)
                        .offset(x: 49 * unit, y: 161 * unit)
                        CassetteLabel(coverArt: coverArt, accent: accent)
                            .frame(width: 396 * unit, height: 245 * unit)
                            .clipShape(UnevenRoundedRectangle(topTrailingRadius: 22 * unit))
                            .offset(x: 355 * unit, y: 44 * unit)
                        Text(verbatim: caption)
                            .font(.custom("SnellRoundhand-Bold", fixedSize: 58 * unit))
                            .foregroundStyle(Color(hex: 0x282422))
                            .lineLimit(1).minimumScaleFactor(0.52)
                            .rotationEffect(.degrees(-3))
                            .frame(width: 246 * unit, height: 76 * unit)
                            .offset(x: 158 * unit, y: 59 * unit)
                        accent.frame(width: 702 * unit, height: 7 * unit)
                            .offset(x: 49 * unit, y: 287 * unit)
                        Image("CassetteWindow").resizable()
                            .frame(width: 528 * unit, height: 183 * unit)
                            .offset(x: 136 * unit, y: 148 * unit)
                        Group {
                            if let player {
                                CassetteTransport(player: player, scrubbingTo: scrubbingTo, moving: moving)
                            } else if moving {
                                TimelineView(.animation(minimumInterval: 1.0 / 24)) { tick in
                                    let time = tick.date.timeIntervalSinceReferenceDate
                                        .truncatingRemainder(dividingBy: 240)
                                    CassetteReels(position: CassettePosition(elapsed: time, duration: 240))
                                }
                            } else {
                                CassetteReels(position: CassettePosition(elapsed: 75, duration: 240))
                            }
                        }
                        .frame(width: 498 * unit, height: 153 * unit)
                        .clipShape(Capsule())
                        .overlay { Image("CassetteGlass").resizable() }
                        .offset(x: 151 * unit, y: 163 * unit)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                isAppActive = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                isAppActive = false
            }
            .accessibilityHidden(true)
    }
}

private struct CassetteLabel: View {
    @Environment(AppStore.self) private var store
    let coverArt: String?
    let accent: Color
    @State private var loaded: (id: String, image: UIImage)?

    var body: some View {
        let key = "\(store.artworkRevision):\(coverArt ?? "")"
        Color.clear
            .overlay {
                if let loaded, loaded.id == key {
                    Image(uiImage: loaded.image).resizable().scaledToFill()
                } else {
                    Image("CassetteLandscape").resizable()
                        .saturation(0.28)
                        .colorMultiply(accent.mix(with: .white, by: 0.48))
                }
            }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [.init(color: .clear, location: 0.12), .init(color: .black, location: 0.46)],
                    startPoint: .leading, endPoint: .trailing)
            }
            .task(id: key) {
                guard let coverArt, let library = store.library else {
                    loaded = nil
                    return
                }
                let image = await store.artwork.image(id: coverArt, library: library, size: 600)
                guard !Task.isCancelled else { return }
                loaded = image.map { (key, $0) }
            }
    }
}

private struct CassetteTransport: View {
    @ObservedObject var player: PlayerStore
    let scrubbingTo: Double?
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let time = scrubbingTo ?? player.elapsed
        let position = CassettePosition(elapsed: time, duration: player.duration)
        CassetteReels(position: position, rotate: !reduceMotion)
            .animation(moving && scrubbingTo == nil ? .linear(duration: 0.1) : nil, value: time)
            .id(player.playbackID)
    }
}

private struct CassetteReels: View {
    @Environment(\.appTheme) private var theme
    let position: CassettePosition
    var rotate = true

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width / 498
            reel(position.supplyRadius, degrees: position.supplyDegrees, unit: unit)
                .position(x: 92 * unit, y: 77 * unit)
            reel(position.takeUpRadius, degrees: position.takeUpDegrees + 17, unit: unit)
                .position(x: 406 * unit, y: 77 * unit)
        }
    }

    private func reel(_ radius: Double, degrees: Double, unit: CGFloat) -> some View {
        let r = radius * unit
        return ZStack {
            Circle().fill(
                RadialGradient(
                    colors: [Color(hex: 0x12100F), Color(hex: 0x39241A), Color(hex: 0x18110E)],
                    center: .center, startRadius: r * 0.6, endRadius: r)
            )
            .frame(width: 2 * r, height: 2 * r)
            Image("CassetteHub").resizable()
                .frame(width: 134 * unit, height: 134 * unit)
                .overlay {
                    theme.accent.frame(width: 16 * unit, height: 11 * unit)
                        .offset(y: -49.5 * unit)
                }
                .rotationEffect(.degrees(rotate ? degrees : 0))
        }
    }
}
