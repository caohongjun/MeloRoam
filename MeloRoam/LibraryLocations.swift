import Foundation

/// Where MeloRoam keeps its files. The Files app shows the Documents folder, so it holds only music;
/// the library's index, playlists and saved covers live in Application Support instead.
enum LibraryLocations {
    /// Imported songs, shown in Files as MeloRoam › Music.
    static var music: URL { URL.documentsDirectory.appendingPathComponent("Music", isDirectory: true) }
    private static var data: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Library", isDirectory: true)
    }
    static var index: URL { data.appendingPathComponent("Library.json") }
    static var playlists: URL { data.appendingPathComponent("Playlists.json") }
    static var queue: URL { data.appendingPathComponent("Queue.json") }
    static var position: URL { data.appendingPathComponent("Position.json") }
    static var dailyMix: URL { data.appendingPathComponent("DailyMix.json") }
    static var counts: URL { data.appendingPathComponent("PlayCounts.json") }
    static var recentlyPlayed: URL { data.appendingPathComponent("RecentlyPlayed.json") }
    /// Covers saved from songs' tags, one file per song.
    static var artwork: URL { data.appendingPathComponent("Artwork", isDirectory: true) }

    /// Moves the index and playlists that earlier versions kept beside the music. It's a few
    /// renames, so it runs at launch before either of them is read.
    static func moveSavedData() throws {
        let files = FileManager.default
        try files.createDirectory(at: music, withIntermediateDirectories: true)
        try files.createDirectory(at: artwork, withIntermediateDirectories: true)
        move(music.appendingPathComponent(index.lastPathComponent), to: index)
        let oldPlaylists = music.appendingPathComponent(playlists.lastPathComponent)
        if files.fileExists(atPath: oldPlaylists.path), !files.fileExists(atPath: playlists.path) {
            try files.moveItem(at: oldPlaylists, to: playlists)
        }
        removeEmptyInbox()
        removeLegacyOnlineArtistCache()
    }

    /// Preserve both legacy locations. Identical files need only one export action.
    static var legacyFavorites: [URL] {
        let files = [data, music].map { $0.appendingPathComponent("Favorites.json") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        if files.count == 2, FileManager.default.contentsEqual(atPath: files[0].path, andPath: files[1].path) {
            return [files[0]]
        }
        return files
    }

    /// Removes only the legacy online artist cache directory (`Application Support/ArtistProfiles`)
    /// from older builds, leaving local library data and embedded artwork untouched.
    static func removeLegacyOnlineArtistCache() {
        let cache = URL.applicationSupportDirectory.appendingPathComponent("ArtistProfiles", isDirectory: true)
        if FileManager.default.fileExists(atPath: cache.path) {
            try? FileManager.default.removeItem(at: cache)
        }
    }

    /// Files opened in MeloRoam from other apps arrive in Documents/Inbox, which Files would show
    /// beside the music. Each is removed once imported, so an empty Inbox is removed too.
    static func removeEmptyInbox() {
        let inbox = URL.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true)
        guard (try? FileManager.default.contentsOfDirectory(atPath: inbox.path))?.isEmpty == true else { return }
        try? FileManager.default.removeItem(at: inbox)
    }

    /// Moves covers that earlier versions saved beside the music. A large library has thousands,
    /// so this runs off the main thread, before the library is opened.
    static func moveSavedArtwork() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: music.path)) ?? []
        for name in names where name.hasSuffix(".artwork") {
            move(music.appendingPathComponent(name), to: artwork.appendingPathComponent(name))
        }
    }

    /// A copy already at `destination` was written by this version, so it's the one kept.
    private static func move(_ source: URL, to destination: URL) {
        let files = FileManager.default
        guard files.fileExists(atPath: source.path) else { return }
        if files.fileExists(atPath: destination.path) {
            try? files.removeItem(at: source)
        } else {
            try? files.moveItem(at: source, to: destination)
        }
    }
}
