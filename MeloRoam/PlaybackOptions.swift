import AVFoundation
import SwiftUI
import MeloRoamCore
import Accelerate

enum PlaybackStorage {
    private static let writes = DispatchQueue(label: "MeloRoam.playback-storage", qos: .utility)
    struct Position: Codable, Sendable {
        let songID: String
        let seconds: Double
        let session: ListeningSession
    }

    static func save<T: Encodable & Sendable>(_ value: T, to url: URL) {
        writes.async { write(value, to: url) }
    }
    static func saveQueue(_ queue: PlaybackQueue) {
        writes.async {
            if queue.current == nil {
                try? FileManager.default.removeItem(at: LibraryLocations.queue)
                try? FileManager.default.removeItem(at: LibraryLocations.position)
            } else {
                write(queue.snapshot, to: LibraryLocations.queue)
            }
        }
    }
    private static func write<T: Encodable>(_ value: T, to url: URL) {
        do { try JSONEncoder().encode(value).write(to: url, options: .atomic) } catch {
            NSLog("Failed to save playback state: %@", error.localizedDescription)
        }
    }
    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    enum ReadResult<Value> {
        case missing
        case corrupted
        case value(Value)
    }
    static func readResult<T: Decodable>(_ type: T.Type, from url: URL) -> ReadResult<T> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(type, from: data)
        else { return .corrupted }
        return .value(value)
    }
}

enum SleepSetting: Equatable {
    case off, endOfTrack, deadline(Date)
}

struct SleepMenu: View {
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @Environment(AppStore.self) private var store
    var body: some View {
        Menu {
            if case let .deadline(date) = interface.sleep {
                Text(date, style: .timer)
            }
            ForEach([5, 10, 15, 30, 45, 60, 90], id: \.self) { minutes in
                Button(L("\(minutes) min")) {
                    store.player.setSleep(.deadline(Date().addingTimeInterval(Double(minutes * 60))))
                }
            }
            Button("End of Track", systemImage: interface.sleep == .endOfTrack ? "checkmark" : "music.note") {
                store.player.setSleep(.endOfTrack)
            }
            if interface.sleep != .off {
                Button("Cancel Timer", systemImage: "xmark") { store.player.setSleep(.off) }
            }
        } label: {
            Label("Sleep Timer", systemImage: interface.sleep == .off ? "moon" : "moon.fill")
        }
    }
}

struct PlaybackOptions: View {
    @EnvironmentObject private var player: PlayerStore
    @Environment(\.appTheme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Track Transition").font(Theme.Typography.bodyMd)
            Picker("Track Transition", selection: $player.transition) {
                Text("Standard").tag(PlaybackTransition.standard)
                Text("Gapless").tag(PlaybackTransition.gapless)
                Text("Fade").tag(PlaybackTransition.fade)
            }.pickerStyle(.segmented)
            if player.transition == .fade {
                Text("Fade out and in for up to two seconds. Gapless playback is off.")
                    .font(.footnote).foregroundStyle(theme.secondary)
            }
            Toggle("Volume Leveling", isOn: $player.leveling)
            Text("Reduces loud tracks during playback. Original files stay unchanged.")
                .font(.footnote).foregroundStyle(theme.secondary)
        }
        .foregroundStyle(theme.onSurface)
        .padding()
        .tint(theme.accent)
    }
}

/// Estimate track RMS from evenly spaced windows, bounded independently of file length.
enum LevelAnalyzer {
    static func gain(for url: URL) -> Float {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192)
        else { return 1 }
        let size = AVAudioFramePosition(buffer.frameCapacity)
        var power = 0.0
        var samples = 0
        let windows = min(16, Int((file.length - 1) / size + 1))
        for i in 0..<windows {
            if Task.isCancelled { return 1 }
            file.framePosition = max(0, file.length - size) * Int64(i) / Int64(max(windows - 1, 1))
            do { try file.read(into: buffer) } catch { continue }
            guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { continue }
            for channel in 0..<Int(buffer.format.channelCount) {
                var sum: Float = 0
                vDSP_svesq(channels[channel], 1, &sum, vDSP_Length(buffer.frameLength))
                power += Double(sum)
                samples += Int(buffer.frameLength)
            }
        }
        return samples > 0 ? Loudness.gain(rms: sqrt(power / Double(samples))) : 1
    }
}

/// One render timeline avoids re-priming the output device at every album track boundary.
@MainActor
struct GaplessSequence {
    struct Clip {
        let id: String
        let url: URL
        let range: CMTimeRange
        let vorbisPlayback: VorbisPlayback?
    }
    let asset: AVComposition
    let clips: [Clip]
    var index = 0
    var current: Clip { clips[index] }
    var next: Clip? { clips.indices.contains(index + 1) ? clips[index + 1] : nil }

    /// Bound startup work even if the queue represents the entire library. Never trigger a
    /// download to preload an adjacent song. Fall back to normal loading at an unavailable file.
    static func prepare(first: Song, url: URL, upcoming: ArraySlice<Song>, library: LocalMusicLibrary) async -> Self? {
        let mix = AVMutableComposition()
        guard let lane = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { return nil }
        var clips: [Clip] = []
        var start = CMTime.zero
        for song in [first] + upcoming.prefix(63) {
            guard !Task.isCancelled else { return nil }
            let source: URL
            var decoded: VorbisPlayback?
            if clips.isEmpty {
                source = url
            } else {
                guard let track = library.track(song.id), let file = library.url(for: track) else { break }
                if track.folderID != nil {
                    guard library.allowsLinkedFolderAccess,
                        let values = try? file.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
                        values.ubiquitousItemDownloadingStatus == nil
                            || values.ubiquitousItemDownloadingStatus == .current
                    else { break }
                }
                if track.metadata?.oggCodec == .vorbis {
                    // Never render an entire album to disk while starting the first track.
                    guard clips.count == 1, let next = try? await VorbisPlayback.prepare(file) else { break }
                    decoded = next
                    source = next.url
                } else {
                    source = file
                }
            }
            do {
                let audio = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
                guard let track = try await audio.loadTracks(withMediaType: .audio).first else { break }
                let range = try await track.load(.timeRange)
                guard range.duration.isNumeric, range.duration.seconds > 0 else { break }
                try lane.insertTimeRange(range, of: track, at: start)
                clips.append(
                    Clip(id: song.id, url: source, range: CMTimeRange(start: start, duration: range.duration),
                         vorbisPlayback: decoded))
                start = CMTimeAdd(start, range.duration)
            } catch { break }
        }
        guard clips.count > 1 else { return nil }
        return Self(asset: mix, clips: clips)
    }
}
