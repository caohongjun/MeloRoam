import SwiftUI
import MeloRoamCore

private enum PlayerSheet: Equatable, Identifiable {
    case lyrics, queue, stylePicker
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
    @ScaledMetric(relativeTo: .body) private var metadataHeight: CGFloat = 94
    @ScaledMetric(relativeTo: .caption) private var playbackErrorHeight: CGFloat = 76
    @State private var presentedSheet: PlayerSheet?
    @State private var artistError: String?
    @State private var previewStyle: PlayerStyleOption?

    private var activeStyle: PlayerStyleOption {
        previewStyle ?? store.effectivePlayerStyle
    }

    var body: some View {
        GeometryReader { geometry in
            let headerHeight: CGFloat = 44
            let bodyHeight = max(0, geometry.size.height - safeAreaInsets.top - safeAreaInsets.bottom - 80)
            let controlsHeight =
                headerHeight + metadataHeight + 44 + 72 + 44 + (interface.error == nil ? 0 : playbackErrorHeight + 12)
            let width = max(0, min(640, geometry.size.width - 28, bodyHeight - controlsHeight))
            ZStack(alignment: .bottom) {
                PlayerBackdrop()
                Group {
                    if let song = interface.current {
                        VStack(spacing: 12) {
                            topBar
                            artworkStage(song: song, size: width)
                            if previewStyle == .vinyl && !store.pro.isPro {
                                previewBanner
                            }
                            PlayerSeekView()
                            trackMetadata(song)
                            transportControls
                            if let error = interface.error {
                                VStack(spacing: 6) {
                                    Text(error).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                                    Button("Retry playback", systemImage: "arrow.clockwise") { player.retry() }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                        .frame(minHeight: bodyHeight, alignment: .top)
                        .padding(.horizontal, 14)
                        .padding(.top, safeAreaInsets.top + 4)
                        .padding(.bottom, safeAreaInsets.bottom + 76)
                        .frame(maxWidth: 664)
                        .frame(maxWidth: .infinity)
                    }
                }
                bottomControls
                    .padding(.horizontal, 20)
                    .frame(maxWidth: 664)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, safeAreaInsets.bottom + 12)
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
                }
            }
            .environment(store)
            .environmentObject(player)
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

    private var topBar: some View {
        HStack {
            Button {
                close()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 44, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close player")

            Spacer()

            Button {
                presentedSheet = .stylePicker
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: activeStyle == .vinyl ? "opticaldisc" : "square.inset.filled")
                    Text(activeStyle.displayName)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.white.opacity(0.14), in: Capsule())
            }
            .accessibilityLabel("Player style")
            .accessibilityValue(activeStyle.displayName)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func artworkStage(song: Song, size: CGFloat) -> some View {
        switch activeStyle {
        case .classic:
            ArtworkView(id: song.coverArt, size: 1200, cornerRadius: Theme.playerArtworkCornerRadius)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.24), radius: 14, y: 7)
        case .vinyl:
            VinylArtworkView(
                coverArt: song.coverArt,
                isPlaying: interface.isPlaying && !interface.buffering,
                isExpanded: interface.expanded,
                diameter: size
            )
            .frame(width: size, height: size)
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
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.accent.opacity(0.85), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func trackMetadata(_ song: Song) -> some View {
        VStack(spacing: 4) {
            Button {
                openArtist(song)
            } label: {
                Text(song.artistName).font(.body).foregroundStyle(.white.opacity(0.82)).lineLimit(1)
            }.buttonStyle(.plain).accessibilityHint("Open artist page")

            Text(song.title)
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)

            if let albumName = song.album, !albumName.isEmpty {
                Button {
                    if let destination = store.album(song.albumId) ?? Album(song: song) {
                        open(.album(destination))
                    }
                } label: {
                    Text(albumName).font(.body).foregroundStyle(.white.opacity(0.58)).lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(song.albumId == nil)
                .accessibilityHint("Open album page")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .frame(height: metadataHeight)
    }

    private var transportControls: some View {
        HStack(spacing: 32) {
            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.end.fill").font(.system(size: 24)).frame(width: 56, height: 56)
            }
            .foregroundStyle(.white)
            .accessibilityLabel("Previous track")

            Button {
                player.toggle()
            } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 66, height: 66)
                        .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
                    if interface.buffering {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: interface.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.black)
                            .offset(x: interface.isPlaying ? 0 : 2)
                    }
                }
                .frame(width: 72, height: 72)
            }
            .accessibilityLabel(
                interface.isPlaying || interface.buffering ? String(localized: "Pause") : String(localized: "Play"))

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.end.fill").font(.system(size: 24)).frame(width: 56, height: 56)
            }
            .foregroundStyle(.white)
            .accessibilityLabel("Next track")
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    /// Mirrors the player's mode so this button matches the one on album and playlist pages.
    private var playMode: PlayMode {
        if interface.queue.shuffled { return .shuffle }
        return interface.queue.repeatMode == .one ? .repeatOne : .sequential
    }

    private var bottomControls: some View {
        HStack(spacing: 24) {
            Button {
                presentedSheet = .lyrics
            } label: {
                Text("LYRICS")
                    .font(.caption.weight(.semibold)).tracking(2.4)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(.white.opacity(0.8))
            .accessibilityLabel("Lyrics").accessibilityHint("Open lyrics")

            Button {
                player.cyclePlayMode()
            } label: {
                Image(systemName: playMode.symbol).font(.title3)
                    .foregroundStyle(theme.accent)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Play mode")
            .accessibilityValue(playMode.localizedName)
            .accessibilityHint("Tap to cycle, touch and hold to choose")
            .playModeMenu(playMode) { player.setPlayMode($0) }

            Button {
                presentedSheet = .queue
            } label: {
                Text("QUEUE")
                    .font(.caption.weight(.semibold)).tracking(2.4)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(.white.opacity(0.8))
            .accessibilityLabel("Queue").accessibilityHint("Open play queue")
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 300)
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
