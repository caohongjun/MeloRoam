import CarPlay
import Combine
import UIKit
import MeloRoamCore

/// Owns one CarPlay connection: its templates, observers and navigation stack.
@MainActor
final class CarPlaySession: NSObject {
    /// CarPlay allows audio apps five templates in a stack, including the tab bar root.
    private static let maximumTemplateDepth = 5

    let interfaceController: CPInterfaceController
    let store: AppStore
    let artworkLoader: CarPlayArtwork
    var player: PlayerStore { store.player }

    private var libraryRoot: CPListTemplate?
    private var playlistsRoot: CPListTemplate?
    private var folderBrowser: CarPlayFolderBrowser?
    private var upNextTemplate: CPListTemplate?
    private var upNextSongs: [String] = []
    private var isConnected = false

    private struct Marker {
        weak var item: CPListItem?
        let songID: String
        let queueIndex: Int?
    }
    private var markers: [Marker] = []
    private var cancellables = Set<AnyCancellable>()
    private var storeWatchTask: Task<Void, Never>?
    private var connectTask: Task<Void, Never>?

    init(interfaceController: CPInterfaceController) {
        let store = AppStore.shared
        self.interfaceController = interfaceController
        self.store = store
        self.artworkLoader = CarPlayArtwork(store: store)
        super.init()
    }

    func connect() {
        guard !isConnected else { return }
        isConnected = true
        configureNowPlayingTemplate()

        let library = makeLibraryRoot()
        let playlists = makePlaylistsRoot()
        libraryRoot = library
        playlistsRoot = playlists
        let tabs = CPTabBarTemplate(templates: [library, playlists])
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)

        observePlayback()
        watchStore()
        refreshRoots()
        refreshPlayingMarkers()

        connectTask = Task { [weak self] in
            guard let self else { return }
            await self.store.launch()
            guard !Task.isCancelled else { return }
            self.refreshRoots()
            self.folderBrowser?.refresh()
        }
    }

    func disconnect() {
        guard isConnected else { return }
        isConnected = false
        connectTask?.cancel()
        connectTask = nil
        storeWatchTask?.cancel()
        storeWatchTask = nil
        cancellables.removeAll()
        CPNowPlayingTemplate.shared.remove(self)
        artworkLoader.cancelPendingLoads()
        markers.removeAll()
        folderBrowser = nil
        upNextTemplate = nil
    }

    // MARK: - Now Playing template

    private func configureNowPlayingTemplate() {
        let template = CPNowPlayingTemplate.shared
        template.remove(self)
        template.add(self)
        template.isUpNextButtonEnabled = true
        template.upNextTitle = L("Up next")
        let shuffle = CPNowPlayingShuffleButton { [weak self] _ in self?.toggleShuffle() }
        let repeatButton = CPNowPlayingRepeatButton { [weak self] _ in self?.cycleRepeatMode() }
        template.updateNowPlayingButtons([shuffle, repeatButton])
    }

    private func toggleShuffle() {
        player.setShuffleEnabled(!player.queue.shuffled)
    }

    private func cycleRepeatMode() {
        switch player.queue.repeatMode {
        case .off: player.setRepeatMode(.all)
        case .all: player.setRepeatMode(.one)
        case .one: player.setRepeatMode(.off)
        }
    }

    // MARK: - Observing shared state

    private func observePlayback() {
        player.interface.$queue
            .sink { [weak self] _ in
                Task { @MainActor in self?.queueDidChange() }
            }
            .store(in: &cancellables)
    }

    private func queueDidChange() {
        refreshPlayingMarkers()
        refreshUpNext()
    }

    private func refreshPlayingMarkers() {
        markers.removeAll { $0.item == nil }
        for marker in markers {
            guard let item = marker.item else { continue }
            let current = isCurrent(songID: marker.songID, queueIndex: marker.queueIndex)
            if item.isPlaying != current { item.isPlaying = current }
        }
    }

    private func isCurrent(songID: String, queueIndex: Int?) -> Bool {
        let queue = player.queue
        if let queueIndex {
            guard queue.index == queueIndex, queue.songs.indices.contains(queueIndex) else { return false }
            return queue.songs[queueIndex].id == songID
        }
        return queue.current?.id == songID
    }

    private struct StoreSnapshot: Equatable {
        let isLibraryLoaded: Bool
        let libraryRevision: Int
        let playlists: [Playlist]
        let playlistsLocked: Bool
        let songOrder: SongSortOrder
        let songSortReversed: Bool
        let albumOrder: AlbumOrder
        let albumSortReversed: Bool
        let appLanguage: AppLanguage
        let folderRootItemCount: Int
        let hasUnsortedSongs: Bool
    }

    private func storeSnapshot() -> StoreSnapshot {
        StoreSnapshot(
            isLibraryLoaded: store.isLibraryLoaded,
            libraryRevision: store.libraryRevision,
            playlists: store.playlists,
            playlistsLocked: store.playlistsLocked,
            songOrder: store.songOrder,
            songSortReversed: store.songSortReversed,
            albumOrder: store.albumOrder,
            albumSortReversed: store.albumSortReversed,
            appLanguage: store.appLanguage,
            folderRootItemCount: store.folderRootItemCount,
            hasUnsortedSongs: store.hasUnsortedSongs)
    }

    /// AppStore is shared with SwiftUI; a light main-actor check keeps CarPlay lists in step with it.
    private func watchStore() {
        storeWatchTask?.cancel()
        storeWatchTask = Task { [weak self] in
            var last = self?.storeSnapshot()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                let next = self.storeSnapshot()
                guard next != last else { continue }
                last = next
                self.refreshRoots()
                self.folderBrowser?.refresh()
            }
        }
    }

    // MARK: - Root tabs

    private func makeLibraryRoot() -> CPListTemplate {
        let template = CPListTemplate(title: L("Library"), sections: [])
        template.tabTitle = L("Library")
        template.tabImage = CarPlayIcons.symbol("music.note.square.stack", pointSize: 24)
        template.emptyViewTitleVariants = [L("Loading")]
        return template
    }

    private func makePlaylistsRoot() -> CPListTemplate {
        let template = CPListTemplate(title: L("Playlists"), sections: [])
        template.tabTitle = L("Playlists")
        template.tabImage = CarPlayIcons.symbol("music.note.list", pointSize: 24)
        return template
    }

    private func refreshRoots() {
        if let libraryRoot {
            if store.isLibraryLoaded {
                if store.songs.isEmpty {
                    libraryRoot.emptyViewTitleVariants = [L("No songs yet")]
                    libraryRoot.emptyViewSubtitleVariants = [L("Import songs from Files to start listening.")]
                    libraryRoot.updateSections([])
                } else {
                    libraryRoot.emptyViewTitleVariants = []
                    libraryRoot.emptyViewSubtitleVariants = []
                    libraryRoot.updateSections([CPListSection(items: libraryCategoryItems())])
                }
            } else {
                libraryRoot.emptyViewTitleVariants = [L("Loading")]
                libraryRoot.emptyViewSubtitleVariants = []
                libraryRoot.updateSections([])
            }
        }
        if let playlistsRoot {
            let playlists = Array(store.playlists.reversed())
            if playlists.isEmpty {
                playlistsRoot.emptyViewTitleVariants = [L("No playlists yet")]
                playlistsRoot.emptyViewSubtitleVariants = [
                    L("Create a playlist to import music or add songs from your library.")
                ]
                playlistsRoot.updateSections([])
            } else {
                playlistsRoot.emptyViewTitleVariants = []
                playlistsRoot.emptyViewSubtitleVariants = []
                let limit = CarPlayPager.itemLimit
                let rows: [CarPlayRow]
                if playlists.count <= limit {
                    rows = playlists.map(playlistRow)
                } else {
                    rows = playlistPageRows(playlists)
                }
                playlistsRoot.updateSections([CPListSection(items: rows.map { $0.makeItem() })])
            }
        }
    }

    private func libraryCategoryItems() -> [CPListItem] {
        let songs = CarPlayIcons.navigationItem(
            text: L("Songs"), detail: countedSongs(store.songs.count), symbol: "music.note")
        songs.handler = { [weak self] _, completion in
            completion()
            self?.showSongs()
        }
        let albums = CarPlayIcons.navigationItem(
            text: L("Albums"), detail: L("\(store.albums.count) Albums"), symbol: "square.stack")
        albums.handler = { [weak self] _, completion in
            completion()
            self?.showAlbums()
        }
        let artists = CarPlayIcons.navigationItem(
            text: L("Artists"), detail: L("\(store.artists.count) Artists"), symbol: "music.mic")
        artists.handler = { [weak self] _, completion in
            completion()
            self?.showArtists()
        }
        let folders = CarPlayIcons.navigationItem(
            text: L("Folders"), detail: L("\(store.folderRootItemCount) Folders"), symbol: "folder")
        folders.handler = { [weak self] _, completion in
            completion()
            self?.showFolders()
        }
        return [songs, albums, artists, folders]
    }

    private func playlistRow(_ playlist: Playlist) -> CarPlayRow {
        CarPlayRow { [weak self] in
            guard let self else { return CPListItem(text: playlist.name, detailText: nil) }
            let songs = self.store.songs(in: playlist)
            let item = CPListItem(
                text: playlist.name, detailText: countedSongs(songs.count),
                image: self.artworkLoader.defaultImage)
            item.accessoryType = .disclosureIndicator
            self.artworkLoader.loadPlaylistArtwork(playlist, songs: songs, into: item)
            item.handler = { [weak self] _, completion in
                completion()
                self?.showPlaylist(playlist)
            }
            return item
        }
    }

    private func playlistPageRows(_ playlists: [Playlist]) -> [CarPlayRow] {
        let limit = CarPlayPager.itemLimit
        let tree = CarPlayPageTree(count: playlists.count, leafSize: limit, branching: limit)
        return (0..<tree.topCount).map { index in
            playlistPageRow(tree: tree, playlists: playlists, level: tree.topLevel, index: index)
        }
    }

    private func playlistPageRow(
        tree: CarPlayPageTree, playlists: [Playlist], level: Int, index: Int
    ) -> CarPlayRow {
        let range = tree.itemRange(level: level, index: index)
        let rangeLabel = "\(range.lowerBound + 1)–\(range.upperBound)"
        let label = "\(L("Playlists")) \(rangeLabel)"
        return CarPlayRow { [weak self] in
            let item = CPListItem(text: label, detailText: nil)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                completion()
                guard let self else { return }
                if level == 0 {
                    let title = "\(L("Playlists")) \(rangeLabel)"
                    let rows = playlists[range].map(self.playlistRow)
                    self.push(CarPlayPager.listTemplate(title: title, rows: rows))
                } else {
                    let title = "\(L("Playlists")) \(rangeLabel)"
                    let children = tree.childRange(level: level, index: index).map { child in
                        self.playlistPageRow(
                            tree: tree, playlists: playlists, level: level - 1, index: child)
                    }
                    self.push(CarPlayPager.listTemplate(title: title, rows: children))
                }
            }
            return item
        }
    }

    // MARK: - Library pages

    private func showSongs() {
        let songs = store.songs
        let rows = songs.enumerated().map { index, song in
            makeSongRow(song: song, queue: songs, index: index, source: .allSongs)
        }
        push(
            CarPlayPager.template(
                title: L("Songs"), unit: L("Songs"), rows: rows,
                emptyTitle: L("No songs yet"), emptySubtitle: L("Import songs from Files to start listening."),
                push: { [weak self] in self?.push($0) }))
    }

    private func showAlbums() {
        let rows = store.albums.map { album in
            CarPlayRow { [weak self] in
                guard let self else { return CPListItem(text: album.name, detailText: album.artistName) }
                let item = CPListItem(
                    text: album.name, detailText: album.artistName, image: self.artworkLoader.defaultImage)
                item.accessoryType = .disclosureIndicator
                self.artworkLoader.loadSongArtwork(album.coverArt, into: item)
                item.handler = { [weak self] _, completion in
                    completion()
                    self?.showAlbum(album)
                }
                return item
            }
        }
        push(
            CarPlayPager.template(
                title: L("Albums"), unit: L("Albums"), rows: rows,
                emptyTitle: L("No albums yet"),
                emptySubtitle: L("Import songs from Files and they’ll appear here, grouped by album."),
                push: { [weak self] in self?.push($0) }))
    }

    private func showAlbum(_ album: Album) {
        let current = store.album(album.id) ?? album
        let songs = current.songs
        let source = PlaybackSource.album(current.id)
        push(
            CarPlayPager.template(
                title: current.name, unit: L("Songs"), actionRows: collectionActionRows(songs: songs, source: source),
                rows: songRows(songs, source: source), emptyTitle: L("No songs yet"),
                push: { [weak self] in self?.push($0) }))
    }

    private func showArtists() {
        let rows = store.artists.map { artist in
            CarPlayRow { [weak self] in
                guard let self else { return CPListItem(text: artist.name, detailText: nil) }
                let item = CPListItem(
                    text: artist.name, detailText: L("\(artist.albums.count) Albums"),
                    image: self.artworkLoader.defaultImage)
                item.accessoryType = .disclosureIndicator
                self.artworkLoader.loadSongArtwork(
                    self.store.artistCoverArt(for: artist), into: item)
                item.handler = { [weak self] _, completion in
                    completion()
                    self?.showArtist(artist)
                }
                return item
            }
        }
        push(
            CarPlayPager.template(
                title: L("Artists"), unit: L("Artists"), rows: rows,
                emptyTitle: L("No artists yet"), emptySubtitle: L("Artists appear here once you import their music."),
                push: { [weak self] in self?.push($0) }))
    }

    private func showArtist(_ artist: Artist) {
        let current = store.artist(artist.id) ?? artist
        let songs = store.songs(by: current)
        let source = PlaybackSource.artist(current.id)
        push(
            CarPlayPager.template(
                title: current.name, unit: L("Songs"), actionRows: collectionActionRows(songs: songs, source: source),
                rows: songRows(songs, source: source), emptyTitle: L("No songs yet"),
                push: { [weak self] in self?.push($0) }))
    }

    private func showPlaylist(_ playlist: Playlist) {
        guard let current = store.playlist(playlist.id) else { return }
        let songs = store.songs(in: current)
        let source = PlaybackSource.playlist(current.id)
        push(
            CarPlayPager.template(
                title: current.name, unit: L("Songs"), actionRows: collectionActionRows(songs: songs, source: source),
                rows: songRows(songs, source: source), emptyTitle: L("This playlist is empty"),
                emptySubtitle: L("Import audio files from Files or add songs from your library."),
                push: { [weak self] in self?.push($0) }))
    }

    private func showFolders() {
        let browser = CarPlayFolderBrowser(session: self)
        folderBrowser = browser
        push(browser.template)
    }

    private func songRows(_ songs: [Song], source: PlaybackSource) -> [CarPlayRow] {
        songs.enumerated().map { index, song in
            makeSongRow(song: song, queue: songs, index: index, source: source)
        }
    }

    private func collectionActionRows(songs: [Song], source: PlaybackSource) -> [CarPlayRow] {
        guard !songs.isEmpty else { return [] }
        return [
            actionRow(title: L("Play All"), symbol: "play.fill") { [weak self] in
                self?.playAll(songs, source: source)
            },
            actionRow(title: L("Shuffle"), symbol: "shuffle") { [weak self] in
                self?.shuffleAll(songs, source: source)
            },
        ]
    }

    func actionRow(title: String, symbol: String, action: @escaping () -> Void) -> CarPlayRow {
        CarPlayRow {
            let item = CPListItem(text: title, detailText: nil, image: CarPlayIcons.symbol(symbol, pointSize: 18))
            item.handler = { _, completion in
                completion()
                action()
            }
            return item
        }
    }

    func makeSongRow(song: Song, queue: [Song], index: Int, source: PlaybackSource?) -> CarPlayRow {
        CarPlayRow { [weak self] in
            guard let self else { return CPListItem(text: song.title, detailText: song.artistName) }
            let item = CPListItem(text: song.title, detailText: song.artistName, image: self.artworkLoader.defaultImage)
            item.playingIndicatorLocation = .trailing
            self.markers.append(Marker(item: item, songID: song.id, queueIndex: nil))
            item.isPlaying = self.isCurrent(songID: song.id, queueIndex: nil)
            self.artworkLoader.loadSongArtwork(song.coverArt, into: item)
            item.handler = { [weak self] _, completion in
                guard let self else { completion(); return }
                self.player.playRow(queue, at: index, source: source)
                completion()
                self.showNowPlaying()
            }
            return item
        }
    }

    func playAll(_ songs: [Song], source: PlaybackSource) {
        guard !songs.isEmpty else { return }
        player.play(songs, at: 0, shuffle: false, source: source)
        showNowPlaying()
    }

    func shuffleAll(_ songs: [Song], source: PlaybackSource) {
        guard !songs.isEmpty else { return }
        player.shuffle(songs, source: source)
        showNowPlaying()
    }

    func playRow(_ songs: [Song], at index: Int, source: PlaybackSource) {
        guard songs.indices.contains(index) else { return }
        player.playRow(songs, at: index, source: source)
        showNowPlaying()
    }

    // MARK: - Up Next

    private func makeQueueTemplate() -> CPListTemplate {
        let queue = player.queue
        let rows = queue.songs.enumerated().map { index, song in queueRow(song: song, index: index) }
        upNextSongs = queue.songs.map(\.id)
        return CarPlayPager.template(
            title: L("Queue"), unit: L("Songs"), rows: rows, emptyTitle: L("No songs in this list"),
            push: { [weak self] in self?.push($0) })
    }

    private func showQueue() {
        guard interfaceController.topTemplate !== upNextTemplate || upNextTemplate == nil else { return }
        let template = makeQueueTemplate()
        upNextTemplate = template
        let nowPlaying = CPNowPlayingTemplate.shared
        let stack = interfaceController.templates
        if stack.count >= Self.maximumTemplateDepth {
            let target = stack[max(0, Self.maximumTemplateDepth - 3)]
            interfaceController.pop(to: target, animated: false) { [weak self] _, _ in
                guard let self else { return }
                if !self.interfaceController.templates.contains(where: { $0 === nowPlaying }) {
                    self.interfaceController.pushTemplate(nowPlaying, animated: false, completion: nil)
                }
                self.interfaceController.pushTemplate(template, animated: true, completion: nil)
            }
        } else {
            interfaceController.pushTemplate(template, animated: true, completion: nil)
        }
    }

    /// Keeps an open Up Next list in step with playback without rebuilding it for a mere index change.
    private func refreshUpNext() {
        guard let template = upNextTemplate, interfaceController.topTemplate === template else { return }
        let songs = player.queue.songs
        let ids = songs.map(\.id)
        guard ids != upNextSongs else { return }
        upNextSongs = ids
        let limit = CarPlayPager.itemLimit
        if songs.count <= limit {
            let rows = songs.enumerated().map { index, song in queueRow(song: song, index: index) }
            template.emptyViewTitleVariants = [L("No songs in this list")]
            template.emptyViewSubtitleVariants = []
            template.updateSections(songs.isEmpty ? [] : [CPListSection(items: rows.map { $0.makeItem() })])
        } else {
            let replacement = makeQueueTemplate()
            upNextTemplate = replacement
            interfaceController.popTemplate(animated: false) { [weak self] _, _ in
                self?.interfaceController.pushTemplate(replacement, animated: false, completion: nil)
            }
        }
    }

    private func queueRow(song: Song, index: Int) -> CarPlayRow {
        CarPlayRow { [weak self] in
            guard let self else { return CPListItem(text: song.title, detailText: song.artistName) }
            let item = CPListItem(text: song.title, detailText: song.artistName, image: self.artworkLoader.defaultImage)
            item.playingIndicatorLocation = .trailing
            self.markers.append(Marker(item: item, songID: song.id, queueIndex: index))
            item.isPlaying = self.isCurrent(songID: song.id, queueIndex: index)
            self.artworkLoader.loadSongArtwork(song.coverArt, into: item)
            item.handler = { [weak self] _, completion in
                guard let self else { completion(); return }
                let songs = self.player.queue.songs
                let target: Int?
                if songs.indices.contains(index), songs[index].id == song.id {
                    target = index
                } else {
                    target = songs.firstIndex { $0.id == song.id }
                }
                if let target { self.player.select(target) }
                completion()
                let nowPlaying = CPNowPlayingTemplate.shared
                if self.interfaceController.templates.contains(where: { $0 === nowPlaying }) {
                    self.interfaceController.pop(to: nowPlaying, animated: true, completion: nil)
                }
            }
            return item
        }
    }

    // MARK: - Navigation

    private func showNowPlaying() {
        let nowPlaying = CPNowPlayingTemplate.shared
        let stack = interfaceController.templates
        if let existing = stack.firstIndex(where: { $0 === nowPlaying }) {
            if existing != stack.count - 1 {
                interfaceController.pop(to: nowPlaying, animated: true, completion: nil)
            }
            return
        }
        push(nowPlaying)
    }

    func push(_ template: CPTemplate) {
        let stack = interfaceController.templates
        if stack.count >= Self.maximumTemplateDepth {
            let keep = Self.maximumTemplateDepth - 1
            let target = stack[keep - 1]
            interfaceController.pop(to: target, animated: false) { [weak self] _, _ in
                self?.interfaceController.pushTemplate(template, animated: true, completion: nil)
            }
        } else {
            interfaceController.pushTemplate(template, animated: true, completion: nil)
        }
    }
}

extension CarPlaySession: CPNowPlayingTemplateObserver {
    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor [weak self] in
            self?.showQueue()
        }
    }
}
