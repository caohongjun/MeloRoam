import SwiftUI
import MeloRoamCore

struct ArtistPortraitView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let artist: Artist
    var cornerRadius: CGFloat = 0
    /// Pixel size to decode; list rows pass a small one.
    var size = 1200

    var body: some View {
        let coverID = store.artistCoverArt(for: artist)
        Group {
            if let coverID {
                ArtworkView(id: coverID, size: size, cornerRadius: cornerRadius, bordered: cornerRadius > 0)
            } else {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        ZStack {
                            LinearGradient(
                                colors: [theme.elevated, theme.surface], startPoint: .topLeading,
                                endPoint: .bottomTrailing)
                            Image(systemName: "music.mic")
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(theme.secondary.opacity(0.45))
                                .padding(cornerRadius > 0 ? 18 : 64)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay {
                        if cornerRadius > 0 {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(theme.border, lineWidth: 1)
                        }
                    }
            }
        }
        .accessibilityHidden(true)
    }
}
