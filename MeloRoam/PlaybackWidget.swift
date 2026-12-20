import WidgetKit
import UIKit
import MeloRoamCore

@MainActor
enum PlaybackWidget {
    private static let writes = DispatchQueue(label: "MeloRoam.widget", qos: .utility)

    static func publish(_ song: Song, cover: UIImage?) {
        let snapshot = WidgetSnapshot(
            title: song.title, artist: song.artistName, cover: cover?.jpegData(compressionQuality: 0.78))
        writes.async {
            guard let file = WidgetSnapshot.file, let data = try? JSONEncoder().encode(snapshot) else { return }
            do {
                try data.write(to: file, options: .atomic)
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
            } catch { NSLog("Could not update the now playing widget.") }
        }
    }

    static func clear() {
        writes.async {
            guard let url = WidgetSnapshot.file, (try? FileManager.default.removeItem(at: url)) != nil else { return }
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
        }
    }
}
