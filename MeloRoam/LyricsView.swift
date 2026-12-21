import SwiftUI
import Combine
import MeloRoamCore

/// Owned by the player so resizing between a panel and a sheet keeps a manually browsed verse.
@MainActor final class LyricReadingPosition {
    var requestID: String?
    var line: Int?
}

struct LyricsView: View {
    let readingPosition: LyricReadingPosition
    @State private var visibleLine: Int?
    var embedded = false
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [StructuredLyrics] = []
    @State private var selection = 0
    @State private var loading = true
    @State private var message: String?
    @State private var following = true
    @State private var revision = UUID()
    @State private var activeLine: Int?

    private let lyricAnchor = UnitPoint(x: 0.5, y: 0.40)
    private var lyrics: StructuredLyrics? { versions.indices.contains(selection) ? versions[selection] : nil }
    private var requestID: String { "\(store.sessionID):\(interface.current?.id ?? "")" }
    private var lyricAnimation: Animation? { reduceMotion ? nil : .smooth(duration: 0.45, extraBounce: 0) }

    var body: some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            if !embedded { header } else if versions.count > 1 { versionMenu }
            lyricsBody
            if !embedded { transportPill }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.vertical, embedded ? 0 : Theme.Spacing.gutterXL)
        .background(theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onReceive(player.$elapsed.removeDuplicates()) { updateActiveLine(at: $0) }
        .onChange(of: versions) { _, _ in updateActiveLine(at: player.elapsed) }
        .task(id: requestID) { await load() }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            if let song = interface.current {
                ArtworkView(id: song.coverArt, size: 128, cornerRadius: Theme.Radius.md)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                    Text(song.artistName)
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
            }

            if versions.count > 1 { versionMenu }

            CarbonIconButton(
                systemName: "xmark",
                accessibilityLabel: "Close lyrics",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }
        }
    }

    private var versionMenu: some View {
        Menu {
            Picker("Lyrics version", selection: $selection) {
                ForEach(versions.indices, id: \.self) { index in
                    Text(versionLabel(index)).tag(index)
                }
            }
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.onSurface)
                .frame(width: 40, height: 40)
                .background(Circle().fill(theme.surfaceContainer))
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
        }
        .accessibilityLabel("Choose lyrics version")
    }

    private var lyricsBody: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    scrollContent(proxy: proxy)
                        .padding(.vertical, Theme.Spacing.gutterMD)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .contentMargins(
                    .bottom, lyrics?.synced == true ? geometry.size.height * (1 - lyricAnchor.y) : 0,
                    for: .scrollContent
                )
                .scrollPosition(id: $visibleLine, anchor: lyricAnchor)
                .onChange(of: visibleLine) { _, line in
                    guard !following, !loading, let line else { return }
                    readingPosition.requestID = requestID
                    readingPosition.line = line
                }
                .onChange(of: following) { _, follows in
                    if follows { readingPosition.line = nil }
                }
                .onChange(of: loading) { _, loading in
                    guard !loading, readingPosition.requestID == requestID,
                          let line = readingPosition.line, lyrics?.line.indices.contains(line) == true else { return }
                    following = false
                    proxy.scrollTo(line, anchor: lyricAnchor)
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting { following = false }
                }
                .onChange(of: activeLine) { _, _ in followActiveLine(using: proxy) }
                .onChange(of: geometry.size) { _, _ in followActiveLine(using: proxy) }
                .onChange(of: selection) { _, _ in
                    updateActiveLine(at: player.elapsed)
                    following = true
                    if activeLine == nil { proxy.scrollTo(0, anchor: .top) } else { followActiveLine(using: proxy) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if lyrics?.synced == true && !following {
                        Button {
                            following = true
                            followActiveLine(using: proxy)
                        } label: {
                            Label("Follow", systemImage: "location.fill")
                                .font(Theme.Typography.labelMd)
                                .foregroundStyle(theme.inverseOnSurface)
                                .padding(.horizontal, Theme.Spacing.gutterMD)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(theme.inverseSurface))
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, Theme.Spacing.gutterSM)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func scrollContent(proxy: ScrollViewProxy) -> some View {
        if loading {
            ProgressView()
                .tint(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .accessibilityLabel("Loading lyrics")
        } else if let message {
            VStack(alignment: .leading, spacing: 10) {
                Text("Couldn't load lyrics")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Text(message)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                Button("Try again", systemImage: "arrow.clockwise") { Task { await load() } }
                    .buttonStyle(.bordered)
            }
        } else if let lyrics {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                ForEach(lyrics.line.indices, id: \.self) { index in
                    let line = lyrics.line[index]
                    Group {
                        if line.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Color.clear.frame(height: 8).accessibilityHidden(true)
                        } else {
                            let seekTime = lyrics.seekTime(for: index)
                            let isActive = activeLine == index
                            let isNext = activeLine.map { index == $0 + 1 } ?? false
                            let lineView = Text(line.value)
                                .font(isActive ? Theme.Typography.headlineLg : Theme.Typography.headlineMd)
                                .foregroundStyle(
                                    isActive
                                        ? theme.accent
                                        : (isNext || !lyrics.synced ? theme.onSurface : theme.onSurfaceVariant)
                                )
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if let seekTime {
                                Button {
                                    seek(to: seekTime, line: index, proxy: proxy)
                                } label: {
                                    lineView
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Seek to this line")
                                .accessibilityAddTraits(isActive ? .isSelected : [])
                            } else {
                                lineView
                            }
                        }
                    }
                    .id(index)
                }
            }
            .scrollTargetLayout()
            .animation(lyricAnimation, value: activeLine)
            .padding(.bottom, 32)
        } else {
            ContentUnavailableView(
                "No lyrics available", systemImage: "quote.bubble",
                description: Text("This file has no embedded lyrics."))
        }
    }

    private var transportPill: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            LyricsClockLabel()

            Spacer()

            HStack(spacing: Theme.Spacing.gutterSM) {
                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(theme.accent)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("Previous track")

                Button {
                    player.toggle()
                } label: {
                    let playAccent = store.appearance.theme.library(for: store.effectiveColorTheme).accent
                    ZStack {
                        Circle()
                            .fill(theme.inverseSurface)
                            .frame(width: 44, height: 44)
                        if interface.buffering {
                            ProgressView().tint(playAccent)
                        } else {
                            Image(systemName: interface.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(playAccent)
                                .offset(x: interface.isPlaying ? 0 : 1)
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
                        .font(.system(size: 18))
                        .foregroundStyle(theme.accent)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("Next track")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterSM)
        .background(Capsule().fill(theme.surfaceContainer))
        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
    }

    private func updateActiveLine(at seconds: Double) {
        let index = lyrics?.activeLineIndex(at: seconds)
        if activeLine != index { activeLine = index }
    }

    private func seek(to time: Double, line index: Int, proxy: ScrollViewProxy) {
        let alreadyActive = activeLine == index
        following = true
        player.seek(time)
        if alreadyActive { scroll(to: index, proxy: proxy) }
    }

    private func followActiveLine(using proxy: ScrollViewProxy) {
        guard following, let activeLine else { return }
        scroll(to: activeLine, proxy: proxy)
    }

    private func scroll(to index: Int, proxy: ScrollViewProxy) {
        withAnimation(lyricAnimation) { proxy.scrollTo(index, anchor: lyricAnchor) }
    }

    private func versionLabel(_ index: Int) -> String {
        let kind = versions[index].synced ? L("Synced") : L("Text")
        return L("Lyrics · \(kind) · \(index + 1)")
    }

    private func load() async {
        let request = UUID()
        revision = request
        activeLine = nil
        versions = []
        selection = 0
        message = nil
        loading = true
        following = true
        guard let library = store.library, let song = player.current else {
            loading = false
            return
        }
        let session = store.sessionID
        do {
            let values = try await library.lyrics(for: song)
            guard revision == request, store.sessionID == session, player.current?.id == song.id, !Task.isCancelled
            else { return }
            versions = values
        } catch {
            guard revision == request, store.sessionID == session, player.current?.id == song.id, !Task.isCancelled
            else { return }
            message = error.localizedDescription
        }
        if revision == request { loading = false }
    }
}

/// Isolated subview so 10 Hz playback clock ticks only redraw the timestamp, not the whole lyrics sheet.
private struct LyricsClockLabel: View {
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var player: PlayerStore

    var body: some View {
        Text("\(TimeLabel.clock(player.elapsed)) / \(TimeLabel.clock(player.duration))")
            .font(Theme.Typography.monoMd)
            .monospacedDigit()
            .foregroundStyle(theme.onSurfaceVariant)
    }
}
