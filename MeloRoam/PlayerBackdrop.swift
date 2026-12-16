import SwiftUI

struct PlayerBackdrop: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [theme.playerPrimary, theme.playerSecondary, theme.playerPrimary], startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.22), location: 0),
                        .init(color: .black.opacity(0.46), location: 0.5),
                        .init(color: .black.opacity(0.78), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
