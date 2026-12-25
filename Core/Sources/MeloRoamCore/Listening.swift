import Foundation

public struct ListeningSession: Codable, Sendable {
    public private(set) var heard: Double = 0
    public private(set) var counted = false
    public init() {}

    /// Call with rendered time only. Seeking and waiting for data earn no credit.
    public mutating func listen(seconds: Double, duration: Double) -> Bool {
        guard !counted, seconds.isFinite, seconds > 0 else { return false }
        heard += seconds
        guard heard >= (duration > 0 ? min(30, duration / 2) : 30) else { return false }
        counted = true
        return true
    }
}

public struct PlayCounts: Codable, Sendable {
    private var counts: [String: Int] = [:]
    // Optional so pre-2.2 play counts still decode without inventing listening dates.
    private var lastPlayed: [String: Date]?
    public func lastPlayedAt(_ id: String) -> Date? { lastPlayed?[id] }
    public init() {}
    public subscript(_ id: String) -> Int { counts[id] ?? 0 }
    public mutating func record(_ id: String, at date: Date = Date()) {
        counts[id, default: 0] += 1
        if lastPlayed == nil { lastPlayed = [:] }
        lastPlayed?[id] = date
    }
    public mutating func remove(_ id: String, replacingWith kept: String? = nil) {
        guard let plays = counts.removeValue(forKey: id) else { return }
        let date = lastPlayed?.removeValue(forKey: id)
        if let kept {
            counts[kept, default: 0] += plays
            if let date, date > (lastPlayed?[kept] ?? .distantPast) { lastPlayed?[kept] = date }
        }
    }
    public func ranked(in library: [String: Song]) -> [Song] {
        counts.keys.compactMap { library[$0] }.sorted {
            self[$0.id] == self[$1.id] ? $0.id < $1.id : self[$0.id] > self[$1.id]
        }
    }
}

public enum PlaybackTransition: String, CaseIterable, Sendable {
    case standard, gapless, fade
    public static func rampDuration(_ duration: Double) -> Double {
        duration.isFinite && duration > 0 ? min(2, duration / 4) : 0
    }
}

public enum Loudness {
    /// Attenuation only. Target -20 dBFS RMS and leave already quiet files alone.
    public static func gain(rms: Double) -> Float {
        guard rms.isFinite, rms > 0.1 else { return 1 }
        return Float(0.1 / rms)
    }
}

extension PlaylistEntry {
    public func matches(_ term: String) -> Bool {
        term.isEmpty || song.matchesSearch(term)
    }
}

extension PlaylistCollection {
    @discardableResult
    public mutating func removeSongs(_ ids: Set<String>, from playlistID: String) -> Int {
        guard let list = playlist(playlistID) else { return 0 }
        let positions = IndexSet(list.songIDs.indices.filter { ids.contains(list.songIDs[$0]) })
        guard !positions.isEmpty else { return 0 }
        remove(at: positions, from: playlistID)
        return positions.count
    }
}
