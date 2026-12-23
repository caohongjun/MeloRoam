import CarPlay
import UIKit
import MeloRoamCore

/// Folder browsing for CarPlay. Every level lives in one list template with its own back button,
/// so deep directory trees and large song lists never exceed CarPlay's template depth or item limits.
@MainActor
final class CarPlayFolderBrowser {
    let template: CPListTemplate

    private enum ListKind: Equatable {
        case roots
        case children(FolderDestination)
        case songs(FolderDestination)
    }

    private enum Screen: Equatable {
        /// A list at its root: all rows when they fit, otherwise the top of its page tree.
        case list(ListKind)
        /// The child nodes of one grouped node in a list's page tree.
        case index(ListKind, Int, Int)
        /// One page of rows from a list.
        case items(ListKind, Int, Int)
        /// A folder's contents.
        case folder(FolderDestination)
        /// One page of a folder screen's rows when the vehicle limit is very small.
        case folderPage(FolderDestination, Int, Int)
    }

    private struct RootFolder {
        let id: String
        let name: String
        let destination: FolderDestination
        let symbol: String
    }

    private unowned let session: CarPlaySession
    private var store: AppStore { session.store }
    private var screens: [Screen] = [.list(.roots)]
    private lazy var backButton = CPBarButton(image: Self.backImage) { [weak self] _ in self?.handleBack() }

    private static let backImage: UIImage =
        UIImage(
            systemName: "chevron.backward",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)) ?? UIImage()

    init(session: CarPlaySession) {
        self.session = session
        self.template = CPListTemplate(title: L("Folders"), sections: [])
        refresh()
    }

    func refresh() {
        while screens.count > 1, let current = screens.last, !isValid(current) {
            screens.removeLast()
        }
        let content = currentContent()
        if content.rows.isEmpty {
            template.emptyViewTitleVariants = [content.emptyTitle ?? L("Empty Folder")]
            template.emptyViewSubtitleVariants = content.emptySubtitle.map { [$0] } ?? []
            template.updateSections([])
        } else {
            template.emptyViewTitleVariants = []
            template.emptyViewSubtitleVariants = []
            let section = CPListSection(
                items: content.rows.map { $0.makeItem() }, header: content.header, sectionIndexTitle: nil)
            template.updateSections([section])
        }
        // CarPlay keeps the system back appearance for this button; its action goes back one level at a time.
        template.backButton = backButton
    }

    private func isValid(_ screen: Screen) -> Bool {
        switch screen {
        case .list(let kind):
            return isListKindValid(kind)
        case .index(let kind, let level, let index):
            guard isListKindValid(kind) else { return false }
            let tree = pageTree(for: kind)
            guard level >= 1, level <= tree.topLevel else { return false }
            return index < tree.nodeCount(level: level)
        case .items(let kind, let start, _):
            return isListKindValid(kind) && start < listCount(kind)
        case .folder(let destination):
            return isDestinationValid(destination)
        case .folderPage(let destination, let start, _):
            return isDestinationValid(destination) && start < folderLogicalRows(destination).count
        }
    }

    private func isDestinationValid(_ destination: FolderDestination) -> Bool {
        switch destination {
        case .unsorted: return store.hasUnsortedSongs
        case .folder(let id): return store.folder(id) != nil
        }
    }

    private func isListKindValid(_ kind: ListKind) -> Bool {
        switch kind {
        case .roots: return true
        case .children(let destination), .songs(let destination): return isDestinationValid(destination)
        }
    }

    private func push(_ screen: Screen) {
        screens.append(screen)
        refresh()
    }

    private func handleBack() {
        if screens.count > 1 {
            screens.removeLast()
            refresh()
        } else {
            session.interfaceController.popTemplate(animated: true, completion: nil)
        }
    }

    private struct Content {
        let header: String?
        let rows: [CarPlayRow]
        let emptyTitle: String?
        let emptySubtitle: String?
    }

    // MARK: - Screens

    private func currentContent() -> Content {
        switch screens.last ?? .list(.roots) {
        case .list(let kind):
            return listContent(kind)
        case .index(let kind, let level, let index):
            return indexContent(kind, level: level, index: index)
        case .items(let kind, let start, let end):
            return itemsContent(kind, start: start, end: end)
        case .folder(let destination):
            return folderContent(destination)
        case .folderPage(let destination, let start, let end):
            let rows = folderLogicalRows(destination)
            let lower = max(0, min(start, rows.count))
            let upper = max(lower, min(end, rows.count))
            return Content(
                header: folderHeader(destination), rows: Array(rows[lower..<upper]),
                emptyTitle: nil, emptySubtitle: nil)
        }
    }

    private func listContent(_ kind: ListKind) -> Content {
        let count = listCount(kind)
        guard count > 0 else {
            let emptyTitle: String
            let emptySubtitle: String?
            switch kind {
            case .roots:
                emptyTitle = L("No folders yet")
                emptySubtitle = L("Import a folder to browse and play its music by directory.")
            case .children, .songs:
                emptyTitle = L("Empty Folder")
                emptySubtitle = L("This folder has no songs.")
            }
            return Content(
                header: listHeader(kind), rows: [], emptyTitle: emptyTitle, emptySubtitle: emptySubtitle)
        }
        let limit = CarPlayPager.itemLimit
        if count <= limit {
            return Content(header: listHeader(kind), rows: listRows(kind), emptyTitle: nil, emptySubtitle: nil)
        }
        let tree = pageTree(for: kind)
        let rows = (0..<tree.topCount).map { index in
            pageRow(tree: tree, kind: kind, level: tree.topLevel, index: index)
        }
        return Content(header: listHeader(kind), rows: rows, emptyTitle: nil, emptySubtitle: nil)
    }

    private func indexContent(_ kind: ListKind, level: Int, index: Int) -> Content {
        let tree = pageTree(for: kind)
        let children = tree.childRange(level: level, index: index).map { child in
            pageRow(tree: tree, kind: kind, level: level - 1, index: child)
        }
        let range = tree.itemRange(level: level, index: index)
        let header = "\(listUnit(kind)) \(range.lowerBound + 1)–\(range.upperBound)"
        return Content(header: header, rows: children, emptyTitle: nil, emptySubtitle: nil)
    }

    private func itemsContent(_ kind: ListKind, start: Int, end: Int) -> Content {
        Content(
            header: listHeader(kind), rows: listRows(kind, start: start, end: end),
            emptyTitle: nil, emptySubtitle: nil)
    }

    private func folderContent(_ destination: FolderDestination) -> Content {
        let header = folderHeader(destination)
        let logical = folderLogicalRows(destination)
        guard !logical.isEmpty else {
            return Content(
                header: header, rows: [], emptyTitle: L("Empty Folder"),
                emptySubtitle: L("This folder has no songs."))
        }
        let limit = CarPlayPager.itemLimit
        if logical.count <= limit {
            return Content(header: header, rows: logical, emptyTitle: nil, emptySubtitle: nil)
        }
        let tree = CarPlayPageTree(count: logical.count, leafSize: limit, branching: limit)
        let rows = (0..<tree.topCount).map { index in
            let range = tree.itemRange(level: 0, index: index)
            let label = "\(store.folderName(destination)) \(range.lowerBound + 1)–\(range.upperBound)"
            return CarPlayRow { [weak self] in
                let item = CPListItem(text: label, detailText: nil)
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, completion in
                    completion()
                    self?.push(.folderPage(destination, range.lowerBound, range.upperBound))
                }
                return item
            }
        }
        return Content(header: header, rows: rows, emptyTitle: nil, emptySubtitle: nil)
    }

    // MARK: - List data and rows

    private func listCount(_ kind: ListKind) -> Int {
        switch kind {
        case .roots: return rootFolders().count
        case .children(let destination): return store.childFolders(of: destination).count
        case .songs(let destination): return store.directSongs(in: destination).count
        }
    }

    private func listUnit(_ kind: ListKind) -> String {
        switch kind {
        case .roots, .children: return L("Folders")
        case .songs: return L("Songs")
        }
    }

    private func listHeader(_ kind: ListKind) -> String? {
        switch kind {
        case .roots: return nil
        case .children(let destination): return "\(store.folderName(destination)) · \(L("Folders"))"
        case .songs(let destination): return "\(store.folderName(destination)) · \(L("Songs"))"
        }
    }

    private func listRows(_ kind: ListKind, start: Int? = nil, end: Int? = nil) -> [CarPlayRow] {
        switch kind {
        case .roots:
            return slice(rootFolders().map(rootRow), start: start, end: end)
        case .children(let destination):
            return slice(store.childFolders(of: destination).map(childRow), start: start, end: end)
        case .songs(let destination):
            let songs = store.directSongs(in: destination)
            let lower = max(0, min(start ?? 0, songs.count))
            let upper = max(lower, min(end ?? songs.count, songs.count))
            let source = PlaybackSource.folder(destination.sourceID)
            return (lower..<upper).map { index in
                session.makeSongRow(song: songs[index], queue: songs, index: index, source: source)
            }
        }
    }

    private func slice(_ rows: [CarPlayRow], start: Int?, end: Int?) -> [CarPlayRow] {
        let lower = max(0, min(start ?? 0, rows.count))
        let upper = max(lower, min(end ?? rows.count, rows.count))
        return Array(rows[lower..<upper])
    }

    private func pageTree(for kind: ListKind) -> CarPlayPageTree {
        let limit = CarPlayPager.itemLimit
        return CarPlayPageTree(count: listCount(kind), leafSize: limit, branching: limit)
    }

    private func pageRow(tree: CarPlayPageTree, kind: ListKind, level: Int, index: Int) -> CarPlayRow {
        let range = tree.itemRange(level: level, index: index)
        let label = "\(listUnit(kind)) \(range.lowerBound + 1)–\(range.upperBound)"
        return CarPlayRow { [weak self] in
            let item = CPListItem(text: label, detailText: nil)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                completion()
                guard let self else { return }
                if level == 0 {
                    self.push(.items(kind, range.lowerBound, range.upperBound))
                } else {
                    self.push(.index(kind, level, index))
                }
            }
            return item
        }
    }

    private func folderHeader(_ destination: FolderDestination) -> String {
        "\(store.folderName(destination)) · \(countedSongs(store.folderSongCount(destination)))"
    }

    private func folderLogicalRows(_ destination: FolderDestination) -> [CarPlayRow] {
        let children = store.childFolders(of: destination)
        let direct = store.directSongs(in: destination)
        let subtree = store.folderSubtreeSongs(destination)
        var rows: [CarPlayRow] = []
        if !subtree.isEmpty {
            let source = PlaybackSource.folder(destination.sourceID)
            rows.append(
                session.actionRow(title: L("Play All"), symbol: "play.fill") { [weak session, subtree, source] in
                    session?.playAll(subtree, source: source)
                })
            rows.append(
                session.actionRow(title: L("Shuffle"), symbol: "shuffle") { [weak session, subtree, source] in
                    session?.shuffleAll(subtree, source: source)
                })
        }
        let limit = CarPlayPager.itemLimit
        if rows.count + children.count + direct.count <= limit {
            rows.append(contentsOf: children.map(childRow))
            let source = PlaybackSource.folder(destination.sourceID)
            for (index, song) in direct.enumerated() {
                rows.append(session.makeSongRow(song: song, queue: direct, index: index, source: source))
            }
            return rows
        }
        if !children.isEmpty {
            let item = CarPlayIcons.navigationItem(
                text: L("Folders"), detail: L("\(children.count) Folders"), symbol: "folder.fill")
            item.handler = { [weak self] _, completion in
                completion()
                self?.push(.list(.children(destination)))
            }
            rows.append(CarPlayRow { item })
        }
        if !direct.isEmpty {
            let item = CarPlayIcons.navigationItem(
                text: L("Songs"), detail: countedSongs(direct.count), symbol: "music.note")
            item.handler = { [weak self] _, completion in
                completion()
                self?.push(.list(.songs(destination)))
            }
            rows.append(CarPlayRow { item })
        }
        return rows
    }

    private func rootFolders() -> [RootFolder] {
        var roots = store.folderRoots.map {
            RootFolder(id: $0.id, name: $0.name, destination: .folder($0.id), symbol: "folder.fill")
        }
        if store.hasUnsortedSongs {
            roots.append(
                RootFolder(
                    id: LibraryFolder.unsortedID, name: L("Unsorted"), destination: .unsorted, symbol: "tray.full"))
        }
        return roots.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    private func rootRow(_ root: RootFolder) -> CarPlayRow {
        CarPlayRow { [weak self] in
            let item = CarPlayIcons.navigationItem(
                text: root.name, detail: countedSongs(self?.store.folderSongCount(root.destination) ?? 0),
                symbol: root.symbol)
            item.handler = { [weak self] _, completion in
                completion()
                self?.push(.folder(root.destination))
            }
            return item
        }
    }

    private func childRow(_ folder: LibraryFolder) -> CarPlayRow {
        CarPlayRow { [weak self] in
            let item = CarPlayIcons.navigationItem(
                text: folder.name, detail: countedSongs(self?.store.folderSongCount(.folder(folder.id)) ?? 0),
                symbol: "folder.fill")
            item.handler = { [weak self] _, completion in
                completion()
                self?.push(.folder(.folder(folder.id)))
            }
            return item
        }
    }
}
