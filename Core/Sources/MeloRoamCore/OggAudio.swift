import Foundation

/// Ogg is a container. Identify its first logical stream before trusting an extension.
public enum OggAudio {
    public enum Codec: String, Codable, Sendable {
        case opus, vorbis
        public var displayName: String { self == .vorbis ? "Ogg Vorbis" : "Ogg Opus" }
    }

    public static let extensions = ["opus", "ogg", "oga"]

    public static func codec(of url: URL, forExtension ext: String? = nil) throws -> Codec? {
        guard let codec = try headers(url, identificationOnly: true)?.codec else { return nil }
        if let ext, !extensions.contains(ext) || (ext == "opus" && codec != .opus) { return nil }
        return codec
    }

    private static func identify(_ packet: Data) -> Codec? {
        if packet.count >= 19, packet.starts(with: "OpusHead".utf8), packet[8] < 16, packet[9] > 0 {
            return .opus
        }
        // Vorbis I identification packet: version zero, nonzero channels/rate, ordered block sizes.
        guard packet.count == 30, packet.starts(with: "\u{1}vorbis".utf8),
            packet[7..<11].allSatisfy({ $0 == 0 }), packet[11] > 0,
            packet[12..<16].contains(where: { $0 != 0 }), packet[29] & 1 == 1
        else { return nil }
        let small = packet[28] & 15, large = packet[28] >> 4
        guard small >= 6, large <= 13, small <= large else { return nil }
        return .vorbis
    }

    public static func read(from url: URL) throws -> (metadata: TrackMetadata, artwork: Data?)? {
        guard let (codec, packet) = try headers(url, identificationOnly: false) else { return nil }
        let prefix = codec == .opus ? "OpusTags" : "\u{3}vorbis"
        guard packet.starts(with: prefix.utf8),
            var tags = FLACMetadata.comments(
                in: Data(packet.dropFirst(prefix.utf8.count)), requiresFramingBit: codec == .vorbis)
        else { return nil }
        var cover: Data?
        for encoded in tags.removeValue(forKey: "METADATA_BLOCK_PICTURE") ?? [] {
            guard let block = Data(base64Encoded: encoded), let image = FLACArtwork.picture(block) else { continue }
            if cover == nil || image.front { cover = image.data }
            if image.front { break }
        }
        // Older taggers used a base64 image instead of a FLAC picture block.
        let legacy = tags.removeValue(forKey: "COVERART")
        tags.removeValue(forKey: "COVERARTMIME")
        if cover == nil, let encoded = legacy?.first { cover = Data(base64Encoded: encoded) }
        var metadata = TrackMetadata(tags: tags)
        metadata.oggCodec = codec
        return (metadata, cover)
    }

    /// A packet may span multiple pages. Reject broken continuations and cap work on untrusted files.
    private static func headers(_ url: URL, identificationOnly: Bool) throws -> (codec: Codec, packet: Data)? {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var serial: Data?
        var packet = Data()
        var codec: Codec?
        for sequence in 0..<512 {
            guard let header = try file.read(upToCount: 27), header.count == 27,
                header.starts(with: "OggS".utf8), header[4] == 0,
                (header[5] & 1 != 0) == !packet.isEmpty,
                (header[5] & 2 != 0) == (sequence == 0),
                header[18..<22].reversed().reduce(0, { $0 << 8 | Int($1) }) == sequence
            else { return nil }
            let stream = header.subdata(in: 14..<18)
            if let serial, serial != stream { return nil }
            serial = stream
            let count = Int(header[26])
            guard count > 0, let sizes = try file.read(upToCount: count), sizes.count == count else { return nil }
            let length = sizes.reduce(0) { $0 + Int($1) }
            let payload = try file.read(upToCount: length) ?? Data()
            guard payload.count == length else { return nil }
            var offset = 0
            for size in sizes {
                let end = offset + Int(size)
                guard packet.count + Int(size) <= (codec == nil ? 512 : 16 * 1024 * 1024) else { return nil }
                packet.append(payload[offset..<end])
                offset = end
                if size == 255 { continue }
                if let codec { return (codec, packet) }
                guard let detected = identify(packet) else { return nil }
                if identificationOnly { return (detected, packet) }
                codec = detected
                packet.removeAll(keepingCapacity: true)
            }
        }
        return nil
    }
}
