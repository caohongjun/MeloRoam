import Foundation

/// A logical directory shown on the Folders page. It is kept in the library index rather than on
/// disk, so importing copies never changes how audio files are stored.
public struct LibraryFolder: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String
    public let parentID: String?
    /// Stable identity of the root source: a picked directory, or a linked folder.
    public var sourceID: String?
    public let added: Date

    public init(
        id: String = UUID().uuidString, name: String, parentID: String? = nil, sourceID: String? = nil,
        added: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.sourceID = sourceID
        self.added = added
    }

    /// The ID used for the virtual Unsorted directory in playback sources.
    public static let unsortedID = "unsorted"
    public static func linkedSourceID(_ folderID: String) -> String { "linked:\(folderID)" }
}

public struct FolderMembership: Codable, Equatable, Hashable, Sendable {
    public let folderID: String
    public let trackID: String

    public init(folderID: String, trackID: String) {
        self.folderID = folderID
        self.trackID = trackID
    }
}

/// Where a song sits in a logical directory tree.
public struct FolderPlacement: Equatable, Sendable {
    public let sourceID: String
    public let rootName: String
    /// Directory names below the root, for example ["Rock", "Live"].
    public let directories: [String]

    public init(sourceID: String, rootName: String, directories: [String]) {
        self.sourceID = sourceID
        self.rootName = rootName
        self.directories = directories.filter { !$0.isEmpty }
    }

    public init(sourceID: String, rootName: String, relativePath: String) {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        self.init(sourceID: sourceID, rootName: rootName, directories: Array(parts.dropLast()))
    }

    public static func importedSourceID(for directory: URL) -> String {
        "import:\(directory.standardizedFileURL.resolvingSymlinksInPath().path)"
    }
}

/// Immutable folder lookups built alongside the library catalog. Only direct songs are
/// stored. A recursive playback list is materialized when a user selects an action.
public struct FolderCatalog: Sendable {
    public private(set) var roots: [LibraryFolder] = []
    private var folders: [String: LibraryFolder] = [:]
    private var children: [String: [LibraryFolder]] = [:]
    private var direct: [String: [Song]] = [:]
    private var counts: [String: Int] = [:]

    init() {}

    init(index: LocalLibraryIndex, titleSorted: [Song]) {
        roots = index.rootLibraryFolders
        folders = Dictionary(index.libraryFolders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for folder in index.libraryFolders {
            if let parent = folder.parentID { children[parent, default: []].append(folder) }
        }
        children = children.mapValues(LocalLibraryIndex.folderNameOrder)
        guard !index.folderMemberships.isEmpty else {
            direct[LibraryFolder.unsortedID] = titleSorted
            counts[LibraryFolder.unsortedID] = titleSorted.count
            return
        }

        let placements = Dictionary(grouping: index.folderMemberships, by: \.trackID)
        for song in titleSorted {
            // Count each ancestor once even when the same song appears in sibling directories.
            var counted = Set<String>()
            var placed = Set<String>()
            for entry in placements[song.id] ?? [] {
                guard let folder = folders[entry.folderID], placed.insert(folder.id).inserted else { continue }
                direct[folder.id, default: []].append(song)
                var current: LibraryFolder? = folder
                while let node = current, counted.insert(node.id).inserted {
                    counts[node.id, default: 0] += 1
                    current = node.parentID.flatMap { folders[$0] }
                }
            }
            if placed.isEmpty {
                direct[LibraryFolder.unsortedID, default: []].append(song)
                counts[LibraryFolder.unsortedID, default: 0] += 1
            }
        }
    }

    public func folder(_ id: String) -> LibraryFolder? { folders[id] }
    public func children(of id: String) -> [LibraryFolder] { children[id] ?? [] }
    public func count(in id: String) -> Int { counts[id] ?? 0 }
    public func directSongs(in id: String) -> [Song] { direct[id] ?? [] }

    public func subtreeSongs(in id: String) -> [Song] {
        guard children[id] != nil else { return directSongs(in: id) }
        var songs: [Song] = []
        var visited = Set<String>()
        var seen = Set<String>()
        func visit(_ folder: String) {
            guard visited.insert(folder).inserted else { return }
            for child in children(of: folder) { visit(child.id) }
            for song in directSongs(in: folder) where seen.insert(song.id).inserted {
                songs.append(song)
            }
        }
        visit(id)
        return songs
    }

    public func playbackSongs(for source: PlaybackSource) -> [Song]? {
        switch source {
        case .directFolder(let id):
            return id == LibraryFolder.unsortedID || folders[id] != nil ? directSongs(in: id) : nil
        case .folder(let id):
            return id == LibraryFolder.unsortedID || folders[id] != nil ? subtreeSongs(in: id) : nil
        default: return nil
        }
    }
}

extension LocalLibraryIndex {
    public func libraryFolder(_ id: String) -> LibraryFolder? { libraryFolders.first { $0.id == id } }

    /// Top-level imported folders, sorted by name.
    public var rootLibraryFolders: [LibraryFolder] {
        Self.folderNameOrder(libraryFolders.filter { $0.parentID == nil })
    }

    public func childLibraryFolders(of folderID: String) -> [LibraryFolder] {
        Self.folderNameOrder(libraryFolders.filter { $0.parentID == folderID })
    }

    fileprivate static func folderNameOrder(_ folders: [LibraryFolder]) -> [LibraryFolder] {
        folders.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    private static func trackNameOrder(_ lhs: LocalTrack, _ rhs: LocalTrack) -> Bool {
        let order = lhs.song.title.localizedStandardCompare(rhs.song.title)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }

    /// Direct songs in `folderID`, sorted by title. Duplicate memberships are ignored.
    public func directTracks(in folderID: String) -> [LocalTrack] {
        let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        let direct = folderMemberships.compactMap { membership -> LocalTrack? in
            guard membership.folderID == folderID, seen.insert(membership.trackID).inserted else { return nil }
            return byID[membership.trackID]
        }
        return direct.sorted(by: Self.trackNameOrder)
    }

    /// Songs in a directory and all of its subdirectories, in display order: subdirectories first
    /// (recursively, by name), then direct songs by title. A song placed more than once appears once.
    public func orderedTracks(inSubtree folderID: String) -> [LocalTrack] {
        let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let children = Dictionary(grouping: libraryFolders, by: { $0.parentID ?? "" }).mapValues(Self.folderNameOrder)
        let directIDs = Dictionary(grouping: folderMemberships, by: \.folderID).mapValues { $0.map(\.trackID) }
        var result: [LocalTrack] = []
        var visitedFolders = Set<String>()
        var visitedTracks = Set<String>()
        func visit(_ id: String) {
            guard visitedFolders.insert(id).inserted else { return }
            for child in children[id] ?? [] { visit(child.id) }
            var seenHere = Set<String>()
            let sortedDirect = (directIDs[id] ?? []).compactMap { trackID -> LocalTrack? in
                guard seenHere.insert(trackID).inserted else { return nil }
                return byID[trackID]
            }.sorted(by: Self.trackNameOrder)
            for track in sortedDirect where visitedTracks.insert(track.id).inserted {
                result.append(track)
            }
        }
        visit(folderID)
        return result
    }

    public func uniqueTrackCount(inSubtree folderID: String) -> Int {
        let existingIDs = Set(tracks.map(\.id))
        let directIDs = Dictionary(grouping: folderMemberships, by: \.folderID).mapValues { $0.map(\.trackID) }
        let folderIDs = Dictionary(grouping: libraryFolders, by: { $0.parentID ?? "" }).mapValues { $0.map(\.id) }
        var visitedFolders = Set<String>()
        var trackIDs = Set<String>()
        var stack = [folderID]
        while let id = stack.popLast() {
            guard visitedFolders.insert(id).inserted else { continue }
            for trackID in directIDs[id] ?? [] where existingIDs.contains(trackID) { trackIDs.insert(trackID) }
            stack.append(contentsOf: folderIDs[id] ?? [])
        }
        return trackIDs.count
    }

    /// Songs that have no directory association, sorted by title.
    public var unsortedTracks: [LocalTrack] {
        let associated = Set(folderMemberships.map(\.trackID))
        return tracks.filter { !associated.contains($0.id) }.sorted(by: Self.trackNameOrder)
    }

    public var hasUnsortedTracks: Bool {
        let associated = Set(folderMemberships.map(\.trackID))
        return tracks.contains { !associated.contains($0.id) }
    }

    /// Adds a song to a directory tree, creating only the folders on its path that don't exist yet.
    /// Returns whether anything changed. The caller passes a track ID that is in the library.
    @discardableResult
    public mutating func place(trackID: String, in placement: FolderPlacement) -> Bool {
        var changed = false
        let rootIndex: Int
        if let existing = libraryFolders.firstIndex(where: {
            $0.parentID == nil && $0.sourceID == placement.sourceID
        }) {
            rootIndex = existing
            if libraryFolders[existing].name != placement.rootName {
                libraryFolders[existing].name = placement.rootName
                changed = true
            }
        } else {
            libraryFolders.append(LibraryFolder(name: placement.rootName, parentID: nil, sourceID: placement.sourceID))
            rootIndex = libraryFolders.count - 1
            changed = true
        }
        var parentID = libraryFolders[rootIndex].id
        for directory in placement.directories {
            if let existing = libraryFolders.firstIndex(where: { $0.parentID == parentID && $0.name == directory }) {
                parentID = libraryFolders[existing].id
            } else {
                libraryFolders.append(LibraryFolder(name: directory, parentID: parentID))
                parentID = libraryFolders.last!.id
                changed = true
            }
        }
        if !folderMemberships.contains(where: { $0.folderID == parentID && $0.trackID == trackID }) {
            folderMemberships.append(FolderMembership(folderID: parentID, trackID: trackID))
            changed = true
        }
        return changed
    }

    /// The root source identity of the folder holding `folderID`.
    public func folderSourceID(of folderID: String) -> String? {
        var current = libraryFolder(folderID)
        var visited = Set<String>()
        while let folder = current {
            guard visited.insert(folder.id).inserted else { return nil }
            if let parent = folder.parentID {
                current = libraryFolder(parent)
            } else {
                return folder.sourceID
            }
        }
        return nil
    }

    /// Removes every directory membership of a song and cleans up folders left empty.
    @discardableResult
    public mutating func removeFolderMemberships(forTrack trackID: String) -> Bool {
        let folderIDs = Set(folderMemberships.filter { $0.trackID == trackID }.map(\.folderID))
        guard !folderIDs.isEmpty else { return false }
        folderMemberships.removeAll { $0.trackID == trackID }
        for id in folderIDs { pruneEmptyFolderBranch(from: id) }
        return true
    }

    /// Only prune branches touched by this batch. An unselected song keeps all its ancestors.
    mutating func removeFolderMemberships(forTracks ids: Set<String>) {
        let affected = Set(folderMemberships.lazy.filter { ids.contains($0.trackID) }.map(\.folderID))
        guard !affected.isEmpty else { return }
        folderMemberships.removeAll { ids.contains($0.trackID) }
        let occupied = Set(folderMemberships.map(\.folderID))
        var parents: [String: String] = [:]
        var children: [String: Int] = [:]
        for folder in libraryFolders {
            if let parent = folder.parentID {
                parents[folder.id] = parent
                children[parent, default: 0] += 1
            }
        }
        var pending = Array(affected)
        var empty = Set<String>()
        while let id = pending.popLast() {
            guard !occupied.contains(id), children[id, default: 0] == 0, empty.insert(id).inserted else { continue }
            if let parent = parents[id] {
                children[parent, default: 0] -= 1
                pending.append(parent)
            }
        }
        libraryFolders.removeAll { empty.contains($0.id) }
    }

    /// Moves one song's placement inside `sourceID`'s tree, keeping other sources' placements.
    @discardableResult
    public mutating func moveTrackAssociation(
        trackID: String, sourceID: String, to placement: FolderPlacement
    ) -> Bool {
        let oldFolderIDs = Set(
            folderMemberships.filter {
                $0.trackID == trackID && folderSourceID(of: $0.folderID) == sourceID
            }.map(\.folderID))
        let hadOld = !oldFolderIDs.isEmpty
        if hadOld {
            folderMemberships.removeAll { $0.trackID == trackID && oldFolderIDs.contains($0.folderID) }
        }
        let placed = place(trackID: trackID, in: placement)
        for id in oldFolderIDs { pruneEmptyFolderBranch(from: id) }
        return placed || hadOld
    }

    /// Renames the root of a source tree, for example after a linked folder is renamed externally.
    @discardableResult
    public mutating func renameFolderRoot(sourceID: String, name: String) -> Bool {
        guard
            let index = libraryFolders.firstIndex(where: {
                $0.parentID == nil && $0.sourceID == sourceID && $0.name != name
            })
        else { return false }
        libraryFolders[index].name = name
        return true
    }

    /// Removes a source's whole tree, for example when a linked folder is unlinked.
    @discardableResult
    public mutating func removeFolderTree(sourceID: String) -> Bool {
        var ids = Set(libraryFolders.filter { $0.parentID == nil && $0.sourceID == sourceID }.map(\.id))
        guard !ids.isEmpty else { return false }
        var grew = true
        while grew {
            grew = false
            for folder in libraryFolders where !ids.contains(folder.id) {
                if let parent = folder.parentID, ids.contains(parent) {
                    ids.insert(folder.id)
                    grew = true
                }
            }
        }
        folderMemberships.removeAll { ids.contains($0.folderID) }
        libraryFolders.removeAll { ids.contains($0.id) }
        return true
    }

    private mutating func pruneEmptyFolderBranch(from folderID: String) {
        var currentID: String? = folderID
        while let id = currentID, let folder = libraryFolder(id) {
            let hasTracks = folderMemberships.contains { $0.folderID == id }
            let hasChildren = libraryFolders.contains { $0.parentID == id }
            if hasTracks || hasChildren { break }
            libraryFolders.removeAll { $0.id == id }
            currentID = folder.parentID
        }
    }

    /// Reuses the existing original-directory record of linked-folder songs when upgrading an older
    /// library that has no logical folder index yet. Library copies without such a record stay unsorted.
    @discardableResult
    public mutating func migrateLinkedFolderAssociations() -> Bool {
        var associated = Set<String>()
        if !folderMemberships.isEmpty {
            let byID = Dictionary(libraryFolders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            func rootSource(_ id: String) -> String? {
                var current = byID[id]
                var visited = Set<String>()
                while let folder = current {
                    guard visited.insert(folder.id).inserted else { return nil }
                    if let parent = folder.parentID {
                        current = byID[parent]
                    } else {
                        return folder.sourceID
                    }
                }
                return nil
            }
            for membership in folderMemberships {
                guard let source = rootSource(membership.folderID) else { continue }
                associated.insert("\(source)\u{0}\(membership.trackID)")
            }
        }
        var changed = false
        for track in tracks {
            guard let folderID = track.folderID, let linked = folder(folderID) else { continue }
            let sourceID = LibraryFolder.linkedSourceID(folderID)
            let key = "\(sourceID)\u{0}\(track.id)"
            guard !associated.contains(key) else { continue }
            let placement = FolderPlacement(
                sourceID: sourceID, rootName: linked.name, relativePath: track.filename)
            if place(trackID: track.id, in: placement) {
                associated.insert(key)
                changed = true
            }
        }
        return changed
    }
}
