import ImageIO
import MeloRoamCore
import PhotosUI
import SwiftUI

/// Details about a group of songs: the given rows, then totals worked out from the songs' files.
struct CollectionInfoView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let title: String
    let songs: [Song]
    /// Rows shown first, such as the artist or the date a playlist was made. Empty values are skipped.
    var details: [(label: String, value: String?)] = []
    /// When set, shows cover artwork controls for this playlist.
    var playlistID: String? = nil

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var loadingArtwork = false
    @State private var artworkError: String?

    private var playlist: Playlist? {
        playlistID.flatMap { store.playlist($0) }
    }

    var body: some View {
        let tracks = songs.compactMap { store.track($0.id) }
        NavigationStack {
            List {
                if let playlist {
                    Section {
                        playlistArtworkCard(playlist)
                    }
                    .listRowBackground(theme.surface)
                }
                Section {
                    ForEach(Array(details.enumerated()), id: \.offset) { _, row in
                        if let value = row.value, !value.isEmpty {
                            LabeledContent(row.label) {
                                Text(value).textSelection(.enabled).multilineTextAlignment(.trailing)
                            }
                        }
                    }
                    field("Songs", String(songs.count))
                    field("Duration", TimeLabel.localizedDuration(songs.reduce(0) { $0 + ($1.duration ?? 0) }))
                }
                .listRowBackground(theme.surface)
                if !tracks.isEmpty {
                    Section("Files") {
                        field("Format", Self.formats(tracks))
                        field("Quality", Self.quality(tracks))
                        field("Size", Self.size(tracks))
                        field("Added", Self.added(tracks))
                        field("Location", location(tracks))
                    }
                    .listRowBackground(theme.surface)
                }
            }
            .scrollIndicators(.never)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .pageBackground(reservesBottomChrome: false)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
            .task(id: selectedPhoto) {
                guard let item = selectedPhoto, let playlistID else { return }
                await loadSelectedPhoto(item, for: playlistID)
            }
        }
        // One full-height detent: iOS draws smaller sheets inset and scaled, so dragging between
        // sizes visibly resizes the text.
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func playlistArtworkCard(_ playlist: Playlist) -> some View {
        let covers = store.playlistCovers(for: playlist, songs: songs)
        return VStack(spacing: Theme.Spacing.gutterMD) {
            Group {
                if covers.isEmpty {
                    PlaylistPlaceholderArt(seed: playlist.id)
                } else {
                    ArtworkMosaic(ids: covers, tileSize: 300)
                }
            }
            .frame(width: 132, height: 132)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            }
            .accessibilityHidden(true)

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
            .disabled(loadingArtwork)

            if playlist.artworkFilename != nil {
                Button {
                    artworkError = nil
                    _ = store.setPlaylistArtwork(nil, for: playlist.id)
                } label: {
                    Text("Restore Default Cover")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                }
                .buttonStyle(.plain)
                .disabled(loadingArtwork)
            }

            if let artworkError {
                Text(artworkError)
                    .font(Theme.Typography.labelMd)
                    .foregroundStyle(Theme.error)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.gutterSM)
    }

    private func loadSelectedPhoto(_ item: PhotosPickerItem, for playlistID: String) async {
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
            _ = store.setPlaylistArtwork(prepared, for: playlistID)
        } catch {
            guard !Task.isCancelled else { return }
            artworkError = L("Couldn’t load the selected image.")
        }
    }

    private nonisolated static func prepareArtwork(from rawData: Data, maxPixelSize: Int) -> Data? {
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
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85)
    }

    @ViewBuilder private func field(_ label: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(label) { Text(value).textSelection(.enabled).multilineTextAlignment(.trailing) }
        }
    }

    /// "FLAC" or "FLAC, MP3".
    private static func formats(_ tracks: [LocalTrack]) -> String {
        var seen = Set<String>()
        return tracks.compactMap { $0.song.suffix?.uppercased() }.filter { !$0.isEmpty && seen.insert($0).inserted }
            .joined(separator: ", ")
    }

    /// "24-bit / 96 kHz" when every file shares it; otherwise nothing, since a range says little.
    private static func quality(_ tracks: [LocalTrack]) -> String? {
        let rates = Set(tracks.map { $0.metadata?.sampleRate })
        let depths = Set(tracks.map { $0.metadata?.bitsPerSample })
        guard rates.count == 1, let rate = rates.first ?? nil, rate > 0 else { return nil }
        let kilohertz = (Double(rate) / 1000).formatted(.number.precision(.fractionLength(0...1)))
        guard depths.count == 1, let depth = depths.first ?? nil, depth > 0 else { return "\(kilohertz) kHz" }
        return "\(depth)-bit / \(kilohertz) kHz"
    }

    private static func size(_ tracks: [LocalTrack]) -> String? {
        let bytes = tracks.reduce(Int64(0)) { $0 + ($1.metadata?.fileSize ?? $1.fingerprint?.size ?? 0) }
        return bytes > 0 ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : nil
    }

    /// When the songs were added, as one date or a range.
    private static func added(_ tracks: [LocalTrack]) -> String? {
        guard let first = tracks.map(\.added).min(), let last = tracks.map(\.added).max() else { return nil }
        let start = first.formatted(date: .abbreviated, time: .omitted)
        let end = last.formatted(date: .abbreviated, time: .omitted)
        return start == end ? start : "\(start) – \(end)"
    }

    /// "MeloRoam" for imported copies, or the linked folders the files are in.
    private func location(_ tracks: [LocalTrack]) -> String {
        var seen = Set<String>()
        return tracks.map { track in
            track.folderID.map { id in
                store.linkedFolders.first { $0.id == id }?.name ?? L("Linked folder")
            }
                ?? "MeloRoam"
        }
        .filter { seen.insert($0).inserted }
        .joined(separator: ", ")
    }
}
