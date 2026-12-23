import Foundation

public enum RepeatMode: String, CaseIterable, Codable, Sendable { case off, all, one }

public enum PlaybackSource: Codable, Equatable, Hashable, Sendable {
    case playlist(String)
    case allSongs
    case album(String)
    case artist(String)
    case folder(String)  // Play All and Shuffle include descendants.
    case directFolder(String)
}

public struct PlaybackQueue: Sendable {
    public private(set) var songs: [Song] = []
    public private(set) var index: Int = 0
    /// In order, cycling back to the first song after the last, as the play-mode button shows.
    public var repeatMode: RepeatMode = .all
    public private(set) var shuffled = false
    public var source: PlaybackSource?
    private var original: [Song] = []
    /// Track explicit requests by occurrence, since an ID may also appear in the source.
    /// Stepping back must not turn a regular song into a Play Next request.
    private var playNext = IndexSet()
    private var originalPlayNext = IndexSet()
    public var current: Song? { songs.indices.contains(index) ? songs[index] : nil }
    public init() {}
    public mutating func replace(
        _ songs: [Song], startingAt index: Int = 0, shuffle: Bool = false, source: PlaybackSource? = nil
    ) {
        playNext = []
        originalPlayNext = []
        self.source = songs.isEmpty ? nil : source
        original = songs
        self.songs = songs
        self.index = max(0, min(index, songs.count - 1))
        shuffled = shuffle
        if shuffle && repeatMode == .one { repeatMode = .all }
        if shuffle, let current {
            self.songs = [current] + songs.enumerated().filter { $0.offset != self.index }.map(\.element).shuffled()
            self.index = 0
        }
    }
    /// Synchronizes the queue with an updated source list (such as an edited playlist) without
    /// interrupting the currently playing song. Returns whether the queue changed.
    @discardableResult
    public mutating func sync(with updated: [Song]) -> Bool {
        guard let playing = current else { return false }
        let updatedByID = updated.reduce(into: [String: Song]()) { $0[$1.id] = $1 }
        guard let position = updated.firstIndex(where: { $0.id == playing.id }) else { return false }
        let pinned = playNext.map { updatedByID[songs[$0].id] ?? songs[$0] }
        var ordered = updated
        // If the listener has stepped back, leave the requests after their original anchor.
        var insertion = position + 1
        if let first = playNext.first, first > index + 1, !shuffled {
            let anchor = songs[first - 1].id
            if let offset = updated[insertion...].firstIndex(where: { $0.id == anchor }) {
                insertion = offset + 1
            }
        }
        ordered.insert(contentsOf: pinned, at: insertion)
        if original == ordered { return false }
        originalPlayNext = IndexSet(integersIn: insertion..<(insertion + pinned.count))

        if shuffled {
            var seen = Set<String>()
            let prefix = songs[...index].reversed().compactMap { song -> Song? in
                guard seen.insert(song.id).inserted else { return nil }
                return updatedByID[song.id]
            }.reversed()
            let remaining = upcoming.indices.compactMap { offset -> Song? in
                let song = songs[offset]
                guard !playNext.contains(offset), seen.insert(song.id).inserted else { return nil }
                return updatedByID[song.id]
            }
            let added = updated.filter { !seen.contains($0.id) }
            let tail = added.isEmpty ? remaining : (remaining + added).shuffled()
            songs = Array(prefix) + pinned + tail
            index = prefix.count - 1
            playNext = IndexSet(integersIn: prefix.count..<(prefix.count + pinned.count))
        } else {
            songs = ordered
            index = position
            playNext = originalPlayNext
        }
        original = ordered
        return true
    }
    public mutating func refreshMetadata(_ updated: [Song]) {
        let byID = updated.reduce(into: [String: Song]()) { $0[$1.id] = $1 }
        songs = songs.map { byID[$0.id] ?? $0 }
        original = original.map { byID[$0.id] ?? $0 }
    }
    public mutating func advance(automatic: Bool = false) -> Bool {
        guard !songs.isEmpty else { return false }
        if automatic && repeatMode == .one { return true }
        if index + 1 < songs.count {
            select(index + 1)
            return true
        }
        if repeatMode != .off {
            index = 0
            return true
        }
        return false
    }
    /// Steps back one song, wrapping to the last when repeat is enabled. Returns whether the song changed.
    @discardableResult
    public mutating func previous() -> Bool {
        if index > 0 {
            index -= 1
            return true
        }
        guard repeatMode != .off, songs.count > 1 else { return false }
        select(songs.count - 1)
        return true
    }
    public mutating func select(_ index: Int) {
        guard songs.indices.contains(index) else { return }
        while let next = playNext.first, next <= index {
            playNext.remove(next)
            if let first = originalPlayNext.first { originalPlayNext.remove(first) }
        }
        self.index = index
    }
    /// The songs after the current one.
    public var upcoming: ArraySlice<Song> { songs.isEmpty ? [] : songs[(index + 1)...] }
    public mutating func append(_ song: Song, next: Bool) { append([song], next: next) }
    /// Adds songs after the current one (`next`) or at the end, in the given order.
    public mutating func append(_ added: [Song], next: Bool) {
        guard !added.isEmpty else { return }
        let playing = current
        func insertNext(in list: inout [Song], pending: inout IndexSet, after offset: Int) {
            list.insert(contentsOf: added, at: offset + 1)
            pending.shift(startingAt: offset + 1, by: added.count)
            pending.insert(integersIn: (offset + 1)...(offset + added.count))
        }
        if next, let playing {
            insertNext(in: &songs, pending: &playNext, after: index)
            if shuffled {
                let position = original.indices.first {
                    !originalPlayNext.contains($0) && original[$0].id == playing.id
                }
                insertNext(in: &original, pending: &originalPlayNext, after: position ?? index)
            }
        } else {
            songs.append(contentsOf: added)
            if shuffled { original.append(contentsOf: added) }
        }
        if !shuffled {
            original = songs
            originalPlayNext = playNext
        }
    }

    private static func removePositions(_ offsets: IndexSet, from pending: inout IndexSet) {
        guard !pending.isEmpty else { return }
        pending = IndexSet(
            pending.compactMap { offset in
                offsets.contains(offset) ? nil : offset - offsets.count(in: 0..<offset)
            })
    }

    /// Removes songs after the current one; `offsets` are positions in `songs`. Earlier songs and the
    /// current one stay, and the unshuffled order loses the same songs.
    public mutating func removeUpcoming(at offsets: IndexSet) {
        let valid = offsets.filter { $0 > index && songs.indices.contains($0) }
        guard !valid.isEmpty else { return }
        let removed = IndexSet(valid)
        // Removing source tracks customizes the queue. A later sort must not refill it.
        // Cancelling only explicit Play Next requests keeps the source live.
        if !removed.isSubset(of: playNext) { source = nil }
        if shuffled {
            // Remove the exact requested occurrences before matching ordinary source songs.
            var originalOffsets = IndexSet()
            for (offset, stored) in zip(playNext, originalPlayNext) where removed.contains(offset) {
                originalOffsets.insert(stored)
            }
            var counts: [String: Int] = [:]
            for offset in removed.subtracting(playNext) { counts[songs[offset].id, default: 0] += 1 }
            let playing = original.indices.first { !originalPlayNext.contains($0) && original[$0].id == current?.id }
            for offset in original.indices where offset != playing && !originalPlayNext.contains(offset) {
                let id = original[offset].id
                guard let count = counts[id], count > 0 else { continue }
                counts[id] = count - 1
                originalOffsets.insert(offset)
            }
            Self.removePositions(originalOffsets, from: &originalPlayNext)
            for offset in originalOffsets.reversed() { original.remove(at: offset) }
        }
        Self.removePositions(removed, from: &playNext)
        for offset in removed.reversed() { songs.remove(at: offset) }
        if !shuffled {
            original = songs
            originalPlayNext = playNext
        }
    }
    public mutating func clearUpcoming() {
        guard songs.indices.contains(index) else { return }
        removeUpcoming(at: IndexSet((index + 1)..<songs.count))
    }
    public enum Removal: Equatable, Sendable {
        /// The current song is unaffected.
        case unchanged
        /// The current song was swapped for its replacement (for example a kept duplicate copy).
        case replaced
        /// The current song was removed and the following song is now current.
        case advanced
        /// Nothing is left to play after the current song.
        case ended
    }

    /// Removes songs, or swaps in their replacements, keeping the current position in the queue.
    /// When the current song is removed, the next remaining song becomes current, wrapping with repeat-all.
    public mutating func remove(_ ids: Set<String>, replacements: [String: Song] = [:]) -> Removal {
        guard let playing = current else { return .unchanged }
        func survives(_ song: Song) -> Bool { replacements[song.id] != nil || !ids.contains(song.id) }
        func filtered(_ list: [Song]) -> [Song] {
            list.compactMap { song in replacements[song.id] ?? (ids.contains(song.id) ? nil : song) }
        }
        // Songs before the current one that remain; this is the current song's new position.
        let before = songs[..<index].filter(survives).count
        if !playNext.isEmpty {
            Self.removePositions(IndexSet(songs.indices.filter { !survives(songs[$0]) }), from: &playNext)
            Self.removePositions(IndexSet(original.indices.filter { !survives(original[$0]) }), from: &originalPlayNext)
        }
        songs = filtered(songs)
        original = filtered(original)
        if let replacement = replacements[playing.id] {
            index = before
            return replacement.id == playing.id ? .unchanged : .replaced
        }
        if !ids.contains(playing.id) {
            index = before
            return .unchanged
        }
        if before < songs.count {
            select(before)
            return .advanced
        }
        if repeatMode == .all, !songs.isEmpty {
            index = 0
            return .advanced
        }
        index = max(0, songs.count - 1)
        return .ended
    }

    public mutating func toggleShuffle() {
        guard let current else { return }
        if shuffled {
            songs = original
            playNext = originalPlayNext
            index = songs.indices.first { !playNext.contains($0) && songs[$0].id == current.id } ?? 0
            select(index)
        } else {
            if repeatMode == .one { repeatMode = .all }
            let pinned = playNext.map { songs[$0] }
            let rest = songs.indices.filter { $0 != index && !playNext.contains($0) }.map { songs[$0] }
            songs = [current] + pinned + rest.shuffled()
            playNext = IndexSet(integersIn: 1..<(1 + pinned.count))
            index = 0
        }
        shuffled.toggle()
    }
}

extension PlaybackQueue {
    /// A manual move turns the tail into an explicit order. Track occurrences by position.
    public mutating func moveUpcoming(from: Int, to: Int) {
        guard from != to, upcoming.indices.contains(from), upcoming.indices.contains(to) else { return }
        let song = songs.remove(at: from)
        songs.insert(song, at: to)
        source = nil
        playNext = []
        originalPlayNext = []
        if !shuffled { original = songs }
    }

    public var automaticNext: Song? {
        if repeatMode == .one { return current }
        return upcoming.first ?? (repeatMode == .all ? songs.first : nil)
    }

    public struct Snapshot: Codable, Sendable {
        let ids: [String]
        let original: [String]?
        let pending: IndexSet
        let originalPending: IndexSet
        let index: Int
        let mode: RepeatMode
        let source: PlaybackSource?
        public var currentID: String? { ids.indices.contains(index) ? ids[index] : nil }

        public enum ReadResult {
            case missing, unreadable, corrupted
            case value(Snapshot)
        }

        public static func read(from url: URL) -> ReadResult {
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
                return .missing
            } catch {
                return .unreadable
            }
            guard let saved = try? JSONDecoder().decode(Self.self, from: data) else { return .corrupted }
            return .value(saved)
        }

        public func resolve(in songs: [String: Song]) -> PlaybackQueue? {
            guard let currentID, songs[currentID] != nil else { return nil }
            func resolveList(_ list: [String], _ requests: IndexSet) -> ([Song], IndexSet) {
                var result: [Song] = []
                var offsets = IndexSet()
                for (i, id) in list.enumerated() {
                    guard let song = songs[id] else { continue }
                    if requests.contains(i) { offsets.insert(result.count) }
                    result.append(song)
                }
                return (result, offsets)
            }
            var queue = PlaybackQueue()
            (queue.songs, queue.playNext) = resolveList(ids, pending)
            queue.index = ids[..<index].reduce(0) { $0 + (songs[$1] == nil ? 0 : 1) }
            queue.source = source
            queue.repeatMode = mode
            if let original {
                (queue.original, queue.originalPlayNext) = resolveList(original, originalPending)
                guard queue.original.count == queue.songs.count,
                    queue.originalPlayNext.count == queue.playNext.count
                else { return nil }
                queue.shuffled = true
                if queue.repeatMode == .one { queue.repeatMode = .all }
            } else {
                queue.original = queue.songs
                queue.originalPlayNext = queue.playNext
            }
            return queue
        }
    }

    public var snapshot: Snapshot {
        Snapshot(
            ids: songs.map(\.id), original: shuffled ? original.map(\.id) : nil,
            pending: playNext, originalPending: originalPlayNext, index: index, mode: repeatMode, source: source)
    }
}
