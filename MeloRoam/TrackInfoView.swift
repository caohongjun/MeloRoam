import SwiftUI
import MeloRoamCore

struct TrackInfoView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State private var editing = false
    @State private var showTagsTip = false
    private var track: LocalTrack? { store.track(song.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterXL) {
                header

                if let track {
                    summaryCard(track)
                    metadataSection(track)
                    audioSpecsSection(track)
                } else {
                    ContentUnavailableView("Track no longer available", systemImage: "music.note")
                        .padding(.top, 48)
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterXL)
            .padding(.bottom, Theme.Spacing.section)
        }
        .scrollIndicators(.never)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .sheet(isPresented: $editing) {
            if let track { TrackEditView(track: track) }
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            HStack(spacing: Theme.Spacing.gutterSM) {
                CarbonIconButton(
                    systemName: "chevron.left",
                    accessibilityLabel: "Back",
                    size: 44,
                    foreground: theme.onSurface
                ) {
                    dismiss()
                }
                Text("Track Info & Tags")
                    .font(Theme.Typography.headlineMd)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if track != nil {
                Button {
                    editing = true
                } label: {
                    Text("Edit Tags")
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.inverseOnSurface)
                        .padding(.horizontal, Theme.Spacing.gutterLG)
                        .padding(.vertical, Theme.Spacing.gutterSM)
                        .background(Capsule().fill(theme.inverseSurface))
                }
                .buttonStyle(.plain)
                .disabled(store.libraryBusy)
            }
        }
    }

    private func summaryCard(_ track: LocalTrack) -> some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                ArtworkView(id: track.song.coverArt, size: 192, cornerRadius: Theme.Radius.lg)
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    let badge = specHeader(track)
                    if !badge.isEmpty {
                        Text(badge)
                            .font(Theme.Typography.monoMd)
                            .foregroundStyle(theme.accent)
                            .lineLimit(1)
                    }
                    Text(track.song.title)
                        .font(Theme.Typography.titleLg)
                        .foregroundStyle(theme.onSurface)
                        .lineLimit(1)
                    let sub = [track.song.artistName, track.song.album]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    Text(sub)
                        .font(Theme.Typography.bodyMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func specHeader(_ track: LocalTrack) -> String {
        var parts: [String] = []
        if let suffix = track.song.suffix, !suffix.isEmpty { parts.append(suffix.uppercased()) }
        if let sr = track.metadata?.sampleRate, sr > 0 {
            let khz = Double(sr) / 1000.0
            let rate = khz.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(khz))kHz" : String(format: "%.1fkHz", khz)
            if let bits = track.metadata?.bitsPerSample, bits > 0 {
                parts.append("\(rate) / \(bits)-bit")
            } else {
                parts.append(rate)
            }
        }
        return parts.joined(separator: " · ")
    }

    private func metadataSection(_ track: LocalTrack) -> some View {
        let genreYear = [track.genre, track.year.map(String.init)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let trackDisc = [
            track.song.track.map { String(format: "%02d", $0) },
            track.song.discNumber.map { "Disc \($0)" },
        ].compactMap { $0 }.joined(separator: " · ")

        let rows: [(String, String, Bool)] = [
            (String(localized: "Title"), track.song.title, false),
            (String(localized: "Artist"), track.song.artist ?? "", false),
            (String(localized: "Album"), track.song.album ?? "", false),
            (String(localized: "Album Artist"), track.song.albumArtist ?? "", false),
            (String(localized: "Genre · Year"), genreYear, false),
            (String(localized: "Track · Disc"), trackDisc, true),
        ].filter { !$0.1.isEmpty }

        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            HStack {
                HStack(spacing: Theme.Spacing.gutterXS) {
                    Text("METADATA TAGS")
                        .font(Theme.Typography.labelMd)
                        .tracking(0.8)
                        .foregroundStyle(theme.onSurfaceVariant)
                    Button {
                        withAnimation(Theme.Motion.stateChange) { showTagsTip.toggle() }
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tag editing info")
                }

                Spacer()

                if track.edits != nil {
                    Button {
                        _ = store.editTrack(track.id, fields: track.tagFields)
                    } label: {
                        Text("Restore")
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.libraryBusy)
                }
            }
            .padding(.horizontal, 4)

            if showTagsTip {
                Text("Edits are saved in MeloRoam’s index and never modify original audio files.")
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .padding(Theme.Spacing.gutterMD)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .fill(theme.surfaceContainerHigh)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                            .strokeBorder(theme.outlineVariant, lineWidth: 1)
                    }
            }

            CarbonGroupedList {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().overlay(theme.outlineVariant) }
                    specRow(label: row.0, value: row.1, mono: row.2)
                }
            }
        }
    }

    private func audioSpecsSection(_ track: LocalTrack) -> some View {
        let meta = track.metadata
        let formatDuration = [
            track.song.suffix?.uppercased(),
            meta?.duration.map(TimeLabel.clock) ?? track.song.duration.map { TimeLabel.clock(Double($0)) },
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        let rateBits = [
            meta?.sampleRate.map { "\($0.formatted()) Hz" },
            meta?.bitsPerSample.map { "\($0)-bit" },
        ].compactMap { $0 }.joined(separator: " · ")

        let sizeChannels = [
            meta?.fileSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
            meta?.channels.map { $0 == 2 ? "2ch Stereo" : "\($0)ch" },
        ].compactMap { $0 }.joined(separator: " · ")

        let filePath = [store.library?.location(of: track), track.originalFilename ?? track.filename]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " / ")

        let rows: [(String, String)] = [
            (String(localized: "Format · Duration"), formatDuration),
            (String(localized: "Sample Rate · Bit Depth"), rateBits),
            (String(localized: "File Size · Channels"), sizeChannels),
        ].filter { !$0.1.isEmpty }

        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
            Text("AUDIO & FILE SPECS")
                .font(Theme.Typography.labelMd)
                .tracking(0.8)
                .foregroundStyle(theme.onSurfaceVariant)
                .padding(.horizontal, 4)

            CarbonGroupedList {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().overlay(theme.outlineVariant) }
                    specRow(label: row.0, value: row.1, mono: true)
                }
                if !filePath.isEmpty {
                    if !rows.isEmpty { Divider().overlay(theme.outlineVariant) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("File Path")
                            .font(Theme.Typography.labelMd)
                            .foregroundStyle(theme.onSurfaceVariant)
                        Text(filePath)
                            .font(Theme.Typography.monoMd)
                            .foregroundStyle(theme.onSurface)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Spacing.gutterLG)
                    .padding(.vertical, Theme.Spacing.gutterMD)
                }
            }
        }
    }

    private func specRow(label: String, value: String, mono: Bool) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Text(label)
                .font(Theme.Typography.labelMd)
                .foregroundStyle(theme.onSurfaceVariant)
            Spacer(minLength: Theme.Spacing.gutterSM)
            Text(value)
                .font(mono ? Theme.Typography.monoMd : Theme.Typography.bodyMd)
                .monospacedDigit()
                .foregroundStyle(theme.onSurface)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
    }
}

/// Edits a track's tags inside MeloRoam. The audio file keeps its own tags.
private struct TrackEditView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let track: LocalTrack
    @State private var fields: TrackFields
    @State private var trackNumber = ""
    @State private var disc = ""
    @State private var year = ""

    init(track: LocalTrack) {
        self.track = track
        let fields = track.fields
        _fields = State(initialValue: fields)
        _trackNumber = State(initialValue: fields.track.map(String.init) ?? "")
        _disc = State(initialValue: fields.disc.map(String.init) ?? "")
        _year = State(initialValue: fields.year.map(String.init) ?? "")
    }

    private var edited: TrackFields {
        var value = fields
        value.track = Int(trackNumber.trimmingCharacters(in: .whitespaces))
        value.disc = Int(disc.trimmingCharacters(in: .whitespaces))
        value.year = Int(year.trimmingCharacters(in: .whitespaces))
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    text("Title", $fields.title, placeholder: track.tagFields.title)
                    text("Artist", $fields.artist)
                    text("Album artist", $fields.albumArtist)
                    text("Album", $fields.album)
                    text("Genre", $fields.genre)
                }.listRowBackground(theme.surface)
                Section {
                    number("Year", $year, maxDigits: 4)
                    number("Track", $trackNumber, maxDigits: 3)
                    number("Disc", $disc, maxDigits: 3)
                } footer: {
                    Text(
                        "MeloRoam keeps your edits when you refresh metadata. The audio file isn’t modified.")
                }.listRowBackground(theme.surface)
                if track.edits != nil || edited != track.tagFields {
                    Section {
                        Button("Restore File Tags", systemImage: "arrow.uturn.backward", role: .destructive) {
                            let tags = track.tagFields
                            fields = tags
                            trackNumber = tags.track.map(String.init) ?? ""
                            disc = tags.disc.map(String.init) ?? ""
                            year = tags.year.map(String.init) ?? ""
                        }
                    }.listRowBackground(theme.surface)
                }
            }
            .scrollIndicators(.never)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit Track").navigationBarTitleDisplayMode(.inline)
            .pageBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.editTrack(track.id, fields: edited) { dismiss() }
                    }
                    .disabled(edited == track.fields)
                }
            }
        }
    }

    private func text(_ label: LocalizedStringKey, _ value: Binding<String>, placeholder: String = "") -> some View {
        LabeledContent(label) {
            TextField(
                label, text: value,
                prompt: Text(placeholder.isEmpty ? String(localized: "None") : placeholder)
            )
            .multilineTextAlignment(.trailing)
        }
    }

    private func number(_ label: LocalizedStringKey, _ value: Binding<String>, maxDigits: Int) -> some View {
        LabeledContent(label) {
            TextField(label, text: value, prompt: Text("None")).keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .onChange(of: value.wrappedValue) { _, new in
                    let digits = String(new.filter(\.isNumber).prefix(maxDigits))
                    if digits != new { value.wrappedValue = digits }
                }
        }
    }
}
