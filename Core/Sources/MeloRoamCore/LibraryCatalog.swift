import Foundation

/// The library grouped and sorted the ways its pages show it. Built in one pass from the index, so
/// launch can build it off the main thread.
public struct LibraryCatalog: Sendable {
    private struct FoldedSong: Sendable {
        let song: Song
        let title: String
        let artist: String
        let albumArtist: String?
        let album: String?
    }

    private struct FoldedAlbum: Sendable {
        let album: Album
        let name: String
        let artist: String
    }

    private struct FoldedArtist: Sendable {
        let artist: Artist
        let name: String
    }

    public private(set) var pendingOrganization: Set<String> = []
    public private(set) var folders = FolderCatalog()
    public private(set) var recentlyAdded: [Song] = []
    /// Albums by name.
    public private(set) var albums: [Album] = []
    /// Albums with the most recently added first.
    public private(set) var newestAlbums: [Album] = []
    public private(set) var artists: [Artist] = []
    /// Songs in the order the Songs page is set to.
    public private(set) var songs: [Song] = []
    public private(set) var songsByID: [String: Song] = [:]
    public private(set) var albumsByID: [String: Album] = [:]
    public private(set) var artistsByID: [String: Artist] = [:]
    public private(set) var artistCoverArtByID: [String: String] = [:]
    /// Precomputed sum of track durations in seconds for header subtitles.
    public private(set) var totalDuration: Int = 0

    private var foldedSongs: [FoldedSong] = []
    private var foldedAlbums: [FoldedAlbum] = []
    private var foldedArtists: [FoldedArtist] = []

    public init() {}

    public init(index: LocalLibraryIndex, songOrder: SongSortOrder, reversed: Bool) {
        albums = index.albums
        albumsByID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        artists = LocalLibraryIndex.artists(from: albums)
        artistsByID = Dictionary(artists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var coverByArtist: [String: String] = [:]
        for artist in artists {
            if let cover = artist.coverArt {
                coverByArtist[artist.id] = cover
            }
        }
        for album in albums {
            if let artistId = album.artistId, coverByArtist[artistId] == nil, let cover = album.coverArt {
                coverByArtist[artistId] = cover
            }
        }
        artistCoverArtByID = coverByArtist

        var added: [String: Date] = [:]
        for track in index.tracks {
            if track.needsOrganization { pendingOrganization.insert(track.id) }
            let album = track.song.albumId ?? ""
            if added[album].map({ track.added > $0 }) ?? true { added[album] = track.added }
        }
        newestAlbums = albums.sorted { (added[$0.id] ?? .distantPast) > (added[$1.id] ?? .distantPast) }
        songsByID = Dictionary(index.tracks.map { ($0.id, $0.song) }, uniquingKeysWith: { first, _ in first })
        sortSongs(index, by: songOrder, reversed: reversed)
        recentlyAdded = songOrder == .recentlyAdded && !reversed ? songs : index.songs(sortedBy: .recentlyAdded)
        totalDuration = TimeLabel.totalSeconds(songs)

        // Pre-fold search keys once per catalog build so repeated queries skip ICU folding per track.
        foldedAlbums = albums.map {
            FoldedAlbum(
                album: $0, name: Self.fold($0.name.searchableAlbum), artist: Self.fold($0.artistName.searchableArtist))
        }
        foldedArtists = artists.map {
            FoldedArtist(artist: $0, name: Self.fold($0.name.searchableArtist))
        }
        let titleSorted = index.tracks.map(\.song).sorted { lhs, rhs in
            let order = lhs.title.localizedStandardCompare(rhs.title)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
        folders = FolderCatalog(index: index, titleSorted: titleSorted)
        foldedSongs = titleSorted.map {
            FoldedSong(
                song: $0,
                title: Self.fold($0.title),
                artist: Self.fold($0.artistName.searchableArtist),
                albumArtist: $0.albumArtist.map { Self.fold($0.searchableArtist) },
                album: $0.album.map { Self.fold($0.searchableAlbum) })
        }
    }

    /// Re-sorts only the songs, for a change of the Songs page's order.
    public mutating func sortSongs(_ index: LocalLibraryIndex, by order: SongSortOrder, reversed: Bool) {
        songs = index.songs(sortedBy: order, reversed: reversed)
    }

    /// Searches pre-folded keys in O(N) without re-sorting matching songs (already title-sorted).
    public func search(_ query: String) -> SearchResults {
        let term = Self.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !term.isEmpty else { return SearchResults() }
        let matchedAlbums = foldedAlbums.compactMap { entry in
            (entry.name.contains(term) || entry.artist.contains(term)) ? entry.album : nil
        }
        let matchedArtists = foldedArtists.compactMap { entry in
            entry.name.contains(term) ? entry.artist : nil
        }
        let matchedSongs = foldedSongs.compactMap { entry -> Song? in
            if entry.title.contains(term) || entry.artist.contains(term) { return entry.song }
            if let albumArtist = entry.albumArtist, albumArtist.contains(term) { return entry.song }
            if let album = entry.album, album.contains(term) { return entry.song }
            return nil
        }
        return SearchResults(album: matchedAlbums, artist: matchedArtists, song: matchedSongs)
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
