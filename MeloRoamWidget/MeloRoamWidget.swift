import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    let date = Date()
    let song: WidgetSnapshot?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(song: WidgetSnapshot(title: "MeloRoam", artist: "", cover: nil))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let song = WidgetSnapshot.file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
        completion(Entry(song: song))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        getSnapshot(in: context) { completion(Timeline(entries: [$0], policy: .never)) }
    }
}

private struct Artwork: View {
    let song: WidgetSnapshot?
    var body: some View {
        if let data = song?.cover, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.13, green: 0.43, blue: 0.37), Color(red: 0.07, green: 0.10, blue: 0.17)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note").font(.largeTitle.bold()).foregroundStyle(.white.opacity(0.7))
            }
        }
    }
}

private struct PlayerTile: View {
    @Environment(\.widgetFamily) private var family
    let song: WidgetSnapshot?
    var body: some View {
        HStack(spacing: 12) {
            if family == .systemMedium {
                Artwork(song: song).frame(width: 110, height: 110).clipShape(.rect(cornerRadius: 16))
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Image(systemName: "waveform")
                    Text("MeloRoam").font(.caption.bold())
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
                Spacer()
                if let song {
                    Text(song.title).font(.headline).lineLimit(2)
                    Text(song.artist).font(.caption).lineLimit(1).opacity(0.85)
                } else {
                    Text("Nothing Playing").font(.headline)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            GeometryReader { proxy in
                Artwork(song: song).frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    .blur(radius: family == .systemMedium ? 14 : 0)
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.45), .black.opacity(0.14), .black.opacity(0.88)],
                            startPoint: .top, endPoint: .bottom))
            }
        }
        .widgetURL(URL(string: "meloroam://player"))
    }
}

@main
struct MeloRoamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: Provider()) { entry in
            PlayerTile(song: entry.song)
        }
        .configurationDisplayName("MeloRoam")
        .description("View the current track and open the player.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
