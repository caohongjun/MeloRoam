import Foundation

/// Opus-only API for callers that need to distinguish it from other Ogg streams.
public enum OggOpus {
    public static let extensions = ["opus", "ogg"]

    public static func hasOpusHeader(_ url: URL) throws -> Bool {
        try OggAudio.codec(of: url) == .opus
    }

    public static func read(from url: URL) throws -> (metadata: TrackMetadata, artwork: Data?)? {
        guard let result = try OggAudio.read(from: url), result.metadata.oggCodec == .opus else { return nil }
        return result
    }
}
