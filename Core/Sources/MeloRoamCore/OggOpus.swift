import Foundation

/// Reads the two Ogg Opus headers (RFC 7845). Audio decoding stays in AVFoundation.
public enum OggOpus {
    public static let extensions = ["opus", "ogg"]

    public static func hasOpusHeader(_ url: URL) throws -> Bool {
        try headers(url, identificationOnly: true) != nil
    }

    public static func read(from url: URL) throws -> (metadata: TrackMetadata, artwork: Data?)? {
        guard let packet = try headers(url, identificationOnly: false),
              packet.starts(with: "OpusTags".utf8),
              var tags = FLACMetadata.comments(in: Data(packet.dropFirst(8))) else { return nil }
        var cover: Data?
        for encoded in tags.removeValue(forKey: "METADATA_BLOCK_PICTURE") ?? [] {
            guard let block = Data(base64Encoded: encoded), let image = FLACArtwork.picture(block) else { continue }
            if cover == nil || image.front { cover = image.data }
            if image.front { break }
        }
        return (TrackMetadata(tags: tags), cover)
    }

    /// A packet may span multiple pages. Reject broken continuations and cap work on untrusted files.
    private static func headers(_ url: URL, identificationOnly: Bool) throws -> Data? {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var serial: Data?
        var packet = Data()
        var identified = false
        for sequence in 0..<512 {
            guard let header = try file.read(upToCount: 27), header.count == 27,
                  header.starts(with: "OggS".utf8), header[4] == 0,
                  (header[5] & 1 != 0) == !packet.isEmpty,
                  (header[5] & 2 != 0) == (sequence == 0),
                  header[18..<22].reversed().reduce(0, { $0 << 8 | Int($1) }) == sequence else { return nil }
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
                guard packet.count + Int(size) <= (identified ? 16 * 1024 * 1024 : 512) else { return nil }
                packet.append(payload[offset..<end])
                offset = end
                if size == 255 { continue }
                if identified { return packet }
                guard packet.count >= 19, packet.starts(with: "OpusHead".utf8),
                      packet[8] < 16, packet[9] > 0 else { return nil }
                if identificationOnly { return packet }
                identified = true
                packet.removeAll(keepingCapacity: true)
            }
        }
        return nil
    }
}
