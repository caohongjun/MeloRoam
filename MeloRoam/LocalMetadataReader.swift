import AVFoundation
import UIKit
import MeloRoamCore

enum LocalMetadataReader {
    static let version = 1

    /// Loads all metadata items from an `AVURLAsset` once so tag reading and artwork extraction share them.
    private static func loadAllMetadata(from asset: AVURLAsset) async -> [AVMetadataItem] {
        var metadata = (try? await asset.load(.commonMetadata)) ?? []
        metadata += (try? await asset.load(.metadata)) ?? []
        for format in (try? await asset.load(.availableMetadataFormats)) ?? [] {
            metadata += (try? await asset.loadMetadata(for: format)) ?? []
        }
        return metadata
    }

    static func read(_ url: URL) async throws -> TrackMetadata {
        try await readWithArtwork(url, includeArtwork: false).metadata
    }

    /// Reads tags and optionally extracts embedded artwork from a single `AVURLAsset` pass, keeping
    /// non-Sendable `AVMetadataItem` values off the main actor.
    static func readWithArtwork(
        _ url: URL,
        validatingImport filename: String? = nil,
        includeMetadata: Bool = true,
        includeArtwork: Bool = true
    ) async throws -> (metadata: TrackMetadata, artwork: Data?) {
        let ext = url.pathExtension.lowercased()
        if OggAudio.extensions.contains(ext) {
            let codec = try await Task.detached(priority: .utility) {
                try OggAudio.codec(of: url, forExtension: ext)
            }.value
            guard let codec else {
                throw LocalLibraryError.unsupported(filename ?? url.lastPathComponent)
            }
            if codec == .vorbis {
                // Some iOS releases recognize Ogg Opus but cannot open Vorbis via AVFoundation.
                let result: (metadata: TrackMetadata, artwork: Data?)
                do {
                    result = try await Task.detached(priority: .utility) { try VorbisPlayback.inspect(url) }.value
                } catch CocoaError.fileReadCorruptFile {
                    throw LocalLibraryError.unsupported(filename ?? url.lastPathComponent)
                }
                let artwork = includeArtwork ? result.artwork.flatMap { UIImage(data: $0) == nil ? nil : $0 } : nil
                return (includeMetadata ? result.metadata : TrackMetadata(), artwork)
            }
        }
        let asset = AVURLAsset(url: url)
        var audioTracks: [AVAssetTrack]?
        if let filename {
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            guard try await asset.load(.isPlayable), !tracks.isEmpty else {
                throw LocalLibraryError.unsupported(filename)
            }
            audioTracks = tracks
        }
        let metadataItems = await loadAllMetadata(from: asset)
        let opus = OggAudio.extensions.contains(ext)
            ? try? await Task.detached(priority: .utility) { try OggOpus.read(from: url) }.value : nil
        var artworkData: Data?
        if includeArtwork {
            if let image = opus?.artwork, UIImage(data: image) != nil {
                artworkData = image
            } else if url.pathExtension.lowercased() == "flac",
                let data = try? await Task.detached(priority: .utility, operation: { try FLACArtwork.image(in: url) })
                    .value,
                UIImage(data: data) != nil
            {
                artworkData = data
            } else {
                for item in metadataItems {
                    guard
                        item.commonKey == .commonKeyArtwork || item.identifier == .commonIdentifierArtwork
                            || item.identifier == .iTunesMetadataCoverArt
                            || item.identifier == .id3MetadataAttachedPicture
                    else { continue }
                    if let data = try? await item.load(.dataValue), UIImage(data: data) != nil {
                        artworkData = data
                        break
                    }
                }
            }
        }

        guard includeMetadata else {
            return (TrackMetadata(), artworkData)
        }

        var result: TrackMetadata
        if let opus {
            result = opus.metadata
        } else {
            result = try await Task.detached(priority: .utility) { try FLACMetadata.read(from: url) }.value ?? TrackMetadata()
        }
        result.fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
        if result.duration == nil, let seconds = try? await asset.load(.duration).seconds, seconds.isFinite {
            result.duration = seconds
        }
        if result.sampleRate == nil {
            let track: AVAssetTrack?
            if let audioTracks {
                track = audioTracks.first
            } else {
                track = try? await asset.loadTracks(withMediaType: .audio).first
            }
            if let track,
                let descriptions = try? await track.load(.formatDescriptions), let format = descriptions.first,
                let audio = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee
            {
                result.sampleRate = Int(audio.mSampleRate)
                result.channels = Int(audio.mChannelsPerFrame)
                if audio.mBitsPerChannel > 0 { result.bitsPerSample = Int(audio.mBitsPerChannel) }
            }
        }
        let metadata = metadataItems
        let identifiers: [AVMetadataIdentifier: String] = [
            .commonIdentifierTitle: "TITLE", .iTunesMetadataSongName: "TITLE", .id3MetadataTitleDescription: "TITLE",
            .commonIdentifierArtist: "ARTIST", .iTunesMetadataArtist: "ARTIST", .id3MetadataLeadPerformer: "ARTIST",
            .commonIdentifierAlbumName: "ALBUM", .iTunesMetadataAlbum: "ALBUM", .id3MetadataAlbumTitle: "ALBUM",
            .iTunesMetadataAlbumArtist: "ALBUMARTIST", .id3MetadataBand: "ALBUMARTIST",
            .iTunesMetadataTrackNumber: "TRACKNUMBER", .id3MetadataTrackNumber: "TRACKNUMBER",
            .iTunesMetadataDiscNumber: "DISCNUMBER", .id3MetadataPartOfASet: "DISCNUMBER",
            .iTunesMetadataLyrics: "LYRICS", .id3MetadataUnsynchronizedLyric: "LYRICS",
            .commonIdentifierCreationDate: "DATE", .iTunesMetadataReleaseDate: "DATE",
            .iTunesMetadataUserGenre: "GENRE", .iTunesMetadataUserComment: "COMMENT",
            .iTunesMetadataEncodedBy: "ENCODEDBY", .iTunesMetadataEncodingTool: "ENCODER",
            .id3MetadataRecordingTime: "DATE", .id3MetadataYear: "YEAR",
            .id3MetadataContentType: "GENRE", .id3MetadataComposer: "COMPOSER", .iTunesMetadataComposer: "COMPOSER",
            .commonIdentifierCopyrights: "COPYRIGHT", .iTunesMetadataCopyright: "COPYRIGHT",
            .id3MetadataCopyright: "COPYRIGHT",
            .iTunesMetadataPublisher: "PUBLISHER", .id3MetadataPublisher: "PUBLISHER", .id3MetadataComments: "COMMENT",
        ]
        var native = TrackMetadata()
        for item in metadata {
            if item.commonKey == .commonKeyArtwork || item.identifier == .iTunesMetadataCoverArt
                || item.identifier == .id3MetadataAttachedPicture
            {
                continue
            }
            let identifier = item.identifier
            let rawKey =
                identifier?.rawValue ?? item.commonKey?.rawValue ?? String(describing: item.key ?? "tag" as NSString)
            let key = identifier.flatMap { identifiers[$0] } ?? rawKey
            if let text = try? await item.load(.stringValue), !text.isEmpty {
                // Mapped tags are kept only under their common name; see `TrackMetadata.compacted`.
                native.append(text, for: key)
            } else if key == "TRACKNUMBER" || key == "DISCNUMBER",
                let data = try? await item.load(.dataValue), data.count >= 6
            {
                let value = Int(data[data.startIndex + 2]) << 8 | Int(data[data.startIndex + 3])
                let total = Int(data[data.startIndex + 4]) << 8 | Int(data[data.startIndex + 5])
                if value > 0 { native.append(String(value), for: key) }
                if total > 0 { native.append(String(total), for: key == "TRACKNUMBER" ? "TRACKTOTAL" : "DISCTOTAL") }
            } else if let number = try? await item.load(.numberValue) {
                native.append(number.stringValue, for: key)
            }
        }
        if native.lyrics == nil, let lyrics = try? await asset.load(.lyrics) { native.append(lyrics, for: "LYRICS") }
        for (key, values) in native.tags where result.text(key) == nil {
            for value in values { result.append(value, for: key) }
        }
        return (result, artworkData)
    }
}
