import ImageIO
import MeloRoamCore
import PhotosUI
import SwiftUI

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
                    artworkHero(track)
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

    private func artworkHero(_ track: LocalTrack) -> some View {
        VStack(spacing: Theme.Spacing.gutterMD) {
            ArtworkView(id: track.song.coverArt, size: 600, cornerRadius: Theme.Radius.lg)
                .frame(width: 132, height: 132)
                .shadow(color: .black.opacity(0.22), radius: 12, y: 6)

            VStack(spacing: Theme.Spacing.gutterXS) {
                Text(track.song.title)
                    .font(Theme.Typography.titleLg)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(track.song.artistName)
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.gutterXS)
    }

    private func metadataSection(_ track: LocalTrack) -> some View {
        let genreYear = [track.genre, track.year.map(String.init)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let trackDisc = [
            track.song.track.map { String(format: "%02d", $0) },
            track.song.discNumber.map { L("Disc \($0)") },
        ].compactMap { $0 }.joined(separator: " · ")

        let artist = (track.song.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let albumArtist = (track.song.albumArtist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDistinctAlbumArtist =
            !albumArtist.isEmpty && albumArtist.caseInsensitiveCompare(artist) != .orderedSame

        var rows: [(String, String, Bool)] = [
            (L("Title"), track.song.title, false),
            (L("Artist"), artist, false),
            (L("Album"), track.song.album ?? "", false),
        ]
        if hasDistinctAlbumArtist {
            rows.append((L("Album Artist"), albumArtist, false))
        }
        rows += [
            (L("Genre · Year"), genreYear, false),
            (L("Track · Disc"), trackDisc, true),
        ]
        rows = rows.filter { !$0.1.isEmpty }

        return VStack(alignment: .leading, spacing: Theme.Spacing.gutterSM) {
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
            meta?.oggCodec?.displayName ?? track.song.suffix?.uppercased(),
            meta?.duration.map(TimeLabel.clock) ?? track.song.duration.map { TimeLabel.clock(Double($0)) },
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        let rateBits = [
            meta?.sampleRate.map { "\($0.formatted()) Hz" },
            meta?.bitsPerSample.map { "\($0)-bit" },
        ].compactMap { $0 }.joined(separator: " · ")

        let sizeChannels = [
            meta?.fileSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
            meta?.channels.map { $0 == 2 ? L("2ch Stereo") : L("\($0)ch") },
        ].compactMap { $0 }.joined(separator: " · ")

        let filePath = [store.library?.location(of: track), track.originalFilename ?? track.filename]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " / ")

        let rows: [(String, String)] = [
            (L("Format · Duration"), formatDuration),
            (L("Sample Rate · Bit Depth"), rateBits),
            (L("File Size · Channels"), sizeChannels),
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
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: Theme.Spacing.gutterSM)
            Text(value)
                .font(mono ? Theme.Typography.monoMd : Theme.Typography.bodyMd)
                .monospacedDigit()
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
                .truncationMode(.tail)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
    }
}

/// Edits a track's tags and cover art inside MeloRoam. The audio file keeps its own tags.
struct TrackEditView: View {
    private enum PendingArtwork {
        case none
        case custom(data: Data, preview: UIImage)
        case restoreFile(preview: UIImage?)

        var isCustom: Bool {
            if case .custom = self { return true }
            return false
        }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let track: LocalTrack
    @State private var fields: TrackFields
    @State private var restoringTags = false
    @State private var trackNumber = ""
    @State private var disc = ""
    @State private var year = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pendingArtwork: PendingArtwork = .none
    @State private var loadingArtwork = false
    @State private var artworkError: String?
    @State private var saving = false
    @State private var restorePreviewTask: Task<Void, Never>?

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

    private var hasArtworkChange: Bool {
        switch pendingArtwork {
        case .none: false
        case .custom: true
        case .restoreFile: track.edits?.customArtwork == true
        }
    }

    private var hasChanges: Bool {
        edited != track.fields || hasArtworkChange || (restoringTags && track.edits != nil)
    }

    private var canRestore: Bool {
        if edited != track.tagFields || (!restoringTags && track.edits != nil) { return true }
        switch pendingArtwork {
        case .none: return track.edits?.customArtwork == true
        case .custom: return true
        case .restoreFile: return false
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterLG) {
                    artworkCard

                    CarbonGroupedList {
                        textRow("Title", $fields.title, placeholder: track.tagFields.title)
                        Divider().overlay(theme.outlineVariant)
                        textRow("Artist", $fields.artist)
                        Divider().overlay(theme.outlineVariant)
                        textRow("Album Artist", $fields.albumArtist)
                        Divider().overlay(theme.outlineVariant)
                        textRow("Album", $fields.album)
                        Divider().overlay(theme.outlineVariant)
                        textRow("Genre", $fields.genre)
                    }

                    CarbonGroupedList {
                        numberRow("Year", $year, maxDigits: 4)
                        Divider().overlay(theme.outlineVariant)
                        numberRow("Track", $trackNumber, maxDigits: 3)
                        Divider().overlay(theme.outlineVariant)
                        numberRow("Disc", $disc, maxDigits: 3)
                    }

                    Text("MeloRoam keeps your edits when you refresh metadata. The audio file isn’t modified.")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .padding(.horizontal, 4)

                    Button {
                        restoreFileTags()
                    } label: {
                        Text("Restore File Tags")
                            .font(Theme.Typography.bodyMd)
                            .underline()
                            .foregroundStyle(theme.onSurfaceVariant)
                            .padding(.vertical, Theme.Spacing.gutterSM)
                            .padding(.horizontal, Theme.Spacing.gutterMD)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canRestore || saving)
                    .opacity(canRestore ? 1 : 0.45)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Theme.Spacing.gutterSM)
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterLG)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit Track")
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground(reservesBottomChrome: false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!hasChanges || saving || loadingArtwork)
                }
            }
            .task(id: selectedPhoto) {
                guard let item = selectedPhoto else { return }
                await loadSelectedPhoto(item)
            }
            .onDisappear {
                restorePreviewTask?.cancel()
            }
        }
        .tint(theme.accent)
        .dismissesKeyboardOnTap()
    }

    private var artworkCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
            VStack(spacing: Theme.Spacing.gutterMD) {
                artworkPreview
                    .frame(width: 132, height: 132)

                PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        if loadingArtwork {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 16, weight: .medium))
                        }
                        Text("Edit Artwork")
                            .font(Theme.Typography.labelLg)
                    }
                    .foregroundStyle(theme.onSurface)
                    .padding(.vertical, Theme.Spacing.gutterXS)
                    .padding(.horizontal, Theme.Spacing.gutterMD)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(saving || loadingArtwork)

                if let artworkError {
                    Text(artworkError)
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(Theme.error)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var artworkPreview: some View {
        switch pendingArtwork {
        case .none:
            ArtworkView(id: track.song.coverArt, size: 600, cornerRadius: Theme.Radius.lg)
        case .custom(_, let preview):
            localArtworkImage(preview)
        case .restoreFile(let preview):
            if let preview {
                localArtworkImage(preview)
            } else {
                ArtworkView(id: nil, size: 600, cornerRadius: Theme.Radius.lg)
            }
        }
    }

    private func localArtworkImage(_ image: UIImage) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    private func textRow(
        _ label: LocalizedStringKey, _ value: Binding<String>, placeholder: String = ""
    ) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Text(label)
                .font(Theme.Typography.bodyLg)
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
                .layoutPriority(1)
            TextField(
                label,
                text: value,
                prompt: Text(placeholder.isEmpty ? L("None") : placeholder)
                    .foregroundStyle(theme.onSurfaceVariant)
            )
            .font(Theme.Typography.bodyLg)
            .foregroundStyle(theme.onSurface)
            .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, 14)
    }

    private func numberRow(
        _ label: LocalizedStringKey, _ value: Binding<String>, maxDigits: Int
    ) -> some View {
        HStack(spacing: Theme.Spacing.gutterMD) {
            Text(label)
                .font(Theme.Typography.bodyLg)
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
                .layoutPriority(1)
            TextField(
                label,
                text: value,
                prompt: Text("None").foregroundStyle(theme.onSurfaceVariant)
            )
            .font(Theme.Typography.bodyLg)
            .monospacedDigit()
            .foregroundStyle(theme.onSurface)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .onChange(of: value.wrappedValue) { _, new in
                let digits = String(new.filter(\.isNumber).prefix(maxDigits))
                if digits != new { value.wrappedValue = digits }
            }
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, 14)
    }

    private func restoreFileTags() {
        restorePreviewTask?.cancel()
        artworkError = nil
        selectedPhoto = nil
        let tags = track.tagFields
        restoringTags = true
        fields = tags
        trackNumber = tags.track.map(String.init) ?? ""
        disc = tags.disc.map(String.init) ?? ""
        year = tags.year.map(String.init) ?? ""

        if track.edits?.customArtwork == true {
            pendingArtwork = .restoreFile(preview: nil)
            let trackID = track.id
            restorePreviewTask = Task {
                let data = await store.originalEmbeddedArtwork(for: trackID)
                guard !Task.isCancelled else { return }
                let image = await Task.detached(priority: .userInitiated) {
                    data.flatMap { Self.prepareArtwork(from: $0, maxPixelSize: 600)?.preview }
                }.value
                guard !Task.isCancelled else { return }
                if case .restoreFile = pendingArtwork {
                    pendingArtwork = .restoreFile(preview: image)
                }
            }
        } else {
            pendingArtwork = .none
        }
    }

    private func loadSelectedPhoto(_ item: PhotosPickerItem) async {
        loadingArtwork = true
        artworkError = nil
        defer {
            loadingArtwork = false
            selectedPhoto = nil
        }
        do {
            guard let rawData = try await item.loadTransferable(type: Data.self) else {
                artworkError = L("Couldn’t load the selected image.")
                return
            }
            guard !Task.isCancelled else { return }
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.prepareArtwork(from: rawData, maxPixelSize: 1200)
            }.value
            guard !Task.isCancelled else { return }
            guard let prepared else {
                artworkError = L("Couldn’t load the selected image.")
                return
            }
            restorePreviewTask?.cancel()
            pendingArtwork = .custom(data: prepared.data, preview: prepared.preview)
        } catch {
            guard !Task.isCancelled else { return }
            artworkError = L("Couldn’t load the selected image.")
        }
    }

    private func save() {
        let updatedFields = edited
        let artworkUpdate: TrackArtworkUpdate =
            switch pendingArtwork {
            case .none: .keep
            case .custom(let data, _): .replace(data)
            case .restoreFile: track.edits?.customArtwork == true ? .restoreFromFile : .keep
            }

        if case .keep = artworkUpdate {
            if store.editTrack(track.id, fields: updatedFields, restoringTags: restoringTags) { dismiss() }
            return
        }

        saving = true
        Task {
            let saved = await store.editTrack(
                track.id, fields: updatedFields, artwork: artworkUpdate, restoringTags: restoringTags)
            saving = false
            if saved { dismiss() }
        }
    }

    nonisolated static func prepareArtwork(
        from rawData: Data, maxPixelSize: Int
    ) -> (data: Data, preview: UIImage)? {
        guard let source = CGImageSourceCreateWithData(rawData as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage)
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        return (jpeg, image)
    }
}
