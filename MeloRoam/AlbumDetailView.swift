import SwiftUI
import MeloRoamCore

struct AlbumDetailView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    let album: Album
    @State private var showingInfo = false

    var body: some View {
        let current = store.album(album.id)
        let shown = current ?? album
        let songs = current?.songs ?? []
        ScrollView {
            VStack(spacing: Theme.Spacing.gutterXL) {
                header(shown: shown, songs: songs, exists: current != nil)
                albumHero(shown: shown, songs: songs, exists: current != nil)
                if current == nil {
                    ContentUnavailableView(
                        "Album removed", systemImage: "square.stack",
                        description: Text("This album is no longer in your library."))
                } else {
                    trackList(songs, albumArtist: shown.artistName)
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
            CollectionInfoView(
                title: shown.name, songs: songs,
                details: [
                    (String(localized: "Artist"), shown.artistName),
                    (String(localized: "Genre"), shown.genre),
                    (String(localized: "Year"), shown.year.map(String.init)),
                ])
        }
    }

    private func header(shown: Album, songs: [Song], exists: Bool) -> some View {
        let isFav = store.isFavorite(album.id, as: .album)
        return HStack(spacing: Theme.Spacing.gutterMD) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }

            Spacer()

            if exists {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    CarbonIconButton(
                        systemName: isFav ? "heart.fill" : "heart",
                        accessibilityLabel: isFav ? "Remove album from favorites" : "Favorite album",
                        size: 44,
                        foreground: isFav ? theme.accent : theme.onSurfaceVariant
                    ) {
                        store.toggleFavorite(album.id, as: .album)
                    }

                    Menu {
                        SongCollectionActions(songs: songs)
                        Button("Album Info", systemImage: "info.circle") { showingInfo = true }
                    } label: {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(theme.onSurface)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(theme.surfaceContainer))
                            .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                            .contentShape(.circle)
                    }
                    .disabled(songs.isEmpty)
                    .accessibilityLabel("Album actions")
                }
            }
        }
    }

    private func albumHero(shown: Album, songs: [Song], exists: Bool) -> some View {
        VStack(spacing: Theme.Spacing.gutterMD) {
            ArtworkView(id: shown.coverArt, size: 800, cornerRadius: Theme.Radius.xl, bordered: false)
                .frame(width: 224, height: 224)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                        .strokeBorder(theme.outlineVariant, lineWidth: 1)
                }

            VStack(spacing: 4) {
                Text(shown.name)
                    .font(Theme.Typography.headlineLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                if let artist = artist(of: shown) {
                    NavigationLink {
                        ArtistDetailView(artist: artist)
                    } label: {
                        Text(shown.artistName)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Open artist page")
                } else {
                    Text(shown.artistName)
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.accent)
                }

                let meta = albumMetaLine(shown, songs: songs)
                if !meta.isEmpty {
                    Text(meta)
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                }
            }

            if exists {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Button {
                        store.player.play(songs)
                    } label: {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Play Album")
                                .font(Theme.Typography.labelLg)
                        }
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(theme.inverseSurface))
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(songs.isEmpty)
                    .opacity(songs.isEmpty ? 0.5 : 1)

                    Button {
                        store.player.shuffle(songs)
                    } label: {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Image(systemName: "shuffle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.accent)
                            Text("Shuffle")
                                .font(Theme.Typography.labelLg)
                                .foregroundStyle(theme.onSurface)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(theme.surfaceContainerHigh))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(songs.isEmpty)
                    .opacity(songs.isEmpty ? 0.5 : 1)
                }
                .padding(.top, Theme.Spacing.gutterXS)
            }
        }
    }

    private func albumMetaLine(_ album: Album, songs: [Song]) -> String {
        var parts: [String] = []
        if let year = album.year { parts.append(String(year)) }
        if !songs.isEmpty {
            parts.append(countedSongs(songs.count))
            let totalSeconds = songs.reduce(0) { $0 + ($1.duration ?? 0) }
            if totalSeconds > 0 { parts.append(TimeLabel.clock(Double(totalSeconds))) }
            if let suffix = songs.first?.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
                parts.append(suffix.uppercased())
            }
        }
        return parts.joined(separator: " · ")
    }

    private func artist(of album: Album) -> Artist? {
        guard let id = album.artistId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            return nil
        }
        return store.artist(id) ?? Artist(id: id, name: album.artistName)
    }

    private func trackList(_ songs: [Song], albumArtist: String) -> some View {
        let discGroups = Dictionary(grouping: songs.enumerated().map { ($0.offset, $0.element) }) {
            $0.1.discNumber ?? 1
        }
        let sortedDiscs = discGroups.keys.sorted()
        let multipleDiscs = sortedDiscs.count > 1

        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
            ForEach(sortedDiscs, id: \.self) { disc in
                let items = discGroups[disc] ?? []
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                    if multipleDiscs {
                        HStack {
                            Text("DISC \(disc)")
                                .font(Theme.Typography.labelLg)
                                .tracking(1)
                                .foregroundStyle(theme.onSurfaceVariant)
                            Spacer()
                            if let first = items.first?.1, let bits = store.track(first.id)?.metadata?.bitsPerSample {
                                Text("\(bits)-bit")
                                    .font(Theme.Typography.monoMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                            }
                        }
                    }

                    CarbonGroupedList {
                        ForEach(Array(items.enumerated()), id: \.element.1.id) { rowIndex, pair in
                            if rowIndex > 0 {
                                Divider().overlay(theme.outlineVariant)
                            }
                            let (songIndex, song) = pair
                            AlbumTrackRow(
                                song: song,
                                number: song.track ?? songIndex + 1,
                                showArtist: song.artistName != albumArtist,
                                showsAlbum: false
                            ) {
                                store.player.play(songs, at: songIndex)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A numbered track row, shared by album and playlist pages.
struct AlbumTrackRow: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var interface: PlaybackInterfaceState
    let song: Song
    let number: Int
    let showArtist: Bool
    var removal: SongRemoval? = nil
    var showsAlbum = true
    let action: () -> Void

    var body: some View {
        let isPlaying = interface.current?.id == song.id
        HStack(spacing: Theme.Spacing.gutterMD) {
            Button(action: action) {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    Group {
                        if isPlaying {
                            Image(systemName: "waveform")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        } else {
                            Text(String(format: "%02d", number))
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
                        Text(subtitle)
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

            SongMenu(song: song, removal: removal, showsAlbum: showsAlbum)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
        .background(isPlaying ? theme.surfaceContainerHigh : Color.clear)
    }

    private var subtitle: String {
        let clock = TimeLabel.clock(Double(song.duration ?? 0))
        if showArtist {
            return "\(song.artistName) · \(clock)"
        }
        return clock
    }
}
