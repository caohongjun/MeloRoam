import SwiftUI
import MeloRoamCore

struct ArtistDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let artist: Artist
    @State private var showingInfo = false

    var body: some View {
        let albums = store.albums.filter { $0.artistId == artist.id }
        let songs = store.songs(by: artist)
        let coverID = store.artistCoverArt(for: artist)
        ScrollView {
            VStack(spacing: 0) {
                ArtworkHeaderView(id: coverID, artist: artist)
                VStack(alignment: .leading, spacing: 24) {
                    Text(artist.name)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                    if !albums.isEmpty {
                        PlaybackButtons(songs: songs) {
                            FavoriteButton(id: artist.id, kind: .artist)
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            SectionTitle(title: "Albums")
                            AlbumGrid(albums: albums)
                        }
                    } else {
                        ContentUnavailableView(
                            String(localized: "No albums yet"),
                            systemImage: "music.mic",
                            description: Text("Import music by this artist to view their albums."))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .artworkPage()
        .toolbar {
            if !albums.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        SongCollectionActions(songs: songs)
                        Button("Artist Info", systemImage: "info.circle") { showingInfo = true }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(.white)
                    }
                    .accessibilityLabel("Artist actions")
                }
            }
        }
        .sheet(isPresented: $showingInfo) {
            let genres = Set(albums.compactMap(\.genre)).sorted().joined(separator: ", ")
            CollectionInfoView(
                title: artist.name, songs: songs,
                details: [
                    (String(localized: "Albums"), String(albums.count)),
                    (String(localized: "Genres"), genres),
                ])
        }
    }
}
