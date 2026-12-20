import Foundation
import MeloRoamCore

extension PlaylistLibrary {
    convenience init() {
        let file = LibraryLocations.playlists
        let legacy = LibraryLocations.music.appendingPathComponent(file.lastPathComponent)
        // If migration failed, read the existing collection instead of creating a new
        // empty library that would shadow it on the next launch.
        let useLegacy =
            !FileManager.default.fileExists(atPath: file.path)
            && FileManager.default.fileExists(atPath: legacy.path)
        self.init(file: useLegacy ? legacy : file)
    }
}
