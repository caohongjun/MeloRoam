import AVFAudio
import CVorbis
import Foundation

/// File-backed decoding keeps the same AVPlayer, audio tap, seek and volume analysis paths as native files.
/// A temporary PCM file lives only as long as the playback session that owns it.
public final class VorbisPlayback: Sendable {
    public let url: URL

    // Remove abandoned files left by a terminated app on the next launch.
    private static let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(
        "MeloRoam-Vorbis", isDirectory: true)

    public static func removeAbandonedFiles() {
        let files = FileManager.default
        guard let entries = try? files.contentsOfDirectory(at: scratch, includingPropertiesForKeys: nil) else { return }
        for entry in entries
        where entry.pathExtension == "caf"
            && UUID(uuidString: entry.deletingPathExtension().lastPathComponent) != nil
        {
            try? files.removeItem(at: entry)
        }
    }

    private init(url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at: url) }

    /// Check the setup headers and actual audio during import without rendering the entire song.
    public static func inspect(_ source: URL) throws -> (metadata: TrackMetadata, artwork: Data?) {
        guard var result = try OggAudio.read(from: source), result.metadata.oggCodec == .vorbis else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let decoder = try Decoder(source)
        guard decoder.read() > 0 else { throw CocoaError(.fileReadCorruptFile) }
        result.metadata.channels = decoder.channels
        result.metadata.sampleRate = decoder.rate
        result.metadata.duration = Double(decoder.frames) / Double(decoder.rate)
        result.metadata.fileSize = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init)
        return result
    }

    public static func prepare(_ source: URL) async throws -> VorbisPlayback {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let decoder = try Decoder(source)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let file = VorbisPlayback(url: scratch.appendingPathComponent(UUID().uuidString + ".caf"))
            try decoder.write(to: file.url)
            return file
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    /// Each handle and its PCM buffer are confined to one synchronous decoding pass.
    private final class Decoder {
        let channels: Int
        let rate: Int
        let frames: Int64
        private let handle: OpaquePointer
        private let buffer: AVAudioPCMBuffer

        init(_ source: URL) throws {
            var channels: Int32 = 0, rate: UInt32 = 0, frames: Int64 = 0
            // The decoder addresses compressed files with unsigned 32-bit offsets.
            guard let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                size <= Int(UInt32.max)
            else { throw CocoaError(.fileReadTooLarge) }
            guard
                let handle = source.withUnsafeFileSystemRepresentation({
                    mr_vorbis_open($0, &channels, &rate, &frames)
                })
            else { throw CocoaError(.fileReadCorruptFile) }
            // stb_vorbis can downmix up to 5.1 to stereo. Keep mono sources mono.
            guard (1...6).contains(channels), (8000...384000).contains(rate), frames > 0,
                let format = AVAudioFormat(
                    commonFormat: .pcmFormatInt16, sampleRate: Double(rate),
                    channels: UInt32(min(channels, 2)), interleaved: true),
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384), buffer.int16ChannelData != nil
            else {
                mr_vorbis_close(handle)
                throw CocoaError(.fileReadCorruptFile)
            }
            self.handle = handle
            self.channels = Int(channels)
            self.rate = Int(rate)
            self.frames = frames
            self.buffer = buffer
        }

        deinit { mr_vorbis_close(handle) }

        func read() -> Int64 {
            let count = Int32(buffer.format.channelCount)
            let n = mr_vorbis_read(handle, count, buffer.int16ChannelData![0], Int32(buffer.frameCapacity) * count)
            buffer.frameLength = AVAudioFrameCount(max(0, n))
            return Int64(buffer.frameLength)
        }

        func write(to url: URL) throws {
            let output = try AVAudioFile(
                forWriting: url, settings: buffer.format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            var written: Int64 = 0
            while written < frames {
                try Task.checkCancellation()
                let n = read()
                guard n > 0 else { throw CocoaError(.fileReadCorruptFile) }
                buffer.frameLength = AVAudioFrameCount(min(n, frames - written))
                try output.write(from: buffer)
                written += Int64(buffer.frameLength)
            }
        }
    }
}
