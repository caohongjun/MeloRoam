import SwiftUI
import Combine
import UniformTypeIdentifiers
import MeloRoamCore

/// One selection and playback clock for the preview, companion panel and full-screen lyrics.
@MainActor @Observable final class PlayerLyrics {
    private(set) var versions: [StructuredLyrics] = []
    private(set) var selection = 0
    private(set) var activeLine: Int?
    private(set) var loading = true
    private(set) var message: String?
    private(set) var revision = UUID()
    private(set) var preferences = LyricsPreferences()
    private(set) var source = SongLyrics.Source.embedded
    private(set) var linked = false
    private(set) var importing = false
    private var songID: String?
    private var preferenceKey: String?
    var browsedLine: Int?
    var current: StructuredLyrics? {
        guard versions.indices.contains(selection) else { return nil }
        return versions[selection].adjusted(by: preferences.adjustmentMS)
    }

    func load(from store: AppStore) async {
        let request = UUID()
        revision = request
        versions = []
        songID = nil
        preferenceKey = nil
        importing = false
        activeLine = nil
        browsedLine = nil
        message = nil
        loading = true
        defer { if revision == request { loading = false } }
        guard let library = store.library, let song = store.player.current else { return }
        do {
            let loaded = try await library.lyrics(for: song)
            guard !Task.isCancelled, revision == request, store.player.current?.id == song.id else { return }
            let key = "lyrics.version." + song.id
            preferenceKey = key
            songID = song.id
            linked = library.track(song.id)?.folderID != nil
            preferences = library.index.lyricsByTrack[song.id] ?? LyricsPreferences()
            source = loaded.source
            versions = loaded.versions
            let saved = UserDefaults.standard.object(forKey: key) as? Int
            selection = StructuredLyrics.preferredIndex(in: versions, saved: saved) ?? 0
            update(at: store.player.elapsed)
        } catch {
            if !Task.isCancelled, revision == request { message = error.localizedDescription }
        }
    }

    func changeSource(_ value: LyricsPreferences, in store: AppStore, request: UUID) async {
        guard request == revision, let songID, store.player.current?.id == songID else { return }
        store.library?.setLyrics(value, for: songID)
        await load(from: store)
    }

    func importFile(_ url: URL, in store: AppStore, request: UUID) async throws {
        guard revision == request, !importing else { return }
        importing = true
        defer { if revision == request { importing = false } }
        let text = try await LocalMusicLibrary.readLyricsFile(url)
        await changeSource(LyricsPreferences(importedText: text), in: store, request: request)
    }

    func adjust(_ milliseconds: Int, in store: AppStore) {
        guard let songID, store.player.current?.id == songID, current?.synced == true else { return }
        preferences.adjustmentMS = min(60_000, max(-60_000, milliseconds))
        store.library?.setLyrics(preferences, for: songID, adjusting: true)
        update(at: store.player.elapsed)
    }

    func choose(_ index: Int, at time: Double) {
        guard versions.indices.contains(index), let preferenceKey else { return }
        selection = index
        browsedLine = nil
        UserDefaults.standard.set(index, forKey: preferenceKey)
        update(at: time)
    }

    func update(at time: Double) {
        let next = current?.activeLineIndex(at: time)
        if activeLine != next { activeLine = next }
    }
}

struct LyricsView: View {
    let model: PlayerLyrics
    @AppStorage("lyrics.pointSize") private var pointSize = 24
    @State private var visibleLine: Int?
    @State private var showingPicker = false
    @State private var pickerRequest = UUID()
    @State private var restoreRequest: UUID?
    @State private var importError: String?
    @State private var adjusting = false
    var embedded = false
    @Environment(\.appTheme) private var theme
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    private var player: PlayerStore { store.player }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var following = true
    private var activeLine: Int? { model.activeLine }
    private var lyrics: StructuredLyrics? { model.current }
    private let lyricAnchor = UnitPoint(x: 0.5, y: 0.40)
    private var lyricAnimation: Animation? { reduceMotion ? nil : .smooth(duration: 0.45, extraBounce: 0) }

    var body: some View {
        VStack(spacing: Theme.Spacing.gutterXL) {
            if !embedded { header } else { options }
            if adjusting && lyrics?.synced == true { timingControls }
            lyricsBody
            if !embedded { transportPill }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.vertical, embedded ? 0 : Theme.Spacing.gutterXL)
        .background(theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .id(model.revision)
        .onChange(of: model.revision) { _, _ in
            adjusting = false
            restoreRequest = nil
            importError = nil
        }
        .fileImporter(
            isPresented: $showingPicker,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "lrc") ?? .data]
        ) { result in
            let request = pickerRequest
            Task {
                do {
                    try await model.importFile(result.get(), in: store, request: request)
                } catch {
                    guard model.revision == request else { return }
                    switch error {
                    case LyricsFile.ReadError.tooLarge:
                        importError = L("Choose a lyrics file up to 512 KB and 5,000 lines.")
                    case LyricsFile.ReadError.unsupported:
                        importError = L("Choose an LRC or TXT file.")
                    default:
                        importError = L("Choose a nonempty LRC or TXT file saved as UTF-8 or UTF-16.")
                    }
                }
            }
        }
        .alert(
            "Couldn’t import lyrics",
            isPresented: Binding(
                get: { importError != nil }, set: { if !$0 { importError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .alert(
            "Restore embedded lyrics?",
            isPresented: Binding(
                get: { restoreRequest != nil }, set: { if !$0 { restoreRequest = nil } }), presenting: restoreRequest
        ) { request in
            Button("Restore", role: .destructive) {
                let value = LyricsPreferences(embeddedOnly: model.linked)
                Task { await model.changeSource(value, in: store, request: request) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This clears imported lyrics and timing changes for this song. Original files stay unchanged.")
        }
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

            options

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

    private var options: some View {
        HStack(spacing: 8) {
            lyricsMenu
            Menu {
                Picker("Lyrics size", selection: $pointSize) {
                    ForEach([18, 21, 24, 28, 32, 36], id: \.self) { size in
                        Text(verbatim: String(size)).tag(size)
                    }
                }
            } label: {
                Image(systemName: "textformat.size")
                    .frame(width: 44, height: 44)
                    .foregroundStyle(theme.onSurface)
                    .background(theme.surfaceContainer, in: Circle())
            }
            .accessibilityLabel("Lyrics size")
        }
    }

    private func pickFile() {
        pickerRequest = model.revision
        showingPicker = true
    }

    private var sourceLabel: String {
        switch model.source {
        case .imported: L("Imported lyrics")
        case .matched: L("Matched LRC")
        case .embedded: lyrics == nil ? L("Lyrics") : L("Embedded lyrics")
        }
    }

    private var lyricsMenu: some View {
        Menu {
            Section(sourceLabel) {
                if model.versions.count > 1 {
                    Picker(
                        "Lyrics version",
                        selection: Binding(
                            get: { model.selection }, set: { model.choose($0, at: player.elapsed) })
                    ) {
                        // SwiftUI can finish rendering a dismissed menu after a source change.
                        ForEach(model.versions.enumerated(), id: \.offset) { index, version in
                            Text(versionLabel(version, index: index)).tag(index)
                        }
                    }
                }
                Button("Import LRC or TXT…", systemImage: "square.and.arrow.down", action: pickFile)
                if lyrics?.synced == true {
                    Button("Adjust timing", systemImage: "timer") { adjusting.toggle() }
                }
            }
            if model.source != .embedded || model.preferences.adjustmentMS != 0 {
                Button("Restore embedded lyrics", systemImage: "arrow.counterclockwise") {
                    restoreRequest = model.revision
                }
            }
            if model.linked && model.preferences.embeddedOnly {
                Button("Match LRC in folder", systemImage: "folder") {
                    let request = model.revision
                    Task { await model.changeSource(LyricsPreferences(), in: store, request: request) }
                }
            }
        } label: {
            Group {
                if model.importing { ProgressView() } else { Image(systemName: "ellipsis") }
            }
            .foregroundStyle(theme.onSurface)
            .frame(width: 44, height: 44)
            .background(theme.surfaceContainer, in: Circle())
        }
        .disabled(model.loading || model.importing || model.message != nil)
        .accessibilityLabel("Manage lyrics")
    }

    private var timingControls: some View {
        let ms = model.preferences.adjustmentMS
        return VStack(spacing: 4) {
            HStack {
                Button("Earlier", systemImage: "backward.end") { model.adjust(ms + 100, in: store) }
                    .disabled(ms >= 60_000)
                Spacer()
                Text(verbatim: String(format: "%+.1f s", Double(ms) / 1000))
                    .monospacedDigit().foregroundStyle(theme.onSurface)
                Spacer()
                Button("Later", systemImage: "forward.end") { model.adjust(ms - 100, in: store) }
                    .disabled(ms <= -60_000)
            }
            .buttonRepeatBehavior(.enabled)
            .labelStyle(.titleOnly)
            HStack {
                Button("Reset") { model.adjust(0, in: store) }.disabled(ms == 0)
                Spacer()
                Button("Done") { adjusting = false }
            }
            .font(.subheadline)
        }
        .buttonStyle(.borderless)
        .tint(theme.accent)
        .padding(12)
        .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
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
                    guard !following, !model.loading, let line else { return }
                    model.browsedLine = line
                }
                .onChange(of: following) { _, follows in
                    if follows { model.browsedLine = nil }
                }
                .onChange(of: model.loading, initial: true) { _, loading in
                    guard !loading else { return }
                    following = model.browsedLine == nil
                    if let line = model.browsedLine ?? activeLine {
                        proxy.scrollTo(line, anchor: lyricAnchor)
                    } else {
                        proxy.scrollTo(0, anchor: .top)
                    }
                }
                .onChange(of: pointSize) { followActiveLine(using: proxy) }
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting { following = false }
                }
                .onChange(of: activeLine) { _, _ in followActiveLine(using: proxy) }
                .onChange(of: geometry.size) { _, _ in followActiveLine(using: proxy) }
                .onChange(of: model.selection) { _, _ in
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
        if model.loading {
            ProgressView()
                .tint(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .accessibilityLabel("Loading lyrics")
        } else if let message = model.message {
            VStack(alignment: .leading, spacing: 10) {
                Text("Couldn't load lyrics")
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                Text(message)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                Button("Try again", systemImage: "arrow.clockwise") { Task { await model.load(from: store) } }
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
                            let lineView = verse(line.value, active: isActive, prominent: isNext || !lyrics.synced)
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
            ContentUnavailableView {
                Label("No lyrics available", systemImage: "quote.bubble")
            } actions: {
                Button("Import LRC or TXT…", systemImage: "square.and.arrow.down", action: pickFile)
                    .buttonStyle(.bordered)
                    .disabled(model.importing)
            }
        }
    }

    private func verse(_ text: String, active: Bool, prominent: Bool) -> some View {
        let parts = text.split(separator: "\n", maxSplits: 1)
        let size = CGFloat(pointSize)
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: parts.first.map(String.init) ?? text)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? theme.accent : (prominent ? theme.onSurface : theme.onSurfaceVariant))
            if parts.count == 2 {
                Text(verbatim: String(parts[1]))
                    .font(.system(size: size * 0.74, weight: .medium))
                    .foregroundStyle(active ? theme.onSurface : theme.onSurfaceVariant)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .opacity(active || prominent ? 1 : 0.78)
        .scaleEffect(active || reduceMotion ? 1 : 0.96, anchor: .leading)
        .contentShape(Rectangle())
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

    private func versionLabel(_ version: StructuredLyrics, index: Int) -> String {
        let kind = version.synced ? L("Synced") : L("Text")
        return L("Lyrics · \(kind) · \(index + 1)")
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
