import SwiftUI
import MeloRoamCore

private enum PlayerSheet: Equatable, Identifiable {
    case lyrics, queue, stylePicker, trackInfo
    var id: Self { self }
}

struct NowPlayingView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let safeAreaInsets: EdgeInsets
    let motion: PlayerDismissalMotion
    let onClose: (CGFloat) -> Void
    @State private var presentedSheet: PlayerSheet?
    @State private var artistError: String?
    @State private var previewStyle: PlayerStyleOption?
    @State private var previewLyrics: StructuredLyrics?

    private var activeStyle: PlayerStyleOption {
        previewStyle ?? store.effectivePlayerStyle
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                theme.background.ignoresSafeArea()
                if let song = interface.current {
                    VStack(spacing: Theme.Spacing.gutterLG) {
                        topBar(song)
                        artworkStage(song: song, availableWidth: min(geometry.size.width - Theme.Spacing.pageMargin * 2, 420))
                        if previewStyle == .vinyl && !store.pro.isPro {
                            previewBanner
                        }
                        trackMetaRow(song)
                        lyricPreviewCard
                        playerCard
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
                    .padding(.horizontal, Theme.Spacing.pageMargin)
                    .padding(.top, safeAreaInsets.top + Theme.Spacing.gutterSM)
                    .padding(.bottom, safeAreaInsets.bottom + Theme.Spacing.gutterLG)
                    .frame(maxWidth: 460, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .modifier(PlayerSurfaceMotion(motion: motion, reduceMotion: reduceMotion))
            .onAppear { motion.resize(height: geometry.size.height) }
            .onChange(of: geometry.size.height) { _, height in motion.resize(height: height) }
        }
        .contentShape(Rectangle())
        .onChange(of: reduceMotion) { _, _ in motion.interrupt() }
        .onChange(of: presentedSheet) { _, sheet in
            if sheet != nil { motion.interrupt() }
        }
        .onChange(of: store.pro.isPro) { _, isPro in
            if isPro { previewStyle = nil }
        }
        .task(id: "\(store.sessionID):\(interface.current?.id ?? "")") {
            previewLyrics = nil
            guard let library = store.library, let song = interface.current else { return }
            let loaded = try? await library.lyrics(for: song)
            guard !Task.isCancelled, interface.current?.id == song.id else { return }
            previewLyrics = loaded?.first(where: { $0.synced }) ?? loaded?.first
        }
        .onDisappear {
            previewStyle = nil
            motion.stop()
        }
        .accessibilityAction(.escape) { close() }
        .accessibilityAction(named: Text("Close player")) { close() }
        .accessibilityAction(named: Text("Show lyrics")) { presentedSheet = .lyrics }
        .accessibilityAction(named: Text("Show queue")) { presentedSheet = .queue }
        .sheet(item: $presentedSheet) { sheet in
            Group {
                switch sheet {
                case .lyrics:
                    LyricsView()
                case .queue:
                    PlayerQueueSheet()
                case .stylePicker:
                    PlayerStylePickerView(coverArt: interface.current?.coverArt, previewStyle: $previewStyle)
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
            .presentationDetents(sheet == .stylePicker ? [.medium] : [.large])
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

    private func topBar(_ song: Song) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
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

            Menu {
                Button("Track Info & Tags", systemImage: "info.circle") {
                    presentedSheet = .trackInfo
                }
                Button("Player Style (\(activeStyle.displayName))", systemImage: "opticaldisc") {
                    presentedSheet = .stylePicker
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
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.onSurface)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(theme.surfaceContainer))
                    .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                    .contentShape(.circle)
            }
            .accessibilityLabel("Track info and metadata")
        }
    }

    @ViewBuilder
    private func artworkStage(song: Song, availableWidth: CGFloat) -> some View {
        switch activeStyle {
        case .classic:
            ArtworkView(id: song.coverArt, size: 1200, cornerRadius: Theme.Radius.xl, bordered: false)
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
        }
    }

    private var previewBanner: some View {
        Button {
            store.pro.presentPaywall(.playerStyle) {
                store.selectedPlayerStyle = .vinyl
                previewStyle = nil
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("Previewing Vinyl · Unlock Pro")
            }
            .font(Theme.Typography.labelMd)
            .foregroundStyle(theme.inverseOnSurface)
            .padding(.horizontal, Theme.Spacing.gutterMD)
            .padding(.vertical, 6)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.plain)
    }

    private func trackMetaRow(_ song: Song) -> some View {
        let badge = audioSpecBadge(for: song)
        return HStack(alignment: .top, spacing: Theme.Spacing.gutterMD) {
            VStack(alignment: .leading, spacing: 4) {
                if let badge {
                    Text(badge)
                        .font(Theme.Typography.monoMd)
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                                .fill(theme.accentSoft)
                        )
                }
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
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func audioSpecBadge(for song: Song) -> String? {
        var parts: [String] = []
        if let suffix = song.suffix?.trimmingCharacters(in: .whitespacesAndNewlines), !suffix.isEmpty {
            parts.append(suffix.uppercased())
        }
        if let meta = store.track(song.id)?.metadata {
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
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open full synced lyrics")
    }

    private func currentLyricLines() -> (primary: String, secondary: String?) {
        guard let lyrics = previewLyrics, !lyrics.line.isEmpty else {
            return (String(localized: "Lyrics"), String(localized: "Tap to view embedded lyrics"))
        }
        let nonEmpty = lyrics.line.enumerated().filter { !$0.element.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else {
            return (String(localized: "Lyrics"), String(localized: "Tap to view embedded lyrics"))
        }
        if let active = lyrics.activeLineIndex(at: player.elapsed),
            let pos = nonEmpty.firstIndex(where: { $0.offset >= active })
        {
            let first = nonEmpty[pos].element.value
            let second = pos + 1 < nonEmpty.count ? nonEmpty[pos + 1].element.value : nil
            return (first, second)
        }
        let first = nonEmpty[0].element.value
        let second = nonEmpty.count > 1 ? nonEmpty[1].element.value : nil
        return (first, second)
    }

    /// Mirrors the player's mode so this button matches the one on album and playlist pages.
    private var playMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }

    private var playerCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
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
                            presentedSheet = .queue
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(theme.onSurfaceVariant)
                                .frame(width: 44, height: 44)
                                .contentShape(.circle)
                        }
                        .accessibilityLabel("Open playback queue")
                    }

                    HStack(spacing: Theme.Spacing.gutterMD) {
                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accent)
                                .frame(width: 52, height: 52)
                        }
                        .accessibilityLabel("Previous track")

                        Button {
                            player.toggle()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(theme.inverseSurface)
                                    .frame(width: 64, height: 64)
                                // The player's accent comes from the cover and can be white, which would
                                // vanish on this white circle; the button always uses the ember accent.
                                if interface.buffering {
                                    ProgressView().tint(Theme.accent)
                                } else if interface.isPlaying {
                                    PlayStateBars()
                                } else {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 26, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .offset(x: 2)
                                }
                            }
                        }
                        .accessibilityLabel(
                            interface.isPlaying || interface.buffering
                                ? String(localized: "Pause") : String(localized: "Play"))

                        Button {
                            player.next()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accent)
                                .frame(width: 52, height: 52)
                        }
                        .accessibilityLabel("Next track")
                    }
                }
                .buttonStyle(.plain)

                PlayerSeekView()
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
            artistError = String(localized: "This song has no artist metadata.")
            return
        }
        open(.artist(artist))
    }
}

/// The player's main button while a song plays: the song's own levels as five bars, on the white
/// circle, so it reads as the music moving rather than a pause icon. Still a pause button: tapping
/// it pauses. With Reduce Motion the bars hold their current heights.
private struct PlayStateBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private let height: CGFloat = 26

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let levels = interface.levels.levels
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: height * 0.18) {
                ForEach(0..<AudioLevelMeter.bands, id: \.self) { band in
                    let reading = band < levels.count ? CGFloat(levels[band]) : 0
                    // A slow wobble keeps the bars moving between the meter's readings.
                    let wobble = reduceMotion ? 0 : 0.16 * sin(time * 2.6 + Double(band))
                    let filled = min(1, max(0.16, reading + wobble))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: height * 0.15, height: max(height * 0.14, height * filled))
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}
