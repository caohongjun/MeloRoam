import SwiftUI
import MeloRoamCore

private enum PlayerSheet: Hashable, Identifiable {
    case lyrics, queue, stylePicker, equalizer, trackInfo
    case share(Song)
    var id: Self { self }
}

struct NowPlayingView: View {
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let safeAreaInsets: EdgeInsets
    let motion: PlayerDismissalMotion
    let onClose: (CGFloat) -> Void
    private enum Panel { case lyrics, queue }
    @State private var lyrics = PlayerLyrics()
    @State private var panel = Panel.lyrics
    @State private var presentedSheet: PlayerSheet?
    @State private var artistError: String?
    @State private var previewStyle: PlayerStyleOption?
    @State private var cassetteSeek: Double?

    private var isPreviewing: Bool { previewStyle != nil && !store.pro.isPro }
    private var artworkRatio: CGFloat { activeStyle == .cassette ? CassetteArtworkView.ratio : 1 }

    private var activeStyle: PlayerStyleOption {
        previewStyle ?? store.effectivePlayerStyle
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                theme.background.ignoresSafeArea()
                if let song = interface.current {
                    let width = geometry.size.width - safeAreaInsets.leading - safeAreaInsets.trailing
                    let height = geometry.size.height - safeAreaInsets.top - safeAreaInsets.bottom
                    let division = geometry.activeDivision?.offsetBy(
                        dx: -safeAreaInsets.leading, dy: -safeAreaInsets.top)
                    Group {
                        if let layout = TabletopLayout(height: height, division: division) {
                            tabletop(song, width: width, layout: layout)
                        } else if division == nil, let columns = PlaybackColumns.landscape(
                            width: width, height: height, compactHeight: verticalSize == .compact
                        ) {
                            landscape(song, height: height, columns: columns)
                        } else {
                            let columns = PlaybackColumns(
                                width: width, height: height, regular: horizontalSize == .regular, division: division)
                            HStack(spacing: columns?.gap ?? 0) {
                                playerColumn(song, width: columns?.leading ?? width, height: height, wide: columns != nil)
                                    .frame(width: columns?.leading ?? min(460, max(0, width)))
                                if let columns {
                                    companionPanel.frame(width: columns.trailing)
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                    .padding(safeAreaInsets)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .modifier(PlayerSurfaceMotion(motion: motion, reduceMotion: reduceMotion))
            .onAppear { motion.resize(height: geometry.size.height) }
            .onChange(of: geometry.size.height) { _, height in motion.resize(height: height) }
        }
        .contentShape(Rectangle())
        .preferredColorScheme(activeStyle == .cassette ? nil : .dark)
        .onChange(of: activeStyle) { _, _ in cassetteSeek = nil }
        .onChange(of: reduceMotion) { _, _ in motion.interrupt() }
        .onChange(of: presentedSheet) { _, sheet in
            if sheet != nil { motion.interrupt() }
        }
        .onChange(of: store.pro.isPro) { _, isPro in
            if isPro { previewStyle = nil }
        }
        .task(id: "\(store.isLibraryLoaded):\(interface.current?.id ?? ""):\(store.lyricsRevision)") {
            await lyrics.load(from: store)
        }
        .onReceive(player.$elapsed) { lyrics.update(at: $0) }
        .onDisappear {
            previewStyle = nil
            motion.stop()
        }
        .accessibilityAction(.escape) { close() }
        .accessibilityAction(named: Text("Close player")) { close() }
        .accessibilityAction(named: Text("Show lyrics")) { presentedSheet = .lyrics }
        .accessibilityAction(named: Text("Show queue")) { presentedSheet = .queue }
        .modifier(PlayerPaywall(active: presentedSheet != .equalizer))
        .sheet(item: $presentedSheet) { sheet in
            Group {
                switch sheet {
                case .lyrics:
                    LyricsView(model: lyrics)
                case .queue:
                    PlayerQueueSheet()
                case .stylePicker:
                    PlayerStylePickerView(coverArt: interface.current?.coverArt, previewStyle: $previewStyle)
                case .equalizer:
                    EqualizerView()
                        .modifier(PlayerPaywall(active: true))
                case .share(let song):
                    SongShareSheet(song: song)
                case .trackInfo:
                    if let song = interface.current {
                        NavigationStack {
                            TrackInfoView(song: song)
                        }
                    }
                }
            }
            .environment(store)
            .environmentObject(player)
            .environmentObject(interface)
            .environment(\.appTheme, theme)
            .environment(\.locale, store.appLanguage.locale)
            .presentationDetents(sheet == .stylePicker ? [.medium, .large] : [.large])
            .presentationDragIndicator(.visible)
        }
        .alert(
            "Artist unavailable",
            isPresented: Binding(get: { artistError != nil }, set: { if !$0 { artistError = nil } })
        ) {
            Button("OK", role: .cancel) { artistError = nil }
        } message: {
            Text(artistError ?? "")
        }
    }

    private func landscape(_ song: Song, height: CGFloat, columns: PlaybackColumns) -> some View {
        let art = max(0, min(columns.leading - 16, (height - (isPreviewing ? 114 : 72)) * artworkRatio, 380))
        let showLyrics = height >= 324 && interface.error == nil
        return HStack(spacing: columns.gap) {
            VStack(spacing: 8) {
                topBar(song)
                if art >= 80 {
                    artworkStage(song: song, availableWidth: art)
                        .frame(width: art, height: art / artworkRatio)
                }
                if isPreviewing { previewBanner }
            }
            .padding(.horizontal, 8)
            .frame(width: columns.leading)
            .frame(maxHeight: .infinity, alignment: .top)

            VStack(spacing: 10) {
                trackMetaRow(song, showBadge: height >= 360, showLyricsButton: !showLyrics)
                if showLyrics { lyricPreviewCard }
                playerCard(wide: false, compact: columns.trailing < 380 || height < 372)
                if interface.error != nil {
                    ScrollView { playbackError }.scrollBounceBehavior(.basedOnSize)
                }
            }
            .padding(8)
            .frame(width: columns.trailing)
        }
        .padding(.vertical, 4)
    }

    private func tabletop(_ song: Song, width: CGFloat, layout: TabletopLayout) -> some View {
        let sideBySide = width >= 550
        let column = sideBySide ? (width - 12) / 2 : width
        let art = max(0, min(column - 32, (layout.upper - (sideBySide ? 80 : 154)) * artworkRatio,
                             activeStyle == .cassette ? 420 : 320))
        return VStack(spacing: layout.gap) {
            HStack(spacing: 12) {
                VStack(spacing: 8) {
                    topBar(song)
                    if art > 0 {
                        artworkStage(song: song, availableWidth: art)
                            .frame(width: art, height: art / artworkRatio)
                    }
                    if !sideBySide { lyricPreviewCard }
                }
                .padding(.horizontal, 12)
                .frame(width: column)
                if sideBySide {
                    LyricsView(model: lyrics, embedded: true)
                        .padding(.vertical, 12)
                        .frame(width: column)
                }
            }
            .frame(height: layout.upper)
            .clipped()

            HStack(spacing: 12) {
                ScrollView {
                    VStack(spacing: 12) {
                        playerCard(wide: false, compact: column < 366)
                        trackMetaRow(song)
                        if isPreviewing { previewBanner }
                        playbackError
                    }
                    .padding(12)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: column)
                if sideBySide {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Queue").font(Theme.Typography.titleLg)
                            .foregroundStyle(theme.onSurface)
                            .padding([.top, .leading], 16)
                        PlayerQueueView(onSelect: {}).songPrompts()
                    }
                    .frame(width: column)
                }
            }
            .frame(height: layout.lower)
            .clipped()
        }
    }

    private func playerColumn(_ song: Song, width: CGFloat, height: CGFloat, wide: Bool) -> some View {
        let margin: CGFloat = width < 320 ? 8 : Theme.Spacing.pageMargin
        return VStack(spacing: height < 650 ? 8 : Theme.Spacing.gutterLG) {
            topBar(song).zIndex(1)
            // Let the actual control and text heights determine the remaining artwork space.
            GeometryReader { stage in
                let size = min(420, stage.size.width, stage.size.height * artworkRatio)
                if size >= 80 {
                    artworkStage(song: song, availableWidth: size)
                        .frame(width: size, height: size / artworkRatio)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxHeight: wide ? 480 : 420)
            if isPreviewing { previewBanner }
            trackMetaRow(song)
            if !wide { lyricPreviewCard }
            playerCard(wide: wide, compact: width < 366)
            playbackError
        }
        .padding(.horizontal, margin)
        .padding(.vertical, Theme.Spacing.gutterSM)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var companionPanel: some View {
        VStack(spacing: Theme.Spacing.gutterLG) {
            Picker("NOW PLAYING", selection: $panel) {
                Text("Lyrics").tag(Panel.lyrics)
                Text("Queue").tag(Panel.queue)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.Spacing.pageMargin)
            switch panel {
            case .lyrics: LyricsView(model: lyrics, embedded: true)
            case .queue: PlayerQueueView(onSelect: {}).songPrompts()
            }
        }
        .padding(.vertical, Theme.Spacing.gutterLG)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var playbackError: some View {
        if let error = interface.error {
            VStack(spacing: 6) {
                Text(error)
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(Theme.warning)
                    .multilineTextAlignment(.center)
                Button("Retry playback", systemImage: "arrow.clockwise") { player.retry() }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func topBar(_ song: Song) -> some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            CarbonIconButton(
                systemName: "chevron.down",
                accessibilityLabel: "Minimize player",
                size: 44,
                foreground: theme.onSurface
            ) {
                close()
            }

            Spacer(minLength: 0)

            Button {
                if let destination = store.album(song.albumId) ?? Album(song: song) {
                    open(.album(destination))
                }
            } label: {
                VStack(spacing: 2) {
                    Text("NOW PLAYING")
                        .font(Theme.Typography.labelSm)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .tracking(1)
                        .foregroundStyle(theme.onSurfaceVariant)
                    Text(song.album ?? song.artistName)
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .disabled(song.albumId == nil)

            Spacer(minLength: 0)

            CarbonIconButton(
                systemName: activeStyle == .cassette ? "recordingtape" : "opticaldisc",
                accessibilityLabel: "Player Style",
                foreground: theme.accent
            ) {
                presentedSheet = .stylePicker
            }
            .accessibilityValue(activeStyle.displayName)

            Menu {
                SleepMenu()
                Button("Track Info & Tags", systemImage: "info.circle") {
                    presentedSheet = .trackInfo
                }
                if let album = store.album(song.albumId) ?? Album(song: song) {
                    Button("Go to Album", systemImage: "square.stack") {
                        open(.album(album))
                    }
                }
                if let artist = store.artistPage(for: song) {
                    Button("Go to Artist", systemImage: "music.microphone") {
                        open(.artist(artist))
                    }
                }
            } label: {
                Image(systemName: interface.sleep == .off ? "ellipsis" : "moon.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.onSurface)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(theme.surfaceContainer))
                    .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                    .contentShape(.circle)
            }
            .accessibilityLabel("Playback options")
        }
    }

    @ViewBuilder
    private func artworkStage(song: Song, availableWidth: CGFloat) -> some View {
        switch activeStyle {
        case .classic:
            ArtworkView(
                id: song.coverArt, size: 1200, cornerRadius: Theme.Radius.xl, bordered: false,
                waveformMeter: interface.artworkMeter(for: song, inPlayer: true),
                showsCoverWaveform: true
            )
                .frame(maxWidth: availableWidth)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                        .strokeBorder(theme.outlineVariant, lineWidth: 1)
                }
        case .vinyl:
            VinylArtworkView(
                coverArt: song.coverArt,
                isPlaying: interface.isPlaying && !interface.buffering,
                isExpanded: interface.expanded,
                diameter: min(availableWidth, 320)
            )
            .frame(maxWidth: availableWidth)
            .aspectRatio(1, contentMode: .fit)
        case .cassette:
            CassetteArtworkView(
                coverArt: song.coverArt, caption: song.album ?? song.title,
                player: player, scrubbingTo: cassetteSeek,
                isPlaying: interface.isPlaying && !interface.buffering && interface.expanded
            )
            .frame(width: availableWidth)
        }
    }

    private var previewBanner: some View {
        Button {
            guard let previewStyle else { return }
            store.selectPlayerStyle(previewStyle)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                Text(activeStyle == .cassette
                    ? L("Previewing Cassette · Unlock Pro") : L("Previewing Vinyl · Unlock Pro"))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(Theme.Typography.labelMd)
            .foregroundStyle(theme.accent)
            .padding(.horizontal, Theme.Spacing.gutterMD)
            .padding(.vertical, 6)
            .background(Capsule().fill(theme.accent.opacity(0.13)))
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func trackMetaRow(_ song: Song, showBadge: Bool = true, showLyricsButton: Bool = false) -> some View {
        let badge = showBadge ? audioSpecBadge(for: song) : nil
        return VStack(alignment: .leading, spacing: 4) {
            if let badge {
                Text(badge)
                    .font(Theme.Typography.monoMd)
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                            .fill(theme.accent.opacity(0.13))
                    )
            }
            HStack(spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        trackLabels(song)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        trackLabels(song)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showLyricsButton {
                    CarbonIconButton(systemName: "quote.bubble", accessibilityLabel: "Show lyrics",
                                     size: 44, foreground: theme.accent) { presentedSheet = .lyrics }
                }
                let selected = store.favoriteIDs.contains(song.id)
                Button {
                    store.setFavorite(!selected, songs: [song])
                } label: {
                    Image(systemName: selected ? "heart.fill" : "heart")
                        .font(Theme.Typography.headlineMd)
                        .foregroundStyle(selected ? theme.accent : theme.onSurface)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selected ? L("Remove from Favorites") : L("Add to Favorites"))
                .disabled(store.playlistsLocked)

                Button {
                    presentedSheet = .equalizer
                } label: {
                    Image(systemName: "slider.vertical.3")
                        .font(Theme.Typography.headlineMd)
                        .foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Equalizer & Audio Effects")
                .accessibilityValue(store.audioEffects.isEnabled ? L("On") : L("Off"))

                Button {
                    presentedSheet = .share(song)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(Theme.Typography.headlineMd)
                        .foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share Song")
            }
        }
    }

    @ViewBuilder
    private func trackLabels(_ song: Song) -> some View {
        Text(song.title)
            .font(Theme.Typography.headlineMd)
            .foregroundStyle(theme.onSurface)
            .lineLimit(1)
        Button {
            openArtist(song)
        } label: {
            Text(song.artistName)
                .font(Theme.Typography.bodyLg)
                .foregroundStyle(theme.onSurfaceVariant)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
    }

    private func audioSpecBadge(for song: Song) -> String? {
        var parts: [String] = []
        let meta = store.track(song.id)?.metadata
        if let codec = meta?.oggCodec {
            parts.append(codec.displayName)
        } else if let suffix = song.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            parts.append(suffix.uppercased())
        }
        if let meta {
            var rateParts: [String] = []
            if let sr = meta.sampleRate, sr > 0 {
                let khz = Double(sr) / 1000.0
                rateParts.append(khz.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(khz))kHz" : String(format: "%.1fkHz", khz))
            }
            if let bits = meta.bitsPerSample, bits > 0 {
                rateParts.append("\(bits)-bit")
            }
            if !rateParts.isEmpty {
                parts.append(rateParts.joined(separator: "/"))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var lyricPreviewCard: some View {
        let lines = currentLyricLines()
        return Button {
            presentedSheet = .lyrics
        } label: {
            CarbonCard(padding: Theme.Spacing.gutterMD, cornerRadius: Theme.Radius.xl) {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lines.primary)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(1)
                        if let secondary = lines.secondary {
                            Text(secondary)
                                .font(Theme.Typography.bodyMd)
                                .foregroundStyle(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "quote.bubble")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open full synced lyrics")
    }

    private func currentLyricLines() -> (primary: String, secondary: String?) {
        lyrics.current?.preview(at: lyrics.activeLine) ?? (L("Lyrics"), L("View or import lyrics"))
    }

    /// Mirrors the player's mode so this button matches the one on album and playlist pages.
    private var playMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }

    private func playerCard(wide: Bool, compact: Bool) -> some View {
        CarbonCard(padding: compact ? 6 : Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(spacing: Theme.Spacing.gutterMD) {
                ZStack {
                    HStack {
                        Button {
                            player.cyclePlayMode()
                        } label: {
                            Image(systemName: playMode.symbol)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(theme.accent)
                                .frame(width: 44, height: 44)
                                .contentShape(.circle)
                        }
                        .accessibilityLabel("Play mode")
                        .accessibilityValue(playMode.localizedName)
                        .playModeMenu(playMode) { player.setPlayMode($0) }

                        Spacer()

                        Button {
                            if wide { panel = .queue } else { presentedSheet = .queue }
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(theme.onSurfaceVariant)
                                .frame(width: 44, height: 44)
                                .contentShape(.circle)
                        }
                        .accessibilityLabel("Open playback queue")
                    }

                    HStack(spacing: compact ? 2 : Theme.Spacing.gutterLG) {
                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accent)
                                .frame(width: compact ? 44 : 52, height: 52)
                                .contentShape(.circle)
                        }
                        .accessibilityLabel("Previous track")

                        Button {
                            player.toggle()
                        } label: {
                            let playAccent = theme.transportAccent
                            ZStack {
                                Circle()
                                    .fill(theme.inverseSurface)
                                    .frame(width: compact ? 52 : 64, height: compact ? 52 : 64)
                                if interface.buffering {
                                    ProgressView().tint(playAccent)
                                } else if interface.isPlaying {
                                    Image(systemName: "pause.fill")
                                        .font(.system(size: 26, weight: .semibold))
                                        .foregroundStyle(playAccent)
                                } else {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 26, weight: .semibold))
                                        .foregroundStyle(playAccent)
                                        .offset(x: 2)
                                }
                            }
                        }
                        .accessibilityLabel(
                            interface.isPlaying || interface.buffering
                                ? L("Pause") : L("Play"))

                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accent)
                                .frame(width: compact ? 44 : 52, height: 52)
                                .contentShape(.circle)
                        }
                        .accessibilityLabel("Next track")
                    }
                }
                .buttonStyle(.plain)

                PlayerSeekView(previewTime: activeStyle == .cassette ? $cassetteSeek : .constant(nil))
            }
        }
    }

    private func close() { onClose(0) }

    /// Closes the player, then the current tab slides the page in.
    private func open(_ page: LibraryPage) {
        store.pageRequest = page
        close()
    }

    private func openArtist(_ song: Song) {
        guard let artist = store.artistPage(for: song) else {
            artistError = L("This song has no artist metadata.")
            return
        }
        open(.artist(artist))
    }
}
