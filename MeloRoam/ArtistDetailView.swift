import SwiftUI
import MeloRoamCore

struct ArtistDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var interface: PlaybackInterfaceState
    let artist: Artist
    @State private var showingInfo = false
    @State private var showAllTracks = false

    var body: some View {
        let albums = store.albums.filter { $0.artistId == artist.id }
        let songs = store.songs(by: artist)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header()
                hero(albums: albums, songs: songs)

                if !albums.isEmpty {
                    if !songs.isEmpty {
                        topTracksSection(songs: songs)
                    }
                    albumsSection(albums: albums)
                } else {
                    ContentUnavailableView(
                        String(localized: "No albums yet"),
                        systemImage: "music.mic",
                        description: Text("Import music by this artist to view their albums."))
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.section)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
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

    private func header() -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }

            Spacer()
        }
    }

    private func hero(albums: [Album], songs: [Song]) -> some View {
        var metaParts: [String] = []
        metaParts.append(countedSongs(songs.count))
        metaParts.append(albums.count == 1 ? String(localized: "1 Album") : String(localized: "\(albums.count) Albums"))
        if let suffix = songs.first?.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            metaParts.append(suffix.uppercased())
        }

        return VStack(spacing: Theme.Spacing.gutterMD) {
            ArtistPortraitView(artist: artist, cornerRadius: 48, size: 300)
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))

            VStack(spacing: 4) {
                Text(artist.name)
                    .font(Theme.Typography.headlineLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(metaParts.joined(separator: " · "))
                    .font(Theme.Typography.monoMd)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
            }

            if !songs.isEmpty {
                ListPlayControls(songs: songs)
                    .padding(.top, Theme.Spacing.gutterXS)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func topTracksSection(songs: [Song]) -> some View {
        let visible = showAllTracks ? songs : Array(songs.prefix(5))
        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            HStack {
                Text("Top Tracks")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Spacer()
                if songs.count > 5 {
                    Button {
                        withAnimation(Theme.Motion.stateChange) { showAllTracks.toggle() }
                    } label: {
                        Text(showAllTracks ? "Show Less" : "View All")
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            CarbonGroupedList {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, song in
                    if index > 0 { Divider().overlay(theme.outlineVariant) }
                    artistTrackRow(song: song, index: index, allSongs: songs)
                }
            }
        }
    }

    private func artistTrackRow(song: Song, index: Int, allSongs: [Song]) -> some View {
        let isPlaying = interface.current?.id == song.id
        let sub = [song.album, song.duration.map { TimeLabel.clock(Double($0)) }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        return HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                store.player.playRow(allSongs, at: index)
                store.player.expanded = true
            } label: {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    Group {
                        if isPlaying {
                            // Bars that move with the music, instead of a still waveform glyph.
                            PlayingIndicator()
                        } else {
                            Text(String(format: "%02d", index + 1))
                                .font(Theme.Typography.monoMd)
                                .monospacedDigit()
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                    }
                    .frame(width: 24, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurface)
                            .lineLimit(1)
                        Text(sub)
                            .font(Theme.Typography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(isPlaying ? theme.accent : theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            SongMenu(song: song)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .background(isPlaying ? theme.surfaceContainerHigh : Color.clear)
    }

    private func albumsSection(albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
            Text("Albums")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: Theme.Spacing.gutterMD, alignment: .top),
                    GridItem(.flexible(), spacing: Theme.Spacing.gutterMD, alignment: .top),
                ],
                spacing: Theme.Spacing.gutterMD
            ) {
                ForEach(albums) { album in
                    NavigationLink {
                        AlbumDetailView(album: album)
                    } label: {
                        CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.xl) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
                                ArtworkView(id: album.coverArt, cornerRadius: Theme.Radius.lg)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(album.name)
                                        .font(Theme.Typography.titleMd)
                                        .foregroundStyle(theme.onSurface)
                                        .lineLimit(1)
                                    let detail = [
                                        album.year.map(String.init),
                                        album.songs.first?.suffix?.uppercased(),
                                    ].compactMap { $0 }.joined(separator: " · ")
                                    Text(detail.isEmpty ? album.artistName : detail)
                                        .font(Theme.Typography.labelMd)
                                        .foregroundStyle(theme.onSurfaceVariant)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
