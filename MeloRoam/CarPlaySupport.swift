import CarPlay
import UIKit
import MeloRoamCore

/// A list row built only when the page that shows it is created, so large libraries stay cheap.
@MainActor
struct CarPlayRow {
    let makeItem: () -> CPListItem
}

/// Splits a long list into a tree whose every screen fits the vehicle's item limit.
struct CarPlayPageTree {
    let count: Int
    let leafSize: Int
    let branching: Int
    private let levelCounts: [Int]

    init(count: Int, leafSize: Int, branching: Int) {
        let leaf = max(1, leafSize)
        let branch = max(2, branching)
        let total = max(0, count)
        self.count = total
        self.leafSize = leaf
        self.branching = branch
        var counts: [Int] = []
        var nodes = max(1, (total + leaf - 1) / leaf)
        while nodes > branch {
            counts.append(nodes)
            nodes = (nodes + branch - 1) / branch
        }
        counts.append(nodes)
        levelCounts = counts
    }

    var topLevel: Int { levelCounts.count - 1 }
    var topCount: Int { levelCounts[topLevel] }
    func nodeCount(level: Int) -> Int { levelCounts.indices.contains(level) ? levelCounts[level] : 0 }

    func span(level: Int) -> Int {
        var span = leafSize
        for _ in 0..<level {
            guard span <= Int.max / branching else { return max(1, count) }
            span *= branching
        }
        return min(span, max(1, count))
    }

    func itemRange(level: Int, index: Int) -> Range<Int> {
        let size = span(level: level)
        let start = min(count, index * size)
        let end = min(count, start + size)
        return start..<end
    }

    func childRange(level: Int, index: Int) -> Range<Int> {
        guard level > 0 else { return 0..<0 }
        let total = nodeCount(level: level - 1)
        let start = min(total, index * branching)
        let end = min(total, start + branching)
        return start..<end
    }
}

/// Builds CarPlay lists and splits anything larger than the vehicle's item limit into pages.
@MainActor
enum CarPlayPager {
    static var itemLimit: Int { max(2, CPListTemplate.maximumItemCount) }

    static func template(
        title: String,
        unit: String,
        actionRows: [CarPlayRow] = [],
        rows: [CarPlayRow],
        emptyTitle: String?,
        emptySubtitle: String? = nil,
        push: @escaping (CPTemplate) -> Void
    ) -> CPListTemplate {
        let limit = itemLimit
        if rows.isEmpty && actionRows.isEmpty {
            return emptyTemplate(title: title, emptyTitle: emptyTitle, emptySubtitle: emptySubtitle)
        }
        if rows.count + actionRows.count <= limit {
            return listTemplate(title: title, rows: actionRows + rows)
        }
        let actions =
            limit - actionRows.count >= 2 ? actionRows : Array(actionRows.prefix(max(0, limit - 2)))
        let tree = CarPlayPageTree(
            count: rows.count, leafSize: limit, branching: max(2, limit - actions.count))
        let rootRows = (0..<tree.topCount).map { index in
            pageRow(
                tree: tree, level: tree.topLevel, index: index, title: title, unit: unit, rows: rows,
                push: push)
        }
        return listTemplate(title: title, rows: actions + rootRows)
    }

    static func listTemplate(title: String, rows: [CarPlayRow]) -> CPListTemplate {
        CPListTemplate(title: title, sections: [CPListSection(items: rows.map { $0.makeItem() })])
    }

    static func emptyTemplate(title: String, emptyTitle: String?, emptySubtitle: String?) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        if let emptyTitle { template.emptyViewTitleVariants = [emptyTitle] }
        if let emptySubtitle { template.emptyViewSubtitleVariants = [emptySubtitle] }
        return template
    }

    private static func pageRow(
        tree: CarPlayPageTree, level: Int, index: Int, title: String, unit: String,
        rows: [CarPlayRow], push: @escaping (CPTemplate) -> Void
    ) -> CarPlayRow {
        let range = tree.itemRange(level: level, index: index)
        let rangeLabel = "\(range.lowerBound + 1)–\(range.upperBound)"
        return CarPlayRow {
            let item = CPListItem(text: "\(unit) \(rangeLabel)", detailText: nil)
            item.accessoryType = .disclosureIndicator
            item.handler = { _, completion in
                completion()
                if level == 0 {
                    push(listTemplate(title: "\(title) \(rangeLabel)", rows: Array(rows[range])))
                } else {
                    push(
                        indexTemplate(
                            tree: tree, level: level, index: index, title: title, unit: unit, rows: rows,
                            push: push))
                }
            }
            return item
        }
    }

    private static func indexTemplate(
        tree: CarPlayPageTree, level: Int, index: Int, title: String, unit: String,
        rows: [CarPlayRow], push: @escaping (CPTemplate) -> Void
    ) -> CPListTemplate {
        let range = tree.itemRange(level: level, index: index)
        let pageTitle = "\(title) \(range.lowerBound + 1)–\(range.upperBound)"
        let children = tree.childRange(level: level, index: index).map { child in
            pageRow(
                tree: tree, level: level - 1, index: child, title: title, unit: unit, rows: rows,
                push: push)
        }
        return listTemplate(title: pageTitle, rows: children)
    }
}

@MainActor
enum CarPlayIcons {
    static func symbol(_ name: String, pointSize: CGFloat = 22) -> UIImage? {
        UIImage(
            systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium))
    }

    static func navigationItem(text: String, detail: String?, symbol: String, image: UIImage? = nil) -> CPListItem {
        let item = CPListItem(text: text, detailText: detail, image: image ?? self.symbol(symbol))
        item.accessoryType = .disclosureIndicator
        return item
    }
}

/// Loads artwork off the main thread through the app's existing artwork cache.
@MainActor
final class CarPlayArtwork {
    private let store: AppStore
    private let artwork: ArtworkCache
    private let placeholder: UIImage
    private var loaderQueue: Task<Void, Never>?
    private var playlistImages: [String: UIImage] = [:]
    private var generation = 0

    init(store: AppStore) {
        self.store = store
        self.artwork = store.artwork
        self.placeholder = Self.makePlaceholder()
    }

    var defaultImage: UIImage { placeholder }

    func loadSongArtwork(_ id: String?, into item: CPListItem, size: Int = 240) {
        guard let id, !id.isEmpty, let library = store.library else { return }
        enqueue { [weak item] token in
            guard let image = await self.artwork.image(id: id, library: library, size: size) else { return }
            guard token == self.generation else { return }
            item?.setImage(image)
        }
    }

    func loadPlaylistArtwork(_ playlist: Playlist, songs: [Song], into item: CPListItem, size: Int = 240) {
        let covers = Array(store.playlistCovers(for: playlist, songs: songs).prefix(4))
        guard !covers.isEmpty, let library = store.library else { return }
        if covers.count == 1 {
            loadSongArtwork(covers[0], into: item, size: size)
            return
        }
        let key = covers.joined(separator: "|")
        if let cached = playlistImages[key] {
            item.setImage(cached)
            return
        }
        enqueue { [weak self, weak item] token in
            guard let self else { return }
            var images: [UIImage] = []
            for cover in covers {
                guard let image = await self.artwork.image(id: cover, library: library, size: 180) else { continue }
                images.append(image)
            }
            guard token == self.generation, !images.isEmpty else { return }
            let composed: UIImage
            if images.count == 1 {
                composed = images[0]
            } else if let mosaic = Self.mosaic(images) {
                composed = mosaic
            } else {
                return
            }
            self.playlistImages[key] = composed
            item?.setImage(composed)
        }
    }

    func cancelPendingLoads() {
        generation += 1
        loaderQueue?.cancel()
        loaderQueue = nil
        playlistImages.removeAll()
    }

    private func enqueue(_ work: @escaping @MainActor (Int) async -> Void) {
        let token = generation
        let previous = loaderQueue
        loaderQueue = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled, token == self.generation else { return }
            await work(token)
        }
    }

    /// Mirrors the phone's mosaic: halves for two, a half and two quarters for three, 2×2 for four.
    private nonisolated static func mosaic(_ images: [UIImage], side: CGFloat = 180) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            let half = side / 2
            let rects: [CGRect] =
                switch images.count {
                case 2:
                    [
                        CGRect(x: 0, y: 0, width: half, height: side),
                        CGRect(x: half, y: 0, width: half, height: side),
                    ]
                case 3:
                    [
                        CGRect(x: 0, y: 0, width: half, height: side),
                        CGRect(x: half, y: 0, width: half, height: half),
                        CGRect(x: half, y: half, width: half, height: half),
                    ]
                default:
                    [
                        CGRect(x: 0, y: 0, width: half, height: half),
                        CGRect(x: half, y: 0, width: half, height: half),
                        CGRect(x: 0, y: half, width: half, height: half),
                        CGRect(x: half, y: half, width: half, height: half),
                    ]
                }
            for (image, rect) in zip(images, rects) {
                let imageSize = image.size
                guard imageSize.width > 0, imageSize.height > 0 else { continue }
                let scale = max(rect.width / imageSize.width, rect.height / imageSize.height)
                let drawSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
                let drawRect = CGRect(
                    x: rect.midX - drawSize.width / 2, y: rect.midY - drawSize.height / 2,
                    width: drawSize.width, height: drawSize.height)
                context.cgContext.saveGState()
                context.cgContext.clip(to: rect)
                image.draw(in: drawRect)
                context.cgContext.restoreGState()
            }
        }
    }

    /// The app's default music-note cover, drawn as a bitmap for CarPlay list rows.
    private static func makePlaceholder() -> UIImage {
        let side: CGFloat = 120
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let colors =
                [
                    UIColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1).cgColor,
                    UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1).cgColor,
                ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])
            {
                cg.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: side, y: side), options: [])
            }
            let center = CGPoint(x: side / 2, y: side / 2)
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.10).cgColor)
            cg.setLineWidth(max(1, side * 0.01))
            let ring = side * 0.54
            cg.strokeEllipse(
                in: CGRect(
                    x: center.x - ring / 2, y: center.y - ring / 2, width: ring, height: ring))
            cg.setFillColor(UIColor.black.withAlphaComponent(0.35).cgColor)
            let circle = side * 0.30
            cg.fillEllipse(
                in: CGRect(
                    x: center.x - circle / 2, y: center.y - circle / 2, width: circle, height: circle))
            let configuration = UIImage.SymbolConfiguration(pointSize: side * 0.22, weight: .medium)
            if let note = UIImage(systemName: "music.note", withConfiguration: configuration)?
                .withTintColor(.white.withAlphaComponent(0.65), renderingMode: .alwaysOriginal)
            {
                let size = note.size
                note.draw(
                    in: CGRect(
                        x: center.x - size.width / 2, y: center.y - size.height / 2,
                        width: size.width, height: size.height))
            }
        }
    }
}
