import Foundation

public struct RecentlyPlayedEntry: Codable, Equatable, Identifiable, Sendable {
    public let trackID: String
    public var playedAt: Date

    public var id: String { trackID }

    public init(trackID: String, playedAt: Date = Date()) {
        self.trackID = trackID
        self.playedAt = playedAt
    }
}

public struct RecentlyPlayedHistory: Codable, Equatable, Sendable {
    public static let maxStoredEntries = 100

    public private(set) var entries: [RecentlyPlayedEntry]

    public init(entries: [RecentlyPlayedEntry] = []) {
        var seen = Set<String>()
        var normalized: [RecentlyPlayedEntry] = []
        for entry in entries.sorted(by: { $0.playedAt > $1.playedAt }) {
            guard seen.insert(entry.trackID).inserted else { continue }
            normalized.append(entry)
            if normalized.count == Self.maxStoredEntries { break }
        }
        self.entries = normalized
    }

    public mutating func recordPlay(trackID: String, at date: Date = Date()) {
        entries.removeAll { $0.trackID == trackID }
        entries.insert(RecentlyPlayedEntry(trackID: trackID, playedAt: date), at: 0)
        if entries.count > Self.maxStoredEntries {
            entries.removeLast(entries.count - Self.maxStoredEntries)
        }
    }

    @discardableResult
    public mutating func removeTracks(_ trackIDs: Set<String>) -> Bool {
        guard !trackIDs.isEmpty else { return false }
        let before = entries.count
        entries.removeAll { trackIDs.contains($0.trackID) }
        return entries.count != before
    }

    public mutating func replaceTrack(_ oldID: String, with newID: String) -> Bool {
        guard oldID != newID, let index = entries.firstIndex(where: { $0.trackID == oldID }) else {
            return false
        }
        let date = entries[index].playedAt
        entries.remove(at: index)
        if let existingIndex = entries.firstIndex(where: { $0.trackID == newID }) {
            if date > entries[existingIndex].playedAt {
                entries[existingIndex].playedAt = date
            }
        } else {
            entries.append(RecentlyPlayedEntry(trackID: newID, playedAt: date))
        }
        entries.sort { $0.playedAt > $1.playedAt }
        return true
    }

    public func resolvedTrackIDs(existingTrackIDs: Set<String>, limit: Int = 8) -> [String] {
        guard limit > 0 else { return [] }
        var result: [String] = []
        result.reserveCapacity(min(limit, entries.count))
        for entry in entries where existingTrackIDs.contains(entry.trackID) {
            result.append(entry.trackID)
            if result.count == limit { break }
        }
        return result
    }
}
