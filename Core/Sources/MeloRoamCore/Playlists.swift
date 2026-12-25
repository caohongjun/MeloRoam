import Foundation

public struct Playlist: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public fileprivate(set) var name: String
    /// Library song IDs in play order, without duplicates.
    public fileprivate(set) var songIDs: [String]
    /// Remains false when a previously populated playlist is emptied.
    public fileprivate(set) var awaitingFirstSong: Bool
    public let created: Date
    public fileprivate(set) var modified: Date
    /// Saved custom cover filename inside the artwork directory, or nil for the default song mosaic.
    public fileprivate(set) var artworkFilename: String?

    public init(
        id: String = UUID().uuidString, name: String, songIDs: [String] = [], created: Date = Date(),
        modified: Date? = nil, artworkFilename: String? = nil
    ) {
        self.id = id
        self.name = PlaylistCollection.cleanName(name)
        self.songIDs = PlaylistCollection.deduplicated(songIDs)
        self.awaitingFirstSong = self.songIDs.isEmpty
        self.created = created
        self.modified = modified ?? created
        self.artworkFilename = artworkFilename
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        let rawSongIDs = try container.decode([String].self, forKey: .songIDs)
        songIDs = PlaylistCollection.deduplicated(rawSongIDs)
        let awaiting = try container.decodeIfPresent(Bool.self, forKey: .awaitingFirstSong)
        awaitingFirstSong = songIDs.isEmpty && (awaiting ?? true)
        created = try container.decode(Date.self, forKey: .created)
        modified = try container.decode(Date.self, forKey: .modified)
        artworkFilename = try container.decodeIfPresent(String.self, forKey: .artworkFilename)
    }
}

public struct PlaylistEntry: Hashable, Sendable {
    /// Index in the playlist's `songIDs`.
    public let position: Int
    public let song: Song
}

public struct PlaylistCollection: Codable, Sendable {
    public static let defaultName = "New Playlist"
    // Custom playlists use UUIDs. A user-created playlist named Favorites stays independent.
    public static let favoritesID = "meloroam.favorites"
    public var favorites: Playlist? { playlist(Self.favoritesID) }
    public var customPlaylists: [Playlist] { playlists.filter { $0.id != Self.favoritesID } }

    public mutating func setFavorite(_ value: Bool, songIDs: [String], now: Date = Date()) {
        guard !songIDs.isEmpty else { return }
        if value {
            if favorites == nil {
                playlists.append(Playlist(id: Self.favoritesID, name: "Favorites", created: now))
            }
            add(songIDs, to: Self.favoritesID, now: now)
        } else {
            let removed = Set(songIDs)
            update(Self.favoritesID, now: now) { $0.songIDs.removeAll(where: removed.contains) }
        }
    }
    public private(set) var playlists: [Playlist]

    public init(playlists: [Playlist] = []) { self.playlists = playlists }

    public func playlist(_ id: String) -> Playlist? { playlists.first { $0.id == id } }

    @discardableResult
    public mutating func create(name: String, songIDs: [String] = [], now: Date = Date()) -> Playlist {
        let playlist = Playlist(name: name, songIDs: songIDs, created: now)
        playlists.append(playlist)
        return playlist
    }

    public mutating func rename(_ id: String, to name: String, now: Date = Date()) {
        update(id, now: now) { $0.name = Self.cleanName(name) }
    }

    public mutating func setArtwork(_ filename: String?, for id: String, now: Date = Date()) {
        update(id, now: now) { $0.artworkFilename = filename }
    }

    public mutating func delete(_ id: String) { playlists.removeAll { $0.id == id } }

    /// Inserts only new songs at the top, preserving the order of the incoming batch.
    public mutating func add(_ songIDs: [String], to id: String, now: Date = Date()) {
        guard !songIDs.isEmpty,
            let index = playlists.firstIndex(where: { $0.id == id })
        else { return }
        let uniqueNew = Self.deduplicated(songIDs, excluding: Set(playlists[index].songIDs))
        guard !uniqueNew.isEmpty else { return }
        playlists[index].songIDs.insert(contentsOf: uniqueNew, at: 0)
        playlists[index].awaitingFirstSong = false
        playlists[index].modified = now
    }

    /// Retain only the removed entry and its neighbors, not an old copy of the playlist.
    public struct RemovedSong: Sendable {
        public let playlistID: String
        public let songID: String
        fileprivate let position: Int
        fileprivate let previous: String?
        fileprivate let next: String?
    }

    public mutating func removeSong(_ songID: String, from id: String, now: Date = Date()) -> RemovedSong? {
        guard let ids = playlist(id)?.songIDs, let position = ids.firstIndex(of: songID) else { return nil }
        let removed = RemovedSong(
            playlistID: id, songID: songID, position: position,
            previous: position > 0 ? ids[position - 1] : nil,
            next: position + 1 < ids.count ? ids[position + 1] : nil)
        remove(at: [position], from: id, now: now)
        return removed
    }

    public mutating func restore(_ removed: RemovedSong, now: Date = Date()) {
        guard let ids = playlist(removed.playlistID)?.songIDs, !ids.contains(removed.songID) else { return }
        let before = removed.next.flatMap { ids.firstIndex(of: $0) }
        let after = removed.previous.flatMap { ids.firstIndex(of: $0) }.map { $0 + 1 }
        let position = before ?? after ?? min(removed.position, ids.count)
        update(removed.playlistID, now: now) { $0.songIDs.insert(removed.songID, at: position) }
    }

    /// Removes the entries at `offsets` (positions in the playlist, not song IDs).
    public mutating func remove(at offsets: IndexSet, from id: String, now: Date = Date()) {
        update(id, now: now) { playlist in
            for offset in offsets.sorted(by: >) where playlist.songIDs.indices.contains(offset) {
                playlist.songIDs.remove(at: offset)
            }
        }
    }

    /// Moves entries with the same meaning as SwiftUI's `onMove`: `destination` is an index in the
    /// list before the move.
    public mutating func move(from offsets: IndexSet, to destination: Int, in id: String, now: Date = Date()) {
        update(id, now: now) { playlist in
            let valid = offsets.filter { playlist.songIDs.indices.contains($0) }
            guard !valid.isEmpty else { return }
            let moving = valid.map { playlist.songIDs[$0] }
            let target = min(max(0, destination), playlist.songIDs.count)
            let shift = valid.filter { $0 < target }.count
            for offset in valid.sorted(by: >) { playlist.songIDs.remove(at: offset) }
            playlist.songIDs.insert(contentsOf: moving, at: target - shift)
        }
    }

    /// Drops songs that left the library. Returns whether anything changed.
    @discardableResult
    public mutating func removeSongs(_ ids: Set<String>, now: Date = Date()) -> Bool {
        guard !ids.isEmpty else { return false }
        var changed = false
        for index in playlists.indices where playlists[index].songIDs.contains(where: ids.contains) {
            playlists[index].songIDs.removeAll(where: ids.contains)
            playlists[index].modified = now
            changed = true
        }
        return changed
    }

    /// Points entries for a removed copy at the copy that was kept, removing any duplicates that
    /// would result when both copies were already in the playlist.
    @discardableResult
    public mutating func replaceSong(_ old: String, with new: String, now: Date = Date()) -> Bool {
        guard old != new else { return false }
        var changed = false
        for index in playlists.indices where playlists[index].songIDs.contains(old) {
            let replaced = playlists[index].songIDs.map { $0 == old ? new : $0 }
            playlists[index].songIDs = Self.deduplicated(replaced)
            playlists[index].modified = now
            changed = true
        }
        return changed
    }

    /// The newest playlist appears first, just as it does in the Playlists tab.
    public var namesBySong: [String: [String]] {
        var names: [String: [String]] = [:]
        for playlist in playlists.reversed() {
            for id in playlist.songIDs { names[id, default: []].append(playlist.name) }
        }
        return names
    }

    /// The playlist's songs that are still in the library, in playlist order, with each entry's
    /// position in `songIDs` so edits made on the visible list apply to the right stored entry.
    public static func entries(in playlist: Playlist, library: LocalLibraryIndex) -> [PlaylistEntry] {
        entries(
            in: playlist, songs: Dictionary(library.tracks.map { ($0.id, $0.song) }, uniquingKeysWith: { a, _ in a }))
    }

    /// Same as `entries(in:library:)` with a prebuilt ID lookup, for resolving many playlists.
    public static func entries(in playlist: Playlist, songs byID: [String: Song]) -> [PlaylistEntry] {
        playlist.songIDs.enumerated().compactMap { position, id in
            byID[id].map { PlaylistEntry(position: position, song: $0) }
        }
    }

    public static func songs(in playlist: Playlist, library: LocalLibraryIndex) -> [Song] {
        entries(in: playlist, library: library).map(\.song)
    }

    /// Converts a move on the visible entries into a move on the stored list.
    public static func storedMove(
        from offsets: IndexSet, to destination: Int, entries: [PlaylistEntry], storedCount: Int
    ) -> (offsets: IndexSet, destination: Int) {
        let stored = IndexSet(offsets.compactMap { entries.indices.contains($0) ? entries[$0].position : nil })
        let target = entries.indices.contains(destination) ? entries[destination].position : storedCount
        return (stored, target)
    }

    static func cleanName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultName : trimmed
    }

    static func deduplicated(_ ids: [String], excluding existing: Set<String> = []) -> [String] {
        var seen = existing
        var result: [String] = []
        result.reserveCapacity(ids.count)
        for id in ids where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    private mutating func update(_ id: String, now: Date, _ change: (inout Playlist) -> Void) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        change(&playlists[index])
        playlists[index].modified = now
    }
}

/// Reuse membership sets for every row in the filter, keeping tap order for insertion.
public struct PlaylistPickerResults {
    public let songs: [Song]
    public let existing: Set<String>
    public let selectableIDs: [String]
    public let selected: Set<String>
    public let allSelected: Bool

    public init(songs: [Song], query: String, existingIDs: [String], selection: [String]) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = term.isEmpty ? songs : songs.filter { $0.matchesSearch(term) }
        let existing = Set(existingIDs)
        let selected = Set(selection)
        let selectable = matches.compactMap { existing.contains($0.id) ? nil : $0.id }
        self.songs = matches
        self.existing = existing
        self.selected = selected
        selectableIDs = selectable
        allSelected = !selectable.isEmpty && selectable.allSatisfy(selected.contains)
    }

    public func toggleAll(in selection: inout [String]) {
        if allSelected {
            let removed = Set(selectableIDs)
            selection.removeAll(where: removed.contains)
        } else {
            selection.append(contentsOf: selectableIDs.filter { !selected.contains($0) })
        }
    }
}

/// Map a visible row back to the original playlist without copying or moving tracks on hover.
public struct PlaylistReorderPreview: Sendable {
    public let source: Int
    public var target: Int

    public init(source: Int) {
        self.source = source
        target = source
    }

    public func originalIndex(at row: Int) -> Int {
        if row == target { return source }
        if source <= row && row < target { return row + 1 }
        if target < row && row <= source { return row - 1 }
        return row
    }

    public var destination: Int? {
        guard source != target else { return nil }
        return target > source ? target + 1 : target
    }
}
