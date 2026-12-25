import Foundation

/// Store only IDs so edits to titles, covers and tags appear without reshuffling today's mix.
public struct DailyMix: Codable, Equatable, Sendable {
    public let day: Date
    public let songIDs: [String]

    public static func make(
        tracks: [LocalTrack], favorites: Set<String>, plays: PlayCounts, recent: RecentlyPlayedHistory,
        previous: DailyMix? = nil, now: Date = Date(), calendar: Calendar = .current
    ) -> DailyMix {
        let day = calendar.startOfDay(for: now)
        let target = min(30, tracks.count)
        var retained: [String] = []
        if let previous, previous.day == day {
            let available = Set(tracks.map(\.id))
            retained = previous.songIDs.filter(available.contains)
            if retained.count == target { return DailyMix(day: day, songIDs: retained) }
        }
        let cutoff = calendar.date(byAdding: .day, value: -30, to: day) ?? day
        let starts = Dictionary(recent.entries.map { ($0.trackID, $0.playedAt) }, uniquingKeysWith: max)
        var artists: [String: Int] = [:]
        var genres: [String: Int] = [:]
        let candidates = tracks.shuffled().map { track in
            let id = track.id
            let artist = track.song.artistName.searchableArtist.lowercased()
            let genre = track.genre?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let weight = min(plays[id], 20) + (favorites.contains(id) ? 5 : 0)
            if weight >= 2 {
                if !artist.isEmpty { artists[artist, default: 0] += weight }
                if !genre.isEmpty { genres[genre, default: 0] += weight }
            }
            let last = max(plays.lastPlayedAt(id) ?? .distantPast, starts[id] ?? .distantPast)
            return Candidate(id: id, artist: artist, genre: genre, weight: weight, last: last, added: track.added)
        }

        let lastMix = Set(previous?.songIDs ?? [])
        var used = Set(retained)
        var picks: [String] = []
        func take(_ pool: [Candidate], _ count: Int) {
            var remaining = min(count, target - used.count)
            // Rotate within each group, reusing yesterday's picks only when needed.
            for repeating in [false, true] {
                for candidate in pool {
                    guard remaining > 0 else { return }
                    if lastMix.contains(candidate.id) == repeating, used.insert(candidate.id).inserted {
                        picks.append(candidate.id)
                        remaining -= 1
                    }
                }
            }
        }

        // Reserve specific groups before artist/genre matches, which can overlap all of them.
        let familiar = candidates.filter { $0.weight >= 2 }.sorted { $0.weight > $1.weight }
        take(familiar, 12)
        let forgotten = candidates.filter { $0.last != .distantPast && $0.last < cutoff }
            .sorted { $0.last < $1.last }
        take(forgotten, 6)
        let new = candidates.filter { $0.last == .distantPast && plays[$0.id] == 0 }
            .sorted { $0.added > $1.added }
        take(new, 3)
        func affinity(_ item: Candidate) -> Int {
            (artists[item.artist] ?? 0) + (genres[item.genre] ?? 0)
        }
        let related = candidates.filter { $0.weight < 2 && affinity($0) > 0 }
            .sorted { affinity($0) > affinity($1) }
        take(related, 9)

        // With sparse history or a small library, fill every open slot without repeats.
        take(candidates, target)
        return DailyMix(day: day, songIDs: retained + picks.shuffled())
    }

    private struct Candidate {
        let id: String
        let artist: String
        let genre: String
        let weight: Int
        let last: Date
        let added: Date
    }
}
