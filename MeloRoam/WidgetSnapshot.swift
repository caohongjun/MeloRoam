import Foundation

struct WidgetSnapshot: Codable, Sendable {
    let title: String
    let artist: String
    let cover: Data?
    static let kind = "MeloRoamNowPlaying"
    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.hojun.meloroam")?
            .appendingPathComponent("NowPlaying.json")
    }
}
