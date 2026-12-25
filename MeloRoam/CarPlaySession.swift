import CarPlay
import Combine
import Observation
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
    private weak var upNextTemplate: CPListTemplate?
    private var upNextSongs: [Song] = []

    private enum ListSource: Equatable {
        case playlists, albums, artists, queue
        case songs(PlaybackSource)
    }

    private struct OpenList {
        weak var template: CPListTemplate?
        let source: ListSource
        let page: CarPlayPageTree.Node?
    }
    private var openLists: [OpenList] = []
    private var isConnected = false

    private struct Marker {
        weak var item: CPListItem?
        let songID: String
        let queueIndex: Int?
    }
    private var markers: [Marker] = []
    private var cancellables = Set<AnyCancellable>()
    private var connectionID = UUID()
    private var connectTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?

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
        connectionID = UUID()
        configureNowPlayingTemplate()

        let library = makeLibraryRoot()
        let playlists = makePlaylistsRoot()
        libraryRoot = library
        playlistsRoot = playlists
        let tabs = CPTabBarTemplate(templates: [library, playlists])
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)

        observePlayback()
        observeStore()
        refreshRoots()

        connectTask = Task { [store] in await store.launch() }
    }

    func disconnect() {
        guard isConnected else { return }
        isConnected = false
        connectTask?.cancel()
        connectTask = nil
        playbackTask?.cancel()
        playbackTask = nil
        openLists.removeAll()
        libraryRoot = nil
        playlistsRoot = nil
        cancellables.removeAll()
        CPNowPlayingTemplate.shared.remove(self)
        artworkLoader.cancelPendingLoads()
        markers.removeAll()
        folderBrowser = nil
        upNextTemplate = nil
        upNextSongs = []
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
        guard isConnected else { return }
        refreshPlayingMarkers()
        guard openLists.contains(where: { $0.source == .queue && $0.template != nil }) else {
            upNextSongs = []
            return
        }
        guard upNextSongs != player.queue.songs else { return }
        refreshLists(queueOnly: true)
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

    /// Observe published results, not just the start of an asynchronous catalog rebuild.
    /// Observation fires before mutation. Re-arm on the main actor after the whole batch lands.
    private func observeStore() {
        let token = connectionID
        withObservationTracking {
            _ = store.isLibraryLoaded
            _ = store.songs
            _ = store.albums
            _ = store.artists
            _ = store.folderRoots
            _ = store.playlists
            _ = store.favorites
            _ = store.playlistsLocked
            _ = store.appLanguage
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isConnected, self.connectionID == token else { return }
                self.observeStore()
                self.refreshRoots()
                self.refreshLists(queueOnly: false)
                self.folderBrowser?.refresh()
                self.refreshPlayingMarkers()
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
        libraryRoot?.tabTitle = L("Library")
        playlistsRoot?.tabTitle = L("Playlists")
        CPNowPlayingTemplate.shared.upNextTitle = L("Up next")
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
        if let playlistsRoot { render(playlistsRoot, source: .playlists, page: nil) }
    }

    private func libraryCategoryItems() -> [CPListItem] {
        let songs = CarPlayIcons.navigationItem(
            text: L("Songs"), detail: countedSongs(store.songs.count), symbol: "music.note")
        songs.handler = { [weak self] _, completion in
            completion()
            self?.showList(.songs(.allSongs))
        }
        let albums = CarPlayIcons.navigationItem(
            text: L("Albums"), detail: L("\(store.albums.count) Albums"), symbol: "square.stack")
        albums.handler = { [weak self] _, completion in
            completion()
            self?.showList(.albums)
        }
        let artists = CarPlayIcons.navigationItem(
            text: L("Artists"), detail: L("\(store.artists.count) Artists"), symbol: "music.mic")
        artists.handler = { [weak self] _, completion in
            completion()
            self?.showList(.artists)
        }
        let folders = CarPlayIcons.navigationItem(
            text: L("Folders"), detail: L("\(store.folderRootItemCount) Folders"), symbol: "folder")
        folders.handler = { [weak self] _, completion in
            completion()
            self?.showFolders()
        }
        return [songs, albums, artists, folders]
    }

    // MARK: - Live library and queue pages

    private func refreshLists(queueOnly: Bool) {
        openLists.removeAll { $0.template == nil }
        for list in openLists where !queueOnly || list.source == .queue {
            if let template = list.template { render(template, source: list.source, page: list.page) }
        }
        if !openLists.contains(where: { $0.source == .queue }) { upNextSongs = [] }
    }

    private func showList(_ source: ListSource, page: CarPlayPageTree.Node? = nil) {
        guard isConnected else { return }
        push(makeList(source, page: page))
    }

    private func makeList(_ source: ListSource, page: CarPlayPageTree.Node?) -> CPListTemplate {
        let title: String
        switch source {
        case .playlists, .songs(.playlist): title = L("Playlists")
        case .albums: title = L("Albums")
        case .artists: title = L("Artists")
        case .songs(.album(let id)): title = store.album(id)?.name ?? L("Albums")
        case .songs(.artist(let id)): title = store.artist(id)?.name ?? L("Artists")
        case .songs: title = L("Songs")
        case .queue: title = L("Queue")
        }
        let template = CPListTemplate(title: title, sections: [])
        openLists.removeAll { $0.template == nil }
        openLists.append(OpenList(template: template, source: source, page: page))
        render(template, source: source, page: page)
        return template
    }

    private func render(_ template: CPListTemplate, source: ListSource, page: CarPlayPageTree.Node?) {
        let open: (CarPlayPageTree.Node) -> Void = { [weak self] node in
            self?.showList(source, page: node)
        }
        switch source {
        case .playlists:
            let playlists = store.playlists + [store.favorites].compactMap { $0 }
            CarPlayPager.update(
                template, page: page, unit: L("Playlists"), count: playlists.count,
                emptyTitle: L("No playlists yet"),
                emptySubtitle: L("Create a playlist to import music or add songs from your library."),
                row: { self.playlistRow(playlists[playlists.count - 1 - $0]) }, open: open)
        case .albums:
            let albums = store.albums
            CarPlayPager.update(
                template, page: page, unit: L("Albums"), count: albums.count,
                emptyTitle: L("No albums yet"),
                emptySubtitle: L("Import songs from Files and they’ll appear here, grouped by album."),
                row: { index in
                    let album = albums[index]
                    return self.collectionRow(
                        .album(album.id), title: album.name, detail: album.artistName, cover: album.coverArt)
                }, open: open)
        case .artists:
            let artists = store.artists
            CarPlayPager.update(
                template, page: page, unit: L("Artists"), count: artists.count,
                emptyTitle: L("No artists yet"),
                emptySubtitle: L("Artists appear here once you import their music."),
                row: { index in
                    let artist = artists[index]
                    return self.collectionRow(
                        .artist(artist.id), title: artist.name, detail: L("\(artist.albums.count) Albums"),
                        cover: self.store.artistCoverArt(for: artist))
                }, open: open)
        case .songs(let origin):
            let songs = store.playbackSongs(for: origin) ?? []
            var header: String?
            var emptyTitle = L("No songs yet")
            var emptySubtitle: String?
            if case .playlist(let id) = origin {
                header = id == PlaylistCollection.favoritesID ? L("Favorites") : store.playlist(id)?.name
                emptyTitle = header == nil ? L("Playlist deleted") : L("This playlist is empty")
                emptySubtitle = header
            } else if origin == .allSongs {
                emptySubtitle = L("Import songs from Files to start listening.")
            }
            CarPlayPager.update(
                template, page: page, unit: L("Songs"), count: songs.count,
                actions: origin == .allSongs ? [] : collectionActionRows(source: origin),
                header: header, emptyTitle: emptyTitle, emptySubtitle: emptySubtitle,
                row: { self.makeSongRow(song: songs[$0], source: origin) }, open: open)
        case .queue:
            let songs = player.queue.songs
            upNextSongs = songs
            CarPlayPager.update(
                template, page: page, unit: L("Songs"), count: songs.count,
                emptyTitle: L("No songs in this list"),
                row: { self.queueRow(song: songs[$0], index: $0) }, open: open)
        }
    }

    private func collectionRow(
        _ source: PlaybackSource, title: String, detail: String, cover: String? = nil
    ) -> CarPlayRow {
        CarPlayRow { [weak self] in
            let item = CPListItem(text: title, detailText: detail, image: self?.artworkLoader.defaultImage)
            item.accessoryType = .disclosureIndicator
            self?.artworkLoader.loadSongArtwork(cover, into: item)
            item.handler = { [weak self] _, completion in
                completion()
                self?.showList(.songs(source))
            }
            return item
        }
    }

    private func playlistRow(_ playlist: Playlist) -> CarPlayRow {
        CarPlayRow { [weak self] in
            guard let self else { return CPListItem(text: playlist.name, detailText: nil) }
            let songs = self.store.songs(in: playlist)
            let item = self.collectionRow(
                .playlist(playlist.id), title: playlist.id == PlaylistCollection.favoritesID ? L("Favorites") : playlist.name,
                detail: countedSongs(songs.count)).makeItem()
            self.artworkLoader.loadPlaylistArtwork(playlist, songs: songs, into: item)
            return item
        }
    }

    private func showFolders() {
        guard isConnected else { return }
        let browser = CarPlayFolderBrowser(session: self)
        folderBrowser = browser
        push(browser.template)
    }

    func collectionActionRows(source: PlaybackSource) -> [CarPlayRow] {
        [
            actionRow(title: L("Play All"), symbol: "play.fill") { [weak self] in
                self?.play(source, shuffle: false)
            },
            actionRow(title: L("Shuffle"), symbol: "shuffle") { [weak self] in
                self?.play(source, shuffle: true)
            },
        ]
    }

    private func actionRow(title: String, symbol: String, action: @escaping () -> Void) -> CarPlayRow {
        CarPlayRow {
            let item = CPListItem(text: title, detailText: nil, image: CarPlayIcons.symbol(symbol, pointSize: 18))
            item.handler = { _, completion in
                completion()
                action()
            }
            return item
        }
    }

    func makeSongRow(song: Song, source: PlaybackSource) -> CarPlayRow {
        CarPlayRow { [weak self] in
            guard let self else { return CPListItem(text: song.title, detailText: song.artistName) }
            let item = CPListItem(text: song.title, detailText: song.artistName, image: self.artworkLoader.defaultImage)
            item.playingIndicatorLocation = .trailing
            self.markers.append(Marker(item: item, songID: song.id, queueIndex: nil))
            item.isPlaying = self.isCurrent(songID: song.id, queueIndex: nil)
            self.artworkLoader.loadSongArtwork(song.coverArt, into: item)
            item.handler = { [weak self] _, completion in
                completion()
                self?.play(source, songID: song.id)
            }
            return item
        }
    }

    /// A tap can arrive from an old row between a phone edit and the next template update.
    /// Resolve by identity after any in-flight catalog build, never by a captured array index.
    private func play(_ source: PlaybackSource, songID: String? = nil, shuffle: Bool = false) {
        guard isConnected else { return }
        let token = connectionID
        playbackTask?.cancel()
        playbackTask = Task { @MainActor [weak self, store] in
            await store.waitForCatalogUpdate()
            guard !Task.isCancelled, let self, self.isConnected, self.connectionID == token,
                let songs = store.playbackSongs(for: source), !songs.isEmpty
            else { return }
            if let songID {
                guard let index = songs.firstIndex(where: { $0.id == songID }) else { return }
                self.player.playRow(songs, at: index, source: source)
            } else if shuffle {
                self.player.shuffle(songs, source: source)
            } else {
                self.player.play(songs, at: 0, shuffle: false, source: source)
            }
            self.showNowPlaying()
        }
    }

    // MARK: - Up Next

    private func showQueue() {
        guard isConnected else { return }
        guard interfaceController.topTemplate !== upNextTemplate || upNextTemplate == nil else { return }
        let template = makeList(.queue, page: nil)
        upNextTemplate = template
        let nowPlaying = CPNowPlayingTemplate.shared
        let stack = interfaceController.templates
        if stack.count >= Self.maximumTemplateDepth {
            let target = stack[max(0, Self.maximumTemplateDepth - 3)]
            let token = connectionID
            interfaceController.pop(to: target, animated: false) { [weak self] success, _ in
                guard success else { return }
                guard let self, self.isConnected, self.connectionID == token else { return }
                if !self.interfaceController.templates.contains(where: { $0 === nowPlaying }) {
                    self.interfaceController.pushTemplate(nowPlaying, animated: false, completion: nil)
                }
                self.interfaceController.pushTemplate(template, animated: true, completion: nil)
            }
        } else {
            interfaceController.pushTemplate(template, animated: true, completion: nil)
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
                guard let target, self.isConnected else { completion(); return }
                self.playbackTask?.cancel()
                self.player.select(target)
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
        guard isConnected else { return }
        let stack = interfaceController.templates
        if stack.count >= Self.maximumTemplateDepth {
            let keep = Self.maximumTemplateDepth - 1
            let target = stack[keep - 1]
            let token = connectionID
            interfaceController.pop(to: target, animated: false) { [weak self] success, _ in
                guard success else { return }
                guard let self, self.isConnected, self.connectionID == token else { return }
                self.interfaceController.pushTemplate(template, animated: true, completion: nil)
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
