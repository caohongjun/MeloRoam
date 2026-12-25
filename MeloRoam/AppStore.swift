import SwiftUI
import Observation
import MeloRoamCore

struct ImportFileSource {
    let url: URL
    var originalFilename: String?
}

/// A directory in the Folders browser. `unsorted` is virtual and not persisted.
enum FolderDestination: Hashable, Sendable {
    case folder(String)
    case unsorted

    var sourceID: String {
        switch self {
        case .folder(let id): id
        case .unsorted: LibraryFolder.unsortedID
        }
    }
}

private struct FolderImportItem: Sendable {
    let url: URL
    let relativePath: String
    let fileSize: Int?
}

private struct FolderScanOutcome: Sendable {
    let items: [FolderImportItem]
    let warnings: [String]
}

/// A snapshot of this import, independent of subsequent imports and the library's sort order.
struct ImportReceipt: Identifiable {
    /// Own a picker copy while awaiting a retry or a quota decision.
    final class HeldFile {
        private let source: ImportFileSource
        let playlistID: String?
        private var ownsCopy: Bool

        init(source: ImportFileSource, playlistID: String?) {
            self.source = source
            self.playlistID = playlistID
            ownsCopy = LocalMusicLibrary.isAppOwnedTemporary(source.url)
        }

        func takeSource() -> ImportFileSource {
            ownsCopy = false
            return source
        }

        deinit {
            if ownsCopy { try? FileManager.default.removeItem(at: source.url) }
        }
    }

    let id = UUID()
    let songIDs: [String]
    var failedFiles: [HeldFile] = []
    var organize = false
}

struct FolderRemovalRequest {
    let name: String
    let plan: LibraryRemoval
}

struct NewPlaylistRequest {
    let songs: [Song]
    /// Filled into the naming prompt, e.g. the library folder being added.
    var suggestedName: String = ""
    let onCreated: (@MainActor (Playlist) -> Void)?
}

@MainActor
@Observable
final class AppStore {
    /// Shared by the phone UI and the CarPlay scene, so both always use one library and one player.
    static let shared = AppStore()

    private(set) var library: LocalMusicLibrary?
    /// Bumped only when the visible catalog's songs change, so search refreshes for real content
    /// changes instead of every library reload.
    private(set) var searchRevision = 0
    private(set) var lyricsRevision = 0
    /// Bumped only when cached artwork files are invalidated (tag/cover rereads), so adding a track
    /// doesn't re-run `.task` on every visible `ArtworkView`.
    private(set) var artworkRevision = UUID()
    private(set) var albums: [Album] = []
    /// The newest albums, for the Library tab.
    private(set) var recentAlbums: [Album] = []
    private(set) var artists: [Artist] = []
    private(set) var songs: [Song] = []
    private(set) var totalSongsDuration = 0
    private(set) var albumOrder =
        AlbumOrder(rawValue: UserDefaults.standard.string(forKey: "albumOrder") ?? "") ?? .newest
    private(set) var albumSortReversed = UserDefaults.standard.bool(forKey: "albumSortReversed")

    func selectAlbumOrder(_ order: AlbumOrder) {
        albumSortReversed = albumOrder == order && !albumSortReversed
        albumOrder = order
        UserDefaults.standard.set(order.rawValue, forKey: "albumOrder")
        UserDefaults.standard.set(albumSortReversed, forKey: "albumSortReversed")
        updateAlbumOrder()
    }

    private func updateAlbumOrder() {
        let ordered = albumOrder == .newest ? catalog.newestAlbums : catalog.albums
        albums = albumSortReversed ? Array(ordered.reversed()) : ordered
    }

    private(set) var songOrder =
        SongSortOrder(rawValue: UserDefaults.standard.string(forKey: "songSortOrder") ?? "") ?? .recentlyAdded
    private(set) var songSortReversed = UserDefaults.standard.bool(forKey: "songSortReversed")

    func selectSongOrder(_ order: SongSortOrder) {
        songSortReversed = songOrder == order && !songSortReversed
        songOrder = order
        UserDefaults.standard.set(order.rawValue, forKey: "songSortOrder")
        UserDefaults.standard.set(songSortReversed, forKey: "songSortReversed")
        refreshSongOrder()
    }

    var notice: String? {
        didSet {
            noticeImport = nil
            reviewPromptBlockingStateDidChange()
        }
    }
    private(set) var noticeImport: ImportReceipt?
    var presentedImport: ImportReceipt? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    var noticeUpgradeReason: ProUpgradeReason?
    private(set) var noticeBatchID: UUID?
    var networkAccessPrompt: NetworkAccessPrompt? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    private var allowsLinkedFolderAccess = UserDefaults.standard.bool(forKey: "allowsLinkedFolderAccess") {
        didSet {
            UserDefaults.standard.set(allowsLinkedFolderAccess, forKey: "allowsLinkedFolderAccess")
            library?.allowsLinkedFolderAccess = allowsLinkedFolderAccess
        }
    }
    /// The playlist an import was started from, so the new songs land there without asking.
    var importPlaylistID: String?
    var backgroundQuotaWarning: String?
    var importMode: MusicImportMode? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    private(set) var importing = false
    private(set) var refreshingMetadata = false
    private(set) var refreshingLibrary = false
    private(set) var reviewingDuplicates = false
    private(set) var duplicateGroups: [[LocalTrack]] = []
    /// Same song in different files (e.g. retagged); only removed when the user picks copies.
    private(set) var similarGroups: [[LocalTrack]] = []
    private(set) var duplicateWarnings: [String] = []
    private(set) var duplicateProgress = ""
    private(set) var duplicateResult: String?
    private(set) var duplicateScanFailed = false
    private(set) var removingDuplicates = false
    private(set) var savingBatch = false
    var libraryBusy: Bool { savingBatch || importing || refreshingMetadata || refreshingLibrary || reviewingDuplicates }
    private(set) var importProgress = ""
    /// False while only a background rescan of linked folders runs, which shows no banner.
    private(set) var importShowsProgress = false
    private struct ImportSummary {
        var addedIDs: [String] = []
        var added: Int { addedIDs.count }
        var failedFiles: [ImportReceipt.HeldFile] = []
        /// New and reused library IDs in picker order.
        var resolvedIDs: [String] = []
        var duplicates = 0
        var quotaSkipped = 0
        var deferredID: UUID?
        var missing = 0
        var moved = 0
        var downloading = 0
        var failures: [String] = []
        var changedLibrary: Bool { added > 0 || missing > 0 || moved > 0 }
        mutating func merge(_ other: ImportSummary) {
            addedIDs += other.addedIDs
            failedFiles += other.failedFiles
            duplicates += other.duplicates
            quotaSkipped += other.quotaSkipped
            if let id = other.deferredID { deferredID = id }
            missing += other.missing
            moved += other.moved
            downloading += other.downloading
            failures += other.failures
        }
    }
    private struct FolderImportResult {
        var summary: ImportSummary
        let emptyMessage: String
    }
    private enum ImportSelection {
        case files([ImportFileSource], playlistID: String?)
        /// Links a folder, or reconnects the linked folder with the given ID.
        case link(URL, replacing: String?)
        /// Rescans a linked folder. Quiet rescans (at launch) only report through the library.
        case sync(String, quiet: Bool)
        /// Copies a picked folder's supported audio files, including subfolders, into the library and indexes its tree.
        case folder(URL, playlistID: String?)
        /// Imports audio files staged by the Share Extension inside the shared App Group container.
        case sharedQueue
    }
    /// Set before showing the folder picker to reconnect a linked folder instead of adding one.
    var reconnectingFolderID: String?
    private var pendingImports: [ImportSelection] = []

    // Session-only. Each selection retains its original destination and picker order.
    struct DeferredImport: Identifiable {
        let id = UUID()
        let files: [ImportReceipt.HeldFile]
        let playlistID: String?
    }
    private(set) var deferredImports: [DeferredImport] = []
    @ObservationIgnored var pausedCloudImports: [CloudProvider: CloudImportViewModel] = [:]
    @ObservationIgnored var pausedAppleImport: AppleMusicImportViewModel?
    @ObservationIgnored var pausedURLImport: URLImportViewModel?
    private let playlistLibrary: PlaylistLibrary
    private(set) var playlistsLocked = false
    var hasPlaylistBackup: Bool { playlistLibrary.hasBackup }
    let legacyFavorites = LibraryLocations.legacyFavorites
    private(set) var playlists: [Playlist] = [] {
        didSet { cachedPlaylistNames = nil }
    }
    private(set) var favorites: Playlist?
    private(set) var favoriteIDs: Set<String> = []
    private var dailyMix = PlaybackStorage.read(DailyMix.self, from: LibraryLocations.dailyMix)

    @ObservationIgnored private var cachedPlaylistNames: [String: [String]]?
    var playlistNamesBySong: [String: [String]] {
        _ = playlists // Observe playlist edits even on cache hits.
        if let cachedPlaylistNames { return cachedPlaylistNames }
        let names = PlaylistCollection(playlists: playlists).namesBySong
        cachedPlaylistNames = names
        return names
    }
    var newPlaylistRequest: NewPlaylistRequest? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    private(set) var playCounts =
        (try? Data(contentsOf: LibraryLocations.counts))
        .flatMap { try? JSONDecoder().decode(PlayCounts.self, from: $0) } ?? PlayCounts()
    var mostPlayedSongCount: Int {
        let counts = playCounts
        return catalog.songs.count { counts[$0.id] > 0 }
    }
    var mostPlayedSongs: [Song] { playCounts.ranked(in: catalog.songsByID) }
    var recentlyAddedSongs: [Song] { catalog.recentlyAdded }

    private(set) var recentlyPlayed = RecentlyPlayedHistory()
    @ObservationIgnored private var recentlyPlayedDirty = false
    @ObservationIgnored private var recentlyPlayedSaveTask: Task<Void, Never>?
    /// A page the player asked to open. The current tab pushes it once the player has closed.
    var pageRequest: LibraryPage?
    var songShareRequest: Song? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    /// A song waiting for the user to confirm "Remove from MeloRoam".
    var songRemovalRequest: Song? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    /// A library folder waiting for the user to confirm "Remove from MeloRoam".
    var folderRemovalRequest: FolderRemovalRequest? {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    /// Screen-space bounds of the "…" button that opened the removal confirmation,
    /// so the popover can point back at it.
    var removalAnchor: CGRect = .zero
    /// Screen-space bounds of the control that opened the playlist import choices.
    var playlistImportAnchor: CGRect = .zero
    /// True while one of the pushed import flow pages (URL, Wi-Fi, Apple Music, cloud) is open.
    private(set) var importPageVisible = false {
        didSet { reviewPromptBlockingStateDidChange() }
    }
    /// Bumped whenever `refreshLibrary` reads the index, for views that read it directly.
    private(set) var libraryRevision = 0
    /// The library grouped and sorted for its pages, with songs and albums by ID so pages and
    /// playlists don't search the whole library.
    private var catalog = LibraryCatalog()
    /// False until the library has been read, which happens off the main thread after launch.
    private(set) var isLibraryLoaded = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    let player: PlayerStore
    let artwork: ArtworkCache
    let appearance = ArtworkAppearance()
    let pro = ProEntitlementStore()
    private let reviewPrompt = ReviewPromptCoordinator()
    @ObservationIgnored private var reviewPromptEvaluationTask: Task<Void, Never>?
    /// Set by full-bleed detail pages (such as Equalizer) that hide the bottom navigation bar.
    var hidesBottomControls = false

    private static let audioEffectsKey = "audioEffectsConfiguration"
    var audioEffects: AudioEffectsConfiguration {
        didSet {
            if coalescesAudioEffectPersistence {
                scheduleAudioEffectsPersistence()
            } else {
                cancelScheduledAudioEffectsPersistence()
                persistAudioEffects()
            }
            syncAudioEffectsToPlayer()
        }
    }
    @ObservationIgnored private var coalescesAudioEffectPersistence = false
    @ObservationIgnored private var audioEffectsPersistenceTask: Task<Void, Never>?
    @ObservationIgnored private var audioEffectsPersistencePending = false

    private var hasActiveModal: Bool {
        notice != nil
            || networkAccessPrompt != nil
            || pro.paywallContext != nil
            || newPlaylistRequest != nil
            || songRemovalRequest != nil
            || folderRemovalRequest != nil
            || songShareRequest != nil
            || importMode != nil
            || presentedImport != nil
    }

    private var isReviewPromptBlocked: Bool { hasActiveModal || importPageVisible }

    var selectedPlayerStyle =
        PlayerStyleOption(rawValue: UserDefaults.standard.string(forKey: "playerStyle") ?? "") ?? .classic
    {
        didSet { UserDefaults.standard.set(selectedPlayerStyle.rawValue, forKey: "playerStyle") }
    }
    var selectedColorTheme =
        AppColorThemeOption(rawValue: UserDefaults.standard.string(forKey: "colorTheme") ?? "") ?? .systemDefault
    {
        didSet {
            UserDefaults.standard.set(selectedColorTheme.rawValue, forKey: "colorTheme")
            syncSharedPreferences()
        }
    }
    var appLanguage: AppLanguage = AppLanguage.current {
        didSet {
            AppLanguage.setCurrent(appLanguage)
            player.syncFavoriteCommand()
            UserDefaults(suiteName: ShareImportConstants.appGroupID)?
                .set(appLanguage.rawValue, forKey: ShareImportConstants.SharedDefaultsKey.appLanguage)
        }
    }

    var effectivePlayerStyle: PlayerStyleOption {
        FeatureAccessPolicy.effectivePlayerStyle(selected: selectedPlayerStyle, status: pro.status)
    }
    var effectiveColorTheme: AppColorThemeOption {
        FeatureAccessPolicy.effectiveColorTheme(selected: selectedColorTheme, status: pro.status)
    }

    init() {
        let artwork = ArtworkCache()
        self.artwork = artwork
        self.player = PlayerStore(artwork: artwork)
        self.audioEffects =
            UserDefaults.standard.data(forKey: Self.audioEffectsKey)
            .flatMap { try? JSONDecoder().decode(AudioEffectsConfiguration.self, from: $0) }
            ?? AudioEffectsConfiguration()
        // Earlier versions kept these beside the music, where Files showed them.
        do { try LibraryLocations.moveSavedData() } catch {
            notice = L("MeloRoam’s folders couldn’t be set up: \(error.localizedDescription)")
        }
        let playlistLibrary = PlaylistLibrary()
        self.playlistLibrary = playlistLibrary
        publishPlaylists()
        if let error = playlistLibrary.loadError {
            playlistsLocked = true
            notice = L("Your playlists couldn’t be read: \(error.localizedDescription)")
        }
        recentlyPlayed =
            (try? Data(contentsOf: LibraryLocations.recentlyPlayed)).flatMap {
                try? JSONDecoder().decode(RecentlyPlayedHistory.self, from: $0)
            } ?? RecentlyPlayedHistory()
        player.favoriteStatus = { [weak self] id in
            guard let self, !playlistsLocked else { return nil }
            return favoriteIDs.contains(id)
        }
        player.onFavoriteChange = { [weak self] song, selected in
            guard let self, !playlistsLocked else { return }
            setFavorite(selected, songs: [song])
        }
        self.player.onValidPlay = { [weak self] song in
            guard let self else { return }
            playCounts.record(song.id)
            PlaybackStorage.save(playCounts, to: LibraryLocations.counts)
        }
        self.player.onTrackStartedPlaying = { [weak self] song in
            self?.recordRecentlyPlayed(song)
        }
        self.player.onTrackCompletedNaturally = { [weak self] _ in
            guard let self else { return }
            self.reviewPrompt.noteNaturalTrackCompletion()
            self.scheduleReviewPromptEvaluation()
        }
        self.player.onLinkedFolderAccessRequired = { [weak self] retry in
            self?.withLinkedFolderAccess(retry)
        }
        self.pro.onStatusChanged = { [weak self] in
            self?.syncAudioEffectsToPlayer()
            self?.syncSharedPreferences()
        }
        syncAudioEffectsToPlayer()
        syncSharedPreferences()
        // Reading a large library takes a moment, so the first screen doesn't wait for it.
        loading = Task { await loadLibrary() }
    }

    private func syncSharedPreferences() {
        player.artworkTheme = effectiveColorTheme
        guard let shared = UserDefaults(suiteName: ShareImportConstants.appGroupID) else { return }
        shared.set(effectiveColorTheme.rawValue, forKey: ShareImportConstants.SharedDefaultsKey.colorTheme)
        shared.set(appLanguage.rawValue, forKey: ShareImportConstants.SharedDefaultsKey.appLanguage)
    }

    // MARK: Review Prompt

    /// Records a qualifying user action and waits for the next clean foreground gap if a modal,
    /// import flow page or background transition currently blocks presentation.
    private func noteReviewPromptTrigger(_ source: ReviewPromptCoordinator.TriggerSource) {
        reviewPrompt.noteTrigger(source)
        scheduleReviewPromptEvaluation()
    }

    private func reviewPromptBlockingStateDidChange() {
        scheduleReviewPromptEvaluation()
    }

    func setImportPageVisible(_ visible: Bool) {
        guard importPageVisible != visible else { return }
        importPageVisible = visible
    }

    func reviewPromptAppBecameActive() {
        scheduleReviewPromptEvaluation()
    }

    func reviewPromptAppEnteredBackground() {
        reviewPromptEvaluationTask?.cancel()
        reviewPromptEvaluationTask = nil
        reviewPrompt.discardPending()
    }

    /// Called when a sheet, alert or other blocking presentation has been dismissed.
    func reviewPromptInteractionEnded() {
        scheduleReviewPromptEvaluation()
    }

    private func scheduleReviewPromptEvaluation(after delay: Duration = .milliseconds(300)) {
        guard reviewPrompt.hasPendingTrigger else { return }
        reviewPromptEvaluationTask?.cancel()
        reviewPromptEvaluationTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            if self.reviewPrompt.evaluate(hasAppModal: self.isReviewPromptBlocked, now: Date()) {
                self.reviewPromptEvaluationTask = nil
                // Presentation controllers can linger during a dismissal animation; check again.
                self.scheduleReviewPromptEvaluation(after: .milliseconds(500))
            }
        }
    }

    // MARK: Library

    /// Reads the library and sorts it for its pages off the main thread.
    private func loadLibrary() async {
        let order = songOrder, reversed = songSortReversed
        do {
            let (stored, catalog) = try await Task.detached(priority: .userInitiated) {
                let stored = try LocalMusicLibrary.read()
                return (stored, LibraryCatalog(index: stored.index, songOrder: order, reversed: reversed))
            }.value
            let library = LocalMusicLibrary(stored)
            library.allowsLinkedFolderAccess = allowsLinkedFolderAccess
            library.onSaveFailure = { [weak self] error in
                self?.notice = L("Your library couldn’t be saved: \(error.localizedDescription)")
            }
            library.entitlementStatusProvider = { [weak self] in
                self?.pro.status ?? .free
            }
            self.library = library
            player.configure(library: library)
            libraryRevision += 1
            apply(catalog)
            let restored = player.restore(in: catalog.songsByID)
            if notice == nil {
                switch restored {
                case .unavailable: notice = L("The last track is no longer available.")
                case .unreadable, .corrupted: notice = L("The saved playback queue couldn’t be restored.")
                case .noSavedQueue, .restored: break
                }
            }
            // The order may have changed while the library was read.
            if songOrder != order || songSortReversed != reversed { refreshSongOrder() }
        } catch { notice = L("Your library couldn’t be opened: \(error.localizedDescription)") }
        isLibraryLoaded = true
    }
    /// Waits until the library has been read; library work started before then waits here.
    func waitUntilLoaded() async { await loading?.value }
    /// Opens linked folders, then catches up with changes made while MeloRoam was closed.
    /// The phone UI and a CarPlay-only launch may both ask to launch at once, so it runs once.
    func launch() async {
        if let launchTask {
            await launchTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.waitUntilLoaded()
            await self.importPendingSharedFiles()
            await self.library?.openLinkedFolders()
            await self.refreshImportedMetadata()
            await self.rescanLinkedFolders()
        }
        launchTask = task
        await task.value
    }
    @ObservationIgnored private var launchTask: Task<Void, Never>?

    func refreshImportedMetadata(force: Bool = false) async {
        await waitUntilLoaded()
        guard !libraryBusy else { return }
        refreshingMetadata = true
        defer { refreshingMetadata = false; Task { await processImports() } }
        do {
            guard let result = try await library?.refreshImportedMetadata(force: force) else { return }
            if result.changed {
                // Rereading tags can replace embedded lyrics for the song now playing.
                lyricsRevision += 1
                libraryDidChange(refreshPlayerMetadata: true)
            }
            // The launch-time check stays silent; a requested refresh reports files it couldn't read.
            if force, !result.failures.isEmpty {
                notice =
                    L("Couldn’t refresh \(countedSongs(result.failures.count)).")
                    + "\n\n" + Self.list(result.failures)
            }
        } catch { notice = L("Music metadata couldn’t be refreshed: \(error.localizedDescription)") }
    }
    func refreshLibraryFromDisk() async {
        await waitUntilLoaded()
        guard !libraryBusy, let library else { return }
        refreshingLibrary = true
        defer { refreshingLibrary = false; importProgress = ""; Task { await processImports() } }
        await library.openLinkedFolders()
        var missing: [LocalTrack] = []
        do {
            importProgress = L("Finding music…")
            // Songs deleted from the folder in Files would otherwise only fail when played.
            let scan = try await library.filesForRefresh()
            missing = await library.removeMissingFiles(after: scan)
            let missingIDs = Set(missing.map(\.id))
            player.removeFromQueue(missingIDs)
            syncPlaylists { $0.removeSongs(missingIDs) }
            if recentlyPlayed.removeTracks(missingIDs) { scheduleSaveRecentlyPlayed() }
            let files = library.unindexedFiles(scan.files).map { ImportFileSource(url: $0) }
            var summary = await importBatch(files, into: library, inPlace: true)
            summary.missing += missing.count
            summary.failures.insert(contentsOf: scan.warnings, at: 0)
            if allowsLinkedFolderAccess {
                for folder in library.index.folders {
                    summary.merge(await syncFolder(folder.id, in: library))
                }
            }
            if summary.changedLibrary { libraryDidChange() }
            showImportSummary(
                summary, emptyMessage: L("MeloRoam’s music folder is up to date."))
            if summary.added > 0 { noteReviewPromptTrigger(.importBatch) }
        } catch {
            if !missing.isEmpty { libraryDidChange() }
            notice = L("MeloRoam’s music folder couldn’t be scanned: \(error.localizedDescription)")
        }
    }
    @ObservationIgnored private var catalogBuildTask: Task<Void, Never>?
    private var pendingImportCount = 0
    @ObservationIgnored private var downloadedImportAddedCount = 0

    func refreshLibrary(refreshPlayerMetadata: Bool = false, artworkChanged: Bool = false) {
        guard let library else { return }
        libraryRevision += 1
        catalogBuildTask?.cancel()
        catalogBuildTask = nil
        let index = library.index
        if index.tracks.count < 200 {
            apply(
                LibraryCatalog(index: index, songOrder: songOrder, reversed: songSortReversed),
                preserveQueue: refreshPlayerMetadata)
            if refreshPlayerMetadata { player.refreshMetadata(songs, artworkChanged: artworkChanged) }
            return
        }
        scheduleCatalogUpdate(
            index: index, rebuild: true, refreshPlayerMetadata: refreshPlayerMetadata,
            artworkChanged: artworkChanged)
    }

    /// One worker per index snapshot. A sort change during a rebuild reuses the new catalog
    /// and only replaces its song order. A newer index invalidates the entire worker.
    private func scheduleCatalogUpdate(
        index: LocalLibraryIndex, rebuild: Bool, refreshPlayerMetadata: Bool = false, artworkChanged: Bool = false
    ) {
        catalogBuildTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            var result = self.catalog
            var needsBuild = rebuild
            while !Task.isCancelled {
                let order = self.songOrder, reversed = self.songSortReversed
                if needsBuild {
                    result = await Task.detached(priority: .userInitiated) {
                        LibraryCatalog(index: index, songOrder: order, reversed: reversed)
                    }.value
                    needsBuild = false
                } else {
                    result = await Task.detached(priority: .userInitiated) { [result] in
                        var sorted = result
                        sorted.sortSongs(index, by: order, reversed: reversed)
                        return sorted
                    }.value
                }
                guard !Task.isCancelled else { return }
                guard order == self.songOrder, reversed == self.songSortReversed else { continue }
                self.catalogBuildTask = nil
                if rebuild {
                    self.apply(result, preserveQueue: refreshPlayerMetadata)
                    if refreshPlayerMetadata { self.player.refreshMetadata(self.songs, artworkChanged: artworkChanged) }
                } else {
                    self.catalog = result
                    self.songs = result.songs
                    self.syncActiveQueue()
                }
                return
            }
        }
    }

    private func apply(_ catalog: LibraryCatalog, preserveQueue: Bool = false) {
        let songsChanged = songs != catalog.songs
        self.catalog = catalog
        songs = catalog.songs
        if songsChanged { searchRevision += 1 }
        totalSongsDuration = catalog.totalDuration
        artists = catalog.artists
        recentAlbums = Array(catalog.newestAlbums.prefix(40))
        updateAlbumOrder()
        if !preserveQueue { syncActiveQueue() }
    }
    /// Writes library changes still waiting, for example from a long import, before the app is
    /// suspended. The write runs in the background, so the app asks for time to finish it.
    func saveLibrary() {
        player.saveProgress()
        flushRecentlyPlayed()
        flushAudioEffectsPersistence()
        guard let library else { return }
        library.flush()
        backgroundSaveGeneration &+= 1
        let generation = backgroundSaveGeneration
        if savingInBackground == .invalid {
            // The handler runs on the main thread when the time runs out.
            savingInBackground = UIApplication.shared.beginBackgroundTask(withName: "Save library") {
                MainActor.assumeIsolated { self.endBackgroundSave() }
            }
        }
        Task { [weak self, library] in
            await library.waitForWrites()
            guard let self, self.backgroundSaveGeneration == generation else { return }
            self.endBackgroundSave()
        }
    }
    @ObservationIgnored private var savingInBackground = UIBackgroundTaskIdentifier.invalid
    /// Incremented by each save callback so an older waiter cannot end a newer save's background task.
    @ObservationIgnored private var backgroundSaveGeneration = 0
    private func endBackgroundSave() {
        guard savingInBackground != .invalid else { return }
        UIApplication.shared.endBackgroundTask(savingInBackground)
        savingInBackground = .invalid
    }
    /// `refreshPlayerMetadata` is for tag rereads, which can also replace artwork; imports and
    /// removals only add or drop IDs, so cached artwork stays valid.
    private func libraryDidChange(refreshPlayerMetadata: Bool = false) {
        if refreshPlayerMetadata {
            artwork.clear()
            artworkRevision = UUID()
        }
        refreshLibrary(refreshPlayerMetadata: refreshPlayerMetadata)
    }

    private func refreshSongOrder() {
        guard let library else { return }
        if pendingImportCount > 0 {
            flushPendingImports()
        } else if catalogBuildTask == nil {
            scheduleCatalogUpdate(index: library.index, rebuild: false)
        }
    }

    /// The album with this ID as the library has it now, with its songs in disc and track order.
    func album(_ id: String?) -> Album? { id.flatMap { catalog.albumsByID[$0] } }
    func artist(_ id: String?) -> Artist? { id.flatMap { catalog.artistsByID[$0] } }
    /// The page for a song's artist: the library artist with that name, or else the album's artist.
    func artistPage(for song: Song) -> Artist? {
        artists.first { $0.name.localizedCaseInsensitiveCompare(song.artistName) == .orderedSame }
            ?? artist(song.artistId)
            ?? song.artistId.map { Artist(id: $0, name: song.albumArtist ?? song.artistName) }
    }
    /// Songs by the artist, album by album in the library's album order.
    func songs(by artist: Artist) -> [Song] {
        albums.filter { $0.artistId == artist.id }.flatMap(\.songs)
    }
    /// Local cover art for an artist, derived from their albums in the library.
    func artistCoverArt(for artist: Artist) -> String? {
        artist.coverArt ?? catalog.artistCoverArtByID[artist.id]
    }
    /// Searches pre-folded keys off the main thread, keeping large-library search responsive.
    func search(_ query: String) async -> SearchResults {
        let catalog = self.catalog
        return await Task.detached(priority: .userInitiated) {
            catalog.search(query)
        }.value
    }

    // MARK: Recently Played

    var recentlyPlayedSongs: [Song] {
        let byID = catalog.songsByID
        return Array(recentlyPlayed.entries.lazy.compactMap { byID[$0.trackID] }.prefix(8))
    }

    private func recordRecentlyPlayed(_ song: Song) {
        recentlyPlayed.recordPlay(trackID: song.id)
        scheduleSaveRecentlyPlayed()
    }

    private func scheduleSaveRecentlyPlayed() {
        recentlyPlayedDirty = true
        recentlyPlayedSaveTask?.cancel()
        recentlyPlayedSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.flushRecentlyPlayed()
        }
    }

    private func flushRecentlyPlayed() {
        recentlyPlayedSaveTask?.cancel()
        recentlyPlayedSaveTask = nil
        guard recentlyPlayedDirty else { return }
        recentlyPlayedDirty = false
        let snapshot = recentlyPlayed
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: LibraryLocations.recentlyPlayed, options: .atomic)
            }
        }
    }

    // MARK: Playlists

    private func publishPlaylists() {
        let collection = playlistLibrary.collection
        playlists = collection.customPlaylists
        favorites = collection.favorites
        favoriteIDs = Set(favorites?.songIDs ?? [])
        player.syncFavoriteCommand()
    }

    var favoriteSongs: [Song] { importedSongs(favorites?.songIDs ?? []) }

    @discardableResult
    func setFavorite(_ value: Bool, songs: [Song]) -> Bool {
        let ids = songs.map(\.id).filter { track($0) != nil && favoriteIDs.contains($0) != value }
        guard !ids.isEmpty else { return true }
        let saved: Void? = changePlaylists { $0.setFavorite(value, songIDs: ids) }
        guard saved != nil else { return false }
        if songs.count > 1 {
            let name = L("Favorites")
            showPlaylistFeedback(
                value ? L("Added to “\(name)”: \(ids.count).") : L("Removed from “\(name)”: \(ids.count)."))
        }
        return true
    }

    func dailyMixSongs(on day: Date) -> [Song]? {
        guard pro.isPro, let dailyMix, dailyMix.day == day else { return nil }
        return importedSongs(dailyMix.songIDs)
    }

    func refreshDailyMix() async {
        guard pro.isPro, let tracks = library?.index.tracks else { return }
        let previous = dailyMix
        let mix = await Task.detached(priority: .userInitiated) { [favoriteIDs, playCounts, recentlyPlayed] in
            DailyMix.make(tracks: tracks, favorites: favoriteIDs, plays: playCounts,
                          recent: recentlyPlayed, previous: previous)
        }.value
        guard !Task.isCancelled, pro.isPro, mix != dailyMix else { return }
        dailyMix = mix
        PlaybackStorage.save(mix, to: LibraryLocations.dailyMix)
    }

    func recoverPlaylists(fromBackup: Bool) {
        do {
            if fromBackup {
                try playlistLibrary.restoreBackup()
            } else {
                try playlistLibrary.reload()
            }
            playlistsLocked = false
            publishPlaylists()
            syncActiveQueue()
        } catch {
            notice = L("Your playlists couldn’t be read: \(error.localizedDescription)")
        }
    }

    func playlist(_ id: String) -> Playlist? {
        id == PlaylistCollection.favoritesID ? favorites : playlists.first { $0.id == id }
    }
    /// The playlist with this name, ignoring case and surrounding spaces.
    func playlist(named name: String) -> Playlist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return playlists.first { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }
    /// Entries whose songs are still in the library; songs removed elsewhere are hidden.
    func entries(in playlist: Playlist) -> [PlaylistEntry] {
        PlaylistCollection.entries(in: playlist, songs: catalog.songsByID)
    }
    func songs(in playlist: Playlist) -> [Song] { entries(in: playlist).map(\.song) }
    /// Custom playlist cover ID if set, otherwise up to four different covers from the playlist's songs.
    func playlistCovers(for playlist: Playlist, songs: [Song]) -> [String] {
        if playlist.artworkFilename != nil {
            return ["playlist-\(playlist.id)"]
        }
        return playlistCovers(songs)
    }
    /// Use the first four distinct covers in playlist order, skipping repeated albums and images.
    func playlistCovers(_ songs: [Song]) -> [String] {
        _ = artworkKeysRevision
        var albums = Set<String>()
        var pictures = Set<String>()
        var covers: [String] = []
        for song in songs {
            guard covers.count < 4 else { break }
            guard let cover = song.coverArt else { continue }
            if let album = song.albumId, !albums.insert(album).inserted { continue }
            let key = library?.cachedArtworkKey(cover)
            if key == nil { requestArtworkKey(cover) }
            guard pictures.insert(key ?? cover).inserted else { continue }
            covers.append(cover)
        }
        return covers
    }
    /// Bumped once a batch of cover hashes finishes, so split covers redraw a single time.
    private(set) var artworkKeysRevision = 0
    @ObservationIgnored private var pendingArtworkKeys: Set<String> = []
    private func requestArtworkKey(_ id: String) {
        guard let library, pendingArtworkKeys.insert(id).inserted else { return }
        Task {
            _ = await library.loadArtworkKey(id)
            pendingArtworkKeys.remove(id)
            if pendingArtworkKeys.isEmpty { artworkKeysRevision += 1 }
        }
    }

    // MARK: Commercialization & Entitlement Actions

    func dismissNotice() {
        notice = nil
        noticeUpgradeReason = nil
        noticeBatchID = nil
    }

    var currentTrackCount: Int {
        _ = pendingImportCount
        _ = libraryRevision
        return library?.index.tracks.count ?? songs.count
    }

    func requestImportFiles(into playlist: Playlist? = nil) {
        guard !libraryBusy else { return }
        guard
            playlist != nil
                || FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: currentTrackCount, status: pro.status)
        else {
            pro.presentPaywall(.songLimit) { [weak self] in self?.requestImportFiles() }
            return
        }
        importPlaylistID = playlist?.id
        importMode = .files
    }

    func requestImportFolder(into playlist: Playlist? = nil) {
        guard !libraryBusy else { return }
        // Even a full library can organize existing tracks. New songs are gated at commit.
        importPlaylistID = playlist?.id
        importMode = .folder
    }

    func requestNewPlaylist(
        songs: [Song] = [], suggestedName: String = "",
        onCreated: (@MainActor (Playlist) -> Void)? = nil
    ) {
        guard !playlistsLocked else {
            notice = L("Playlist changes are paused. Open Playlists to retry or recover your data.")
            return
        }
        let request = NewPlaylistRequest(songs: songs, suggestedName: suggestedName, onCreated: onCreated)
        guard FeatureAccessPolicy.canCreatePlaylist(existingPlaylistCount: playlists.count, status: pro.status) else {
            pro.presentPaywall(.playlistLimit) { [weak self] in
                self?.newPlaylistRequest = request
            }
            return
        }
        newPlaylistRequest = request
    }

    func requestLinkFolder(reconnecting id: String? = nil) {
        guard !libraryBusy else { return }
        if id == nil,
            !FeatureAccessPolicy.canLinkFolder(
                existingFolderCount: linkedFolders.count,
                isReconnectingExisting: false,
                matchesExistingFolder: false,
                status: pro.status)
        {
            pro.presentPaywall(.folderLimit) { [weak self] in self?.requestLinkFolder() }
            return
        }
        withLinkedFolderAccess { [weak self] in
            guard let self, !libraryBusy else { return }
            reconnectingFolderID = id
            importMode = .link
        }
    }

    func selectPlayerStyle(_ style: PlayerStyleOption) {
        guard FeatureAccessPolicy.canApplyPlayerStyle(style, status: pro.status) else {
            pro.presentPaywall(.playerStyle) { [weak self] in
                self?.selectedPlayerStyle = style
            }
            return
        }
        selectedPlayerStyle = style
    }

    func selectColorTheme(_ theme: AppColorThemeOption) {
        guard FeatureAccessPolicy.canApplyColorTheme(theme, status: pro.status) else {
            pro.presentPaywall(.theme, previewTheme: theme) { [weak self] in
                self?.selectedColorTheme = theme
            }
            return
        }
        selectedColorTheme = theme
    }

    // MARK: Equalizer & Audio Effects

    private func persistAudioEffects() {
        if let data = try? JSONEncoder().encode(audioEffects) {
            UserDefaults.standard.set(data, forKey: Self.audioEffectsKey)
        }
    }

    private func scheduleAudioEffectsPersistence() {
        audioEffectsPersistencePending = true
        audioEffectsPersistenceTask?.cancel()
        audioEffectsPersistenceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, self.audioEffectsPersistencePending else { return }
            self.audioEffectsPersistenceTask = nil
            self.audioEffectsPersistencePending = false
            self.persistAudioEffects()
        }
    }

    private func cancelScheduledAudioEffectsPersistence() {
        audioEffectsPersistenceTask?.cancel()
        audioEffectsPersistenceTask = nil
        audioEffectsPersistencePending = false
    }

    private func flushAudioEffectsPersistence() {
        audioEffectsPersistenceTask?.cancel()
        audioEffectsPersistenceTask = nil
        guard audioEffectsPersistencePending else { return }
        audioEffectsPersistencePending = false
        persistAudioEffects()
    }

    private func mutateAudioEffectsForSlider(_ mutation: (inout AudioEffectsConfiguration) -> Void) {
        coalescesAudioEffectPersistence = true
        defer { coalescesAudioEffectPersistence = false }
        mutation(&audioEffects)
    }

    func syncAudioEffectsToPlayer() {
        player.audioEffects.update(audioEffects.effectiveRenderState(for: pro.status))
    }

    func setAudioEffectsEnabled(_ enabled: Bool) {
        audioEffects.isEnabled = enabled
    }

    func selectAudioEffectPreset(_ preset: AudioEffectPreset) {
        guard FeatureAccessPolicy.canUseAudioEffectPreset(preset, status: pro.status) else {
            pro.presentPaywall(.audioEffects) { [weak self] in
                self?.audioEffects.selectBuiltIn(preset)
            }
            return
        }
        audioEffects.selectBuiltIn(preset)
    }

    func setEqualizerBandGain(at index: Int, to value: Float) {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return
        }
        mutateAudioEffectsForSlider { $0.setBandGain(at: index, to: value) }
    }

    func setPreampDB(_ value: Float) {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return
        }
        mutateAudioEffectsForSlider { $0.setPreamp(value) }
    }

    func setBassBoostDB(_ value: Float) {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return
        }
        mutateAudioEffectsForSlider { $0.setBassBoost(value) }
    }

    func selectReverbPreset(_ preset: ReverbPreset) {
        if preset.requiresPro && !FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) {
            pro.presentPaywall(.audioEffects) { [weak self] in
                self?.audioEffects.setReverb(preset)
            }
            return
        }
        audioEffects.setReverb(preset)
    }

    func resetAudioEffects() {
        audioEffects.resetToDefaults()
    }

    @discardableResult
    func saveCustomAudioEffectPreset(name: String) -> CustomAudioEffectPreset? {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return nil
        }
        return audioEffects.saveCustomPreset(name: name)
    }

    func selectCustomAudioEffectPreset(id: String) {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return
        }
        audioEffects.selectCustomPreset(id: id)
    }

    func renameCustomAudioEffectPreset(id: String, to name: String) {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return
        }
        audioEffects.renameCustomPreset(id: id, to: name)
    }

    func deleteCustomAudioEffectPreset(id: String) {
        guard FeatureAccessPolicy.canUseAdvancedAudioEffects(status: pro.status) else {
            pro.presentPaywall(.audioEffects)
            return
        }
        audioEffects.deleteCustomPreset(id: id)
    }

    @discardableResult
    func createPlaylist(name: String, songs: [Song] = []) -> Playlist? {
        // A name already in use never makes a second playlist; its songs join the existing one.
        if let existing = playlist(named: name) {
            if !songs.isEmpty {
                addToPlaylist(songs, existing)
                return existing
            }
            let message = L("“\(existing.name)” already exists.")
            // The prompt that asked for the name is still closing, so wait before showing this.
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                notice = message
            }
            return nil
        }
        guard FeatureAccessPolicy.canCreatePlaylist(existingPlaylistCount: playlists.count, status: pro.status) else {
            pro.presentPaywall(.playlistLimit) { [weak self] in
                _ = self?.createPlaylist(name: name, songs: songs)
            }
            return nil
        }
        let created = changePlaylists { $0.create(name: name, songIDs: songs.map(\.id)) }
        if let created, !created.songIDs.isEmpty {
            showPlaylistFeedback(L("Added to “\(created.name)”: \(created.songIDs.count)."))
            noteReviewPromptTrigger(.playlistAdd)
        }
        return created
    }
    func renamePlaylist(_ playlist: Playlist, to name: String) {
        changePlaylists { $0.rename(playlist.id, to: name) }
    }
    func deletePlaylist(_ playlist: Playlist) {
        if let filename = playlist.artworkFilename {
            try? FileManager.default.removeItem(at: LibraryLocations.artwork.appendingPathComponent(filename))
        }
        changePlaylists { $0.delete(playlist.id) }
    }
    @discardableResult
    func setPlaylistArtwork(_ data: Data?, for playlistID: String) -> Bool {
        let filename = "playlist-\(playlistID).artwork"
        let destination = LibraryLocations.artwork.appendingPathComponent(filename)
        do {
            if let data {
                try FileManager.default.createDirectory(
                    at: LibraryLocations.artwork, withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
                guard changePlaylists({ $0.setArtwork(filename, for: playlistID) }) != nil else { return false }
            } else {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                guard changePlaylists({ $0.setArtwork(nil, for: playlistID) }) != nil else { return false }
            }
            artwork.clear()
            artworkRevision = UUID()
            artworkKeysRevision += 1
            return true
        } catch {
            notice = L("Your playlists couldn’t be saved: \(error.localizedDescription)")
            return false
        }
    }
    struct PlaylistFeedback: Identifiable {
        let id = UUID()
        let message: String
        let removed: PlaylistCollection.RemovedSong?
    }

    private(set) var playlistFeedback: PlaylistFeedback?
    @ObservationIgnored private var feedbackTimeout: Task<Void, Never>?

    private func showPlaylistFeedback(_ message: String, removed: PlaylistCollection.RemovedSong? = nil) {
        feedbackTimeout?.cancel()
        playlistFeedback = PlaylistFeedback(message: message, removed: removed)
        UIAccessibility.post(notification: .announcement, argument: message)
        feedbackTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(removed == nil ? 3 : 6))
            guard !Task.isCancelled else { return }
            self?.playlistFeedback = nil
        }
    }

    func addToPlaylist(_ songs: [Song], _ playlist: Playlist) {
        addToPlaylist(songIDs: songs.map(\.id), playlist)
    }

    func addToPlaylist(songIDs: [String], _ playlist: Playlist) {
        guard let current = self.playlist(playlist.id) else { return }
        var known = Set(current.songIDs)
        let available = songIDs.filter { catalog.songsByID[$0] != nil }
        guard !available.isEmpty else { return }
        let newIDs = available.filter { known.insert($0).inserted }
        guard !newIDs.isEmpty else {
            showPlaylistFeedback(L("Already in “\(current.name)”."))
            return
        }
        if changePlaylists({ $0.add(newIDs, to: current.id) }) != nil {
            showPlaylistFeedback(L("Added to “\(current.name)”: \(newIDs.count)."))
            if current.awaitingFirstSong { noteReviewPromptTrigger(.playlistAdd) }
        }
    }

    func removeSelectedSongs(_ ids: Set<String>, from playlist: Playlist) {
        guard let count = changePlaylists({ $0.removeSongs(ids, from: playlist.id) }), count > 0 else { return }
        showPlaylistFeedback(L("Removed from “\(playlist.name)”: \(count)."))
    }

    func removeFromPlaylist(_ playlist: Playlist, songID: String) {
        guard let removed = changePlaylists({ $0.removeSong(songID, from: playlist.id) }) ?? nil else { return }
        showPlaylistFeedback(L("Removed from “\(playlist.name)”."), removed: removed)
    }

    func undoPlaylistRemoval(_ feedbackID: UUID) {
        guard let feedback = playlistFeedback, feedback.id == feedbackID, let removed = feedback.removed else { return }
        feedbackTimeout?.cancel()
        playlistFeedback = nil
        guard track(removed.songID) != nil, let current = playlist(removed.playlistID),
            !current.songIDs.contains(removed.songID)
        else { return }
        changePlaylists { $0.restore(removed) }
    }

    func movePlaylistSongs(
        _ playlist: Playlist, from offsets: IndexSet, to destination: Int, entries: [PlaylistEntry]
    ) {
        let move = PlaylistCollection.storedMove(
            from: offsets, to: destination, entries: entries, storedCount: playlist.songIDs.count)
        changePlaylists { $0.move(from: move.offsets, to: move.destination, in: playlist.id) }
    }
    @discardableResult
    private func changePlaylists<Result>(_ change: (inout PlaylistCollection) -> Result) -> Result? {
        do {
            let result = try playlistLibrary.update(change)
            publishPlaylists()
            if case .playlist = player.queue.source { syncActiveQueue() }
            return result
        } catch {
            notice = L("Your playlists couldn’t be saved: \(error.localizedDescription)")
            return nil
        }
    }
    /// Resolve both queue updates and CarPlay actions from the same current collection.
    func playbackSongs(for source: PlaybackSource) -> [Song]? {
        switch source {
        case .playlist(let id): playlist(id).map { songs(in: $0) }
        case .allSongs: songs
        case .album(let id): album(id)?.songs
        case .artist(let id): artist(id).map { songs(by: $0) }
        case .folder, .directFolder: catalog.folders.playbackSongs(for: source)
        }
    }

    /// A large catalog may still be rebuilding after a deletion or a sort change.
    func waitForCatalogUpdate() async {
        while let task = catalogBuildTask { await task.value }
    }

    private func syncActiveQueue() {
        guard let source = player.queue.source else { return }
        guard let updatedSongs = playbackSongs(for: source) else {
            player.clearSource()
            return
        }
        player.syncQueue(for: source, songs: updatedSongs)
    }
    /// Keeps playlists in step with library removals. Saves only when something changed, and never
    /// overwrites a playlist file that couldn't be read.
    private func syncPlaylists(_ change: (inout PlaylistCollection) -> Bool) {
        guard !playlistsLocked else { return }
        var probe = playlistLibrary.collection
        guard change(&probe) else { return }
        changePlaylists { _ = change(&$0) }
    }

    // MARK: Imports

    /// The number selected is an upper bound. Duplicate and format checks still happen on import.
    func requestBatchImport(count: Int, start: @escaping @MainActor () -> Void) {
        guard let remaining = remainingFreeSlots, count > remaining else { start(); return }
        pro.presentPaywall(.songLimit, selectedCount: count, allowFreeImport: remaining > 0, onUnlocked: start)
    }

    func importPickedFiles(_ urls: [URL], playlistID: String?) async {
        guard let remaining = remainingFreeSlots, urls.count > remaining,
              // A full library can still add existing tracks to a playlist.
              remaining > 0 || playlistID == nil else {
            await importFiles(urls, playlistID: playlistID)
            return
        }
        let batch = DeferredImport(files: urls.map {
            .init(source: ImportFileSource(url: $0), playlistID: playlistID)
        }, playlistID: playlistID)
        deferredImports.append(batch)
        resumeImport(batch)
    }

    func resumeImport(_ batch: DeferredImport) {
        let id = batch.id
        requestBatchImport(count: batch.files.count) { [weak self] in
            guard let self, let index = deferredImports.firstIndex(where: { $0.id == id }) else { return }
            let selection = deferredImports.remove(at: index)
            pendingImports.append(.files(selection.files.map { $0.takeSource() }, playlistID: selection.playlistID))
            Task { await self.processImports() }
        }
    }

    func requestQuotaUpgrade(for id: UUID?) {
        if let batch = deferredImports.first(where: { $0.id == id }) {
            resumeImport(batch)
        } else {
            pro.presentPaywall(.songLimit) { [weak self] in
                Task { await self?.rescanLinkedFolders(minimumInterval: 0) }
            }
        }
    }

    func importFiles(_ urls: [URL], playlistID: String? = nil) async {
        pendingImports.append(.files(urls.map { ImportFileSource(url: $0) }, playlistID: playlistID))
        await processImports()
    }

    func importFolder(_ url: URL, playlistID: String? = nil) async {
        pendingImports.append(.folder(url, playlistID: playlistID))
        await processImports()
    }

    /// Consumes audio files staged by the Share Extension in the App Group container.
    /// Does nothing when no pending items exist; never alters playback state or queue.
    func importPendingSharedFiles() async {
        guard let queue = ShareImportQueue.appGroupQueue() else { return }
        let hasPending = await Task.detached(priority: .utility) {
            queue.cleanupOrphans()
            return !queue.pendingItems().isEmpty
        }.value
        guard hasPending else { return }
        let alreadyQueued = pendingImports.contains {
            if case .sharedQueue = $0 { return true }
            return false
        }
        if !alreadyQueued {
            pendingImports.append(.sharedQueue)
        }
        await processImports()
    }
    private func processImports() async {
        await waitUntilLoaded()
        guard !libraryBusy, !pendingImports.isEmpty, let library else { return }
        importing = true
        defer { importing = false; importShowsProgress = false; importProgress = "" }
        var summary = ImportSummary()
        var requested = false
        var backgroundChanged = false
        var firstPlaylistSongAdded = false
        var playlistNotes: [String] = []
        var emptyMessage = L("No songs were selected.")
        while !pendingImports.isEmpty {
            let selection = pendingImports.removeFirst()
            switch selection {
            case .sync(_, quiet: true):
                importShowsProgress = false
            case .sharedQueue:
                // Only show progress / summary if pending items actually exist when dequeued.
                break
            default:
                requested = true
                importShowsProgress = true
            }
            switch selection {
            case .files(let files, let playlistID):
                var batch = await importBatch(files, into: library, playlistID: playlistID)
                attachImportedSongsToPlaylist(
                    &batch, playlistID: playlistID,
                    firstSongAdded: &firstPlaylistSongAdded, notes: &playlistNotes)
                summary.merge(batch)
            case .link(let url, let replacing):
                // An already linked folder is recognised by its open URL.
                await library.openLinkedFolders()
                let matchesExisting = library.matchesLinkedFolder(url)
                guard
                    FeatureAccessPolicy.canLinkFolder(
                        existingFolderCount: library.index.folders.count,
                        isReconnectingExisting: replacing != nil,
                        matchesExistingFolder: matchesExisting,
                        status: pro.status)
                else {
                    pro.presentPaywall(.folderLimit) { [weak self] in
                        Task { await self?.linkFolder(url) }
                    }
                    continue
                }
                do {
                    let folder = try library.link(url, replacing: replacing)
                    emptyMessage = L("“\(folder.name)” is linked and up to date.")
                    let batch = await syncFolder(folder.id, in: library)
                    summary.merge(batch)
                } catch {
                    summary.failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            case .sync(let id, let quiet):
                var batch = await syncFolder(id, in: library)
                // A simultaneous background rescan does not belong to the user's import.
                if quiet {
                    backgroundChanged = backgroundChanged || batch.changedLibrary
                    batch.addedIDs = []
                }
                summary.merge(batch)
            case .folder(let url, let playlistID):
                let access = url.startAccessingSecurityScopedResource()
                var result = await importFolderBatch(url, into: library)
                if access { url.stopAccessingSecurityScopedResource() }
                emptyMessage = result.emptyMessage
                attachImportedSongsToPlaylist(
                    &result.summary, playlistID: playlistID,
                    firstSongAdded: &firstPlaylistSongAdded, notes: &playlistNotes)
                summary.merge(result.summary)
            case .sharedQueue:
                guard let queue = ShareImportQueue.appGroupQueue() else { continue }
                let items = await Task.detached(priority: .userInitiated) { queue.pendingItems() }.value
                guard !items.isEmpty else { continue }
                requested = true
                importShowsProgress = true
                let batch = await importSharedBatch(items, from: queue, into: library)
                summary.merge(batch)
            }
        }
        // Launch-time rescans that found nothing stay out of the way.
        if !requested {
            if summary.quotaSkipped > 0 {
                backgroundQuotaWarning = L("Free limit of 100 songs reached. Upgrade to Pro to sync the remaining songs.")
            } else if FeatureAccessPolicy.canCommitNewTrack(
                existingTrackCount: currentTrackCount, status: pro.status)
            {
                backgroundQuotaWarning = nil
            }
        }
        guard requested || backgroundChanged || summary.changedLibrary else { return }
        libraryDidChange()
        guard requested else { return }
        showImportSummary(summary, emptyMessage: emptyMessage, playlistNotes: playlistNotes)
        if summary.added > 0 {
            noteReviewPromptTrigger(.importBatch)
        } else if firstPlaylistSongAdded {
            noteReviewPromptTrigger(.playlistAdd)
        }
    }

    /// Adds the songs resolved from a file or folder import to the playlist that started it.
    private func attachImportedSongsToPlaylist(
        _ batch: inout ImportSummary, playlistID: String?,
        firstSongAdded: inout Bool, notes: inout [String]
    ) {
        guard let playlistID, let playlist = playlist(playlistID), !batch.resolvedIDs.isEmpty else { return }
        // Existing library songs are still new additions to the playlist.
        batch.duplicates = 0
        var known = Set(playlist.songIDs)
        let newIDs = batch.resolvedIDs.filter { known.insert($0).inserted }
        let alreadyInPlaylist = batch.resolvedIDs.count - newIDs.count
        if !newIDs.isEmpty {
            let saved: Void? = changePlaylists { $0.add(newIDs, to: playlistID) }
            if saved != nil {
                if playlist.awaitingFirstSong { firstSongAdded = true }
                notes.append(L("Added to “\(playlist.name)”: \(newIDs.count)."))
            } else if let notice {
                notes.append(notice)
            }
        }
        if alreadyInPlaylist > 0 {
            notes.append(L("Already in playlist: \(alreadyInPlaylist)."))
        }
    }

    private func showImportSummary(
        _ summary: ImportSummary, emptyMessage: String, playlistNotes: [String] = []
    ) {
        guard
            !playlistNotes.isEmpty || summary.changedLibrary || summary.duplicates > 0 || summary.quotaSkipped > 0
                || summary.downloading > 0 || !summary.failures.isEmpty
        else {
            noticeUpgradeReason = nil
            notice = emptyMessage
            return
        }
        var parts: [String] = []
        if summary.added > 0 {
            parts.append(L("Added \(countedSongs(summary.added)) to your library."))
        }
        if summary.duplicates > 0 {
            parts.append(
                summary.duplicates == 1
                    ? L("Skipped 1 duplicate.")
                    : L("Skipped \(summary.duplicates) duplicates."))
        }
        if summary.quotaSkipped > 0 {
            if pro.status == .unknown {
                parts.append(
                    L("\(countedSongs(summary.quotaSkipped)) couldn’t be added because Pro verification is currently unavailable."
                    ))
            } else {
                parts.append(
                    L("\(countedSongs(summary.quotaSkipped)) not added (free library limit: \(FeatureAccessPolicy.maxFreeTracks) songs)."
                    ))
            }
            noticeBatchID = summary.deferredID
            noticeUpgradeReason = .songLimit
        } else {
            noticeUpgradeReason = nil
        }
        if summary.moved > 0 {
            parts.append(
                summary.moved == 1
                    ? L("Updated 1 moved song.")
                    : L("Updated \(summary.moved) moved songs."))
        }
        if summary.missing > 0 {
            parts.append(
                summary.missing == 1
                    ? L("Removed 1 missing song.")
                    : L("Removed \(summary.missing) missing songs."))
        }
        if summary.downloading > 0 {
            parts.append(
                L("Downloading \(countedSongs(summary.downloading)) from iCloud; they’ll be added on the next scan."
                ))
        }
        var message = (parts + playlistNotes).joined(separator: " ")
        if !summary.failures.isEmpty {
            message +=
                " " + L("Failed \(summary.failures.count).") + "\n\n" + Self.list(summary.failures)
        }
        notice = message
        if !summary.addedIDs.isEmpty || !summary.failedFiles.isEmpty {
            noticeImport = ImportReceipt(songIDs: summary.addedIDs, failedFiles: summary.failedFiles)
        }
    }

    func retryFailedFiles(_ receipt: ImportReceipt) async {
        let groups = Dictionary(grouping: receipt.failedFiles, by: \.playlistID)
        for (playlistID, files) in groups {
            pendingImports.append(.files(files.map { $0.takeSource() }, playlistID: playlistID))
        }
        await processImports()
    }

    func importedSongs(_ ids: [String]) -> [Song] {
        ids.compactMap { catalog.songsByID[$0] }
    }
    private static func list(_ failures: [String]) -> String {
        var text = failures.prefix(5).joined(separator: "\n\n")
        if failures.count > 5 {
            text += "\n\n" + L("And \(failures.count - 5) more items couldn’t be read.")
        }
        return text
    }
    /// `inPlace` indexes files already in MeloRoam's folder instead of copying them in.
    private func importBatch(
        _ files: [ImportFileSource], into library: LocalMusicLibrary, inPlace: Bool = false, playlistID: String? = nil
    ) async -> ImportSummary {
        var summary = ImportSummary()
        importProgress = L("Checking existing songs…")
        do { summary.failures += try await library.ensureMissingFingerprints() } catch {
            summary.failedFiles = files.map { .init(source: $0, playlistID: playlistID) }
            summary.failures.append(L("Couldn’t check existing songs: \(error.localizedDescription)"))
            return summary
        }
        var skipped: [ImportReceipt.HeldFile] = []
        for (index, file) in files.enumerated() {
            let url = file.url
            importProgress = L("Importing \(index + 1) of \(files.count)…")
            do {
                let result =
                    try await inPlace
                    ? library.addExistingFile(url)
                    : library.importFile(url, originalFilename: file.originalFilename, retainOnFailure: true)
                switch result {
                case .added(let id):
                    summary.addedIDs.append(id)
                    summary.resolvedIDs.append(id)
                case .duplicate(let id):
                    summary.resolvedIDs.append(id)
                    summary.duplicates += 1
                case .quotaReached:
                    summary.quotaSkipped += 1
                    if !inPlace { skipped.append(.init(source: file, playlistID: playlistID)) }
                }
            } catch {
                summary.failedFiles.append(.init(source: file, playlistID: playlistID))
                let name = file.originalFilename ?? url.lastPathComponent
                summary.failures.append("\(name): \(error.localizedDescription)")
            }
        }
        if !skipped.isEmpty {
            let batch = DeferredImport(files: skipped, playlistID: playlistID)
            deferredImports.append(batch)
            summary.deferredID = batch.id
        }
        // Songs are added with batched saves; write the rest now.
        library.flush()
        LibraryLocations.removeEmptyInbox()
        return summary
    }

    /// Imports a picked directory recursively, reusing the normal file import for deduplication,
    /// metadata and quota handling, then records each resolved song in the logical folder tree.
    private func importFolderBatch(_ directory: URL, into library: LocalMusicLibrary) async -> FolderImportResult {
        var summary = ImportSummary()
        let folderName = directory.lastPathComponent
        let noFilesMessage = L("No supported audio files were found in “\(folderName)”.")
        importProgress = L("Scanning \(folderName)…")
        let sourceID = FolderPlacement.importedSourceID(for: directory)
        let outcome: FolderScanOutcome
        do {
            outcome = try await Task.detached(priority: .userInitiated) {
                let scan = try MusicFolderScan.scan(directory)
                var seen = Set<String>()
                var items: [FolderImportItem] = []
                for url in scan.files + scan.placeholders {
                    guard let relative = MusicFolderScan.relativePath(of: url, in: directory), !relative.isEmpty,
                        seen.insert(relative).inserted
                    else { continue }
                    let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    items.append(FolderImportItem(url: url, relativePath: relative, fileSize: size))
                }
                return FolderScanOutcome(items: items, warnings: scan.warnings)
            }.value
        } catch {
            summary.failures.append("\(folderName): \(error.localizedDescription)")
            return FolderImportResult(summary: summary, emptyMessage: noFilesMessage)
        }
        summary.failures += outcome.warnings
        guard !outcome.items.isEmpty else {
            return FolderImportResult(summary: summary, emptyMessage: noFilesMessage)
        }
        importProgress = L("Checking existing songs…")
        do { summary.failures += try await library.ensureMissingFingerprints() } catch {
            summary.failures.append(L("Couldn’t check existing songs: \(error.localizedDescription)"))
            return FolderImportResult(summary: summary, emptyMessage: noFilesMessage)
        }
        for (index, item) in outcome.items.enumerated() {
            importProgress = L("Importing \(index + 1) of \(outcome.items.count)…")
            let placement = FolderPlacement(
                sourceID: sourceID, rootName: folderName, relativePath: item.relativePath)
            do {
                let result = try await library.importFile(
                    item.url, originalFilename: item.url.lastPathComponent, retainOnFailure: false,
                    placement: placement, scannedSize: item.fileSize)
                switch result {
                case .added(let id):
                    summary.addedIDs.append(id)
                    summary.resolvedIDs.append(id)
                case .duplicate(let id):
                    summary.resolvedIDs.append(id)
                    summary.duplicates += 1
                case .quotaReached:
                    // Later files may already be in the library and still need their placement.
                    summary.quotaSkipped += 1
                }
            } catch {
                summary.failures.append("\(item.relativePath): \(error.localizedDescription)")
            }
        }
        library.flush()
        return FolderImportResult(summary: summary, emptyMessage: noFilesMessage)
    }

    /// Imports audio files staged by the Share Extension, preserving original filenames and removing
    /// each staged copy once processed so it is never imported twice.
    private func importSharedBatch(
        _ items: [ShareImportItem], from queue: ShareImportQueue, into library: LocalMusicLibrary
    ) async -> ImportSummary {
        var summary = ImportSummary()
        importProgress = L("Checking existing songs…")
        do { summary.failures += try await library.ensureMissingFingerprints() } catch {
            summary.failures.append(L("Couldn’t check existing songs: \(error.localizedDescription)"))
            return summary
        }
        var skipped: [ImportReceipt.HeldFile] = []
        for (index, item) in items.enumerated() {
            importProgress = L("Importing \(index + 1) of \(items.count)…")
            let stagedURL = queue.fileURL(for: item)
            guard FileManager.default.fileExists(atPath: stagedURL.path) else {
                queue.removeItem(id: item.id)
                continue
            }
            var removeFromQueue = true
            do {
                switch try await library.importFile(stagedURL, originalFilename: item.originalFilename) {
                case .added(let id):
                    summary.addedIDs.append(id)
                case .duplicate:
                    summary.duplicates += 1
                case .quotaReached:
                    let temporary = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).appendingPathExtension(stagedURL.pathExtension)
                    try FileManager.default.moveItem(at: stagedURL, to: temporary)
                    skipped.append(.init(source: .init(url: temporary, originalFilename: item.originalFilename), playlistID: nil))
                    summary.quotaSkipped += 1
                }
            } catch {
                summary.failures.append("\(item.originalFilename): \(error.localizedDescription)")
                // Keep failures out of the automatic share queue, but available for explicit retry.
                let retryURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(stagedURL.pathExtension)
                if (try? FileManager.default.moveItem(at: stagedURL, to: retryURL)) != nil {
                    let source = ImportFileSource(url: retryURL, originalFilename: item.originalFilename)
                    summary.failedFiles.append(.init(source: source, playlistID: nil))
                } else {
                    // Both moves failed; keep the item queued so the staged source is not deleted.
                    removeFromQueue = false
                }
            }
            if removeFromQueue { queue.removeItem(id: item.id) }
        }
        if !skipped.isEmpty {
            let batch = DeferredImport(files: skipped, playlistID: nil)
            deferredImports.append(batch)
            summary.deferredID = batch.id
        }
        library.flush()
        await Task.detached(priority: .utility) { queue.cleanupOrphans() }.value
        return summary
    }

    var remainingFreeSlots: Int? {
        FeatureAccessPolicy.remainingTrackSlots(existingTrackCount: currentTrackCount, status: pro.status)
    }

    var canImportNewTrack: Bool {
        FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: currentTrackCount, status: pro.status)
    }

    func prepareImportBatch() async {
        await waitUntilLoaded()
        guard let library else { return }
        _ = try? await library.ensureMissingFingerprints()
    }

    /// All streaming sources share the live index for quota checks. Publish the more
    /// expensive catalog in chunks during long transfers, then drain the final chunk.
    func importDownloadedFile(
        at url: URL, originalFilename: String?, placement: FolderPlacement? = nil
    ) async throws -> MusicImportResult {
        await waitUntilLoaded()
        guard let library else { throw LocalLibraryError.missing }
        try Task.checkCancellation()
        let result = try await library.importFile(url, originalFilename: originalFilename, placement: placement)
        switch result {
        case .added:
            downloadedImportAddedCount += 1
            if canImportNewTrack { backgroundQuotaWarning = nil }
        case .duplicate where placement != nil:
            // An existing song may have gained a folder even in a duplicates-only batch.
            break
        default:
            return result
        }
        pendingImportCount += 1
        if pendingImportCount >= 32 { flushPendingImports() }
        return result
    }

    func flushPendingImports() {
        guard pendingImportCount > 0 else { return }
        pendingImportCount = 0
        library?.flush()
        libraryDidChange()
    }

    func finishImportBatch() async {
        flushPendingImports()
        await waitForCatalogUpdate()
        guard downloadedImportAddedCount > 0 else { return }
        downloadedImportAddedCount = 0
        noteReviewPromptTrigger(.importBatch)
    }

    // MARK: Linked folders

    private func withLinkedFolderAccess(_ action: @escaping @MainActor () -> Void) {
        if allowsLinkedFolderAccess {
            action()
        } else {
            networkAccessPrompt = NetworkAccessPrompt(purpose: .linkedFolders) { [weak self] in
                guard let self else { return }
                allowsLinkedFolderAccess = true
                action()
            }
        }
    }

    /// Linked folders, refreshed with the library.
    var linkedFolders: [LinkedFolder] {
        _ = libraryRevision
        return library?.index.folders ?? []
    }
    func songCount(inFolder id: String) -> Int {
        _ = libraryRevision
        return library?.index.tracks(inFolder: id).count ?? 0
    }
    func isFolderAvailable(_ id: String) -> Bool {
        _ = libraryRevision
        return library?.isAvailable(id) ?? false
    }
    func linkFolder(_ url: URL) async {
        pendingImports.append(.link(url, replacing: reconnectingFolderID))
        reconnectingFolderID = nil
        await processImports()
    }
    func rescanFolder(_ id: String) {
        withLinkedFolderAccess { [weak self] in
            guard let self else { return }
            Task {
                await self.waitUntilLoaded()
                await self.library?.openLinkedFolders()
                self.pendingImports.append(.sync(id, quiet: false))
                await self.processImports()
            }
        }
    }
    /// Picks up changes made in Files while MeloRoam was away. Folders scanned within the last
    /// `minimumInterval` are skipped, so returning to the app often stays cheap.
    func rescanLinkedFolders(minimumInterval: TimeInterval = 120) async {
        await waitUntilLoaded()
        guard allowsLinkedFolderAccess, let library else { return }
        await library.openLinkedFolders()
        let queued = pendingImports.contains {
            if case .sync = $0 { return true }
            return false
        }
        guard !queued else { return }
        let due = library.index.folders.filter {
            library.isAvailable($0.id) && Date().timeIntervalSince($0.lastScan ?? .distantPast) > minimumInterval
        }
        guard !due.isEmpty else { return }
        pendingImports += due.map { .sync($0.id, quiet: true) }
        await processImports()
    }
    func unlinkFolder(_ id: String) {
        guard !libraryBusy else { notice = L("Wait for the library operation to finish."); return }
        guard let library else { return }
        do {
            let removed = Set(try library.unlink(id).map(\.id))
            player.removeFromQueue(removed)
            // Playlists keep these songs, hidden until the folder is linked again (see RetiredTrack).
            libraryDidChange()
        } catch { notice = L("The folder couldn’t be unlinked: \(error.localizedDescription)") }
    }
    func showHiddenSongs(inFolder id: String) async {
        guard !libraryBusy else { notice = L("Wait for the library operation to finish."); return }
        do { try library?.showHidden(in: id) } catch { notice = error.localizedDescription; return }
        rescanFolder(id)
    }
    private func syncFolder(_ id: String, in library: LocalMusicLibrary) async -> ImportSummary {
        var summary = ImportSummary()
        do {
            let result = try await library.syncFolder(id) { self.importProgress = $0 }
            // A sibling LRC can change without a change to the music catalog.
            if let song = player.current, library.track(song.id)?.folderID == id,
                library.index.lyricsByTrack[song.id]?.matchesFiles != false
            {
                lyricsRevision += 1
            }
            let removed = Set(result.removed.map(\.id))
            player.removeFromQueue(removed)
            syncPlaylists { $0.removeSongs(removed) }
            if recentlyPlayed.removeTracks(removed) { scheduleSaveRecentlyPlayed() }
            summary.addedIDs = result.addedIDs
            summary.duplicates = result.duplicates
            summary.quotaSkipped = result.quotaSkipped
            summary.moved = result.moved
            summary.missing = result.removed.count
            summary.downloading = result.downloading
            summary.failures = result.failures
        } catch {
            summary.failures = [error.localizedDescription]
        }
        return summary
    }

    // MARK: Folder browser

    /// Top-level imported folders, sorted by name. Unsorted is added by the view when needed.
    var folderRoots: [LibraryFolder] { catalog.folders.roots }
    var hasUnsortedSongs: Bool { catalog.folders.count(in: LibraryFolder.unsortedID) > 0 }
    var folderRootItemCount: Int { folderRoots.count + (hasUnsortedSongs ? 1 : 0) }

    func folder(_ id: String) -> LibraryFolder? { catalog.folders.folder(id) }

    func childFolders(of destination: FolderDestination) -> [LibraryFolder] {
        catalog.folders.children(of: destination.sourceID)
    }

    func directSongs(in destination: FolderDestination) -> [Song] {
        catalog.folders.directSongs(in: destination.sourceID)
    }

    func folderSubtreeSongs(_ destination: FolderDestination) -> [Song] {
        catalog.folders.subtreeSongs(in: destination.sourceID)
    }

    func folderSongCount(_ destination: FolderDestination) -> Int {
        catalog.folders.count(in: destination.sourceID)
    }

    func presentSongRemoval(_ song: Song, anchor: CGRect) {
        removalAnchor = anchor
        folderRemovalRequest = nil
        songRemovalRequest = song
    }

    func requestFolderRemoval(_ destination: FolderDestination, anchor: CGRect = .zero) {
        guard !libraryBusy else {
            notice = L("Wait for the library operation to finish.")
            return
        }
        guard let library else { return }
        let ids = Set(folderSubtreeSongs(destination).map(\.id))
        guard let plan = LibraryRemoval(ids: ids, index: library.index) else {
            notice = L("The library changed. Review the songs and try again.")
            return
        }
        removalAnchor = anchor
        songRemovalRequest = nil
        folderRemovalRequest = FolderRemovalRequest(name: folderName(destination), plan: plan)
    }

    func folderName(_ destination: FolderDestination) -> String {
        switch destination {
        case .unsorted:
            return L("Unsorted")
        case .folder(let id):
            return folder(id)?.name ?? L("Folder")
        }
    }

    func playAll(in destination: FolderDestination) {
        let songs = folderSubtreeSongs(destination)
        guard !songs.isEmpty else { return }
        player.play(songs, at: 0, shuffle: false, source: .folder(destination.sourceID))
    }

    func shuffleFolder(_ destination: FolderDestination) {
        let songs = folderSubtreeSongs(destination)
        guard !songs.isEmpty else { return }
        player.shuffle(songs, source: .folder(destination.sourceID))
    }

    func playSong(_ song: Song, in destination: FolderDestination) {
        let songs = directSongs(in: destination)
        guard let index = songs.firstIndex(where: { $0.id == song.id }) else { return }
        player.playRow(songs, at: index, source: .directFolder(destination.sourceID))
        player.expanded = true
    }

    // MARK: Duplicates

    private func accessibleDuplicateGroups(_ groups: [[LocalTrack]]) -> [[LocalTrack]] {
        if allowsLinkedFolderAccess { return groups }
        return groups.filter { $0.allSatisfy { $0.folderID == nil } }
    }

    /// Returns false when another library operation is running and the scan didn't start.
    @discardableResult func scanDuplicates() async -> Bool {
        await waitUntilLoaded()
        guard FeatureAccessPolicy.canUseDuplicateReview(status: pro.status) else { return false }
        guard !libraryBusy, let library else { return false }
        reviewingDuplicates = true
        duplicateResult = nil
        duplicateScanFailed = false
        duplicateWarnings = []
        defer { reviewingDuplicates = false; Task { await processImports() } }
        // Linked songs can only be checked once their folders are open.
        await library.openLinkedFolders()
        do {
            duplicateWarnings = try await library.refreshFingerprints { checked, total in
                self.duplicateProgress = L("Checked \(checked) of \(total) songs")
            }
            duplicateGroups = accessibleDuplicateGroups(library.index.duplicateGroups)
            similarGroups = accessibleDuplicateGroups(library.index.similarGroups)
        } catch { duplicateWarnings = [error.localizedDescription]; duplicateScanFailed = true }
        return true
    }
    /// A nil selection removes every duplicate after a fresh scan, keeping the oldest copy.
    func removeDuplicates(_ ids: Set<String>? = nil) async {
        await waitUntilLoaded()
        guard FeatureAccessPolicy.canUseDuplicateReview(status: pro.status) else { return }
        guard !libraryBusy, let library, ids?.isEmpty != true else { return }
        reviewingDuplicates = true
        removingDuplicates = true
        duplicateResult = nil
        duplicateScanFailed = false
        defer { reviewingDuplicates = false; removingDuplicates = false; Task { await processImports() } }
        await library.openLinkedFolders()
        do {
            duplicateWarnings = try await library.refreshFingerprints { checked, total in
                self.duplicateProgress = L("Rechecking \(checked) of \(total) songs")
            }
            // Never broaden a confirmation to newly discovered copies, or downgrade a
            // changed identical pair to a similar pair. Both hashes must still match the review.
            let currentGroups = accessibleDuplicateGroups(
                duplicateGroups + (ids == nil ? [] : similarGroups))
            var removed = 0
            var removedBytes: Int64 = 0
            for group in currentGroups {
                // A copy can be in both kinds of group; skip any already removed.
                let group = group.filter { library.track($0.id) != nil }
                let chosen =
                    ids.map { selection in group.filter { selection.contains($0.id) } }
                    ?? Array(group.dropFirst())
                guard !chosen.isEmpty, chosen.count < group.count else { continue }
                let chosenIDs = Set(chosen.map(\.id))
                // The group always keeps at least one copy; queued copies switch to it seamlessly.
                guard let kept = group.first(where: { !chosenIDs.contains($0.id) }) else { continue }
                for track in chosen {
                    do {
                        try await library.removeReviewedCopy(track, keeping: kept)
                        playCounts.remove(track.id, replacingWith: kept.id)
                        player.removeFromQueue([], replacements: [track.id: kept.song])
                        syncPlaylists { $0.replaceSong(track.id, with: kept.id) }
                        if recentlyPlayed.replaceTrack(track.id, with: kept.id) { scheduleSaveRecentlyPlayed() }
                        removed += 1
                        // Linked songs are only hidden, so they free no space.
                        if track.folderID == nil { removedBytes += track.fingerprint?.size ?? 0 }
                    } catch { duplicateWarnings.append("\(track.song.title): \(error.localizedDescription)") }
                    duplicateProgress =
                        removed == 1
                        ? L("Removed 1 copy")
                        : L("Removed \(removed) copies")
                    await Task.yield()
                }
            }
            duplicateGroups = accessibleDuplicateGroups(library.index.duplicateGroups)
            similarGroups = accessibleDuplicateGroups(library.index.similarGroups)
            if removed > 0 {
                PlaybackStorage.save(playCounts, to: LibraryLocations.counts)
                libraryDidChange()
            }
            if removed == 0 {
                duplicateResult = L("No copies removed. The library may have changed.")
            } else {
                let freed = ByteCountFormatter.string(fromByteCount: removedBytes, countStyle: .file)
                duplicateResult =
                    removed == 1
                    ? L("Removed 1 duplicate · \(freed) freed")
                    : L("Removed \(removed) duplicates · \(freed) freed")
            }
        } catch { duplicateWarnings = [error.localizedDescription]; duplicateScanFailed = true }
    }

    // MARK: Songs

    var pendingOrganization: Set<String> { catalog.pendingOrganization }

    var lastBatch: TrackBatch? {
        _ = libraryRevision
        return library?.index.lastBatch
    }

    func performBatch(_ operation: BatchOperation) async throws -> BatchResult {
        guard let library, !libraryBusy else { throw BatchError.stale }
        savingBatch = true
        defer { savingBatch = false; Task { await processImports() } }
        let result = try await library.performBatch(operation)
        if result.artworkChanged {
            artwork.clear()
            artworkRevision = UUID()
            artworkKeysRevision += 1
        }
        refreshLibrary(refreshPlayerMetadata: true, artworkChanged: result.artworkChanged)
        await waitForCatalogUpdate()
        return result
    }

    /// The indexed track for `id`. Reading it updates views when the library changes.
    func track(_ id: String) -> LocalTrack? {
        _ = libraryRevision
        return library?.track(id)
    }
    /// Saves edited tags. Open pages stay put, so the session (and navigation) isn't reset.
    func editTrack(_ id: String, fields: TrackFields, restoringTags: Bool) -> Bool {
        guard !libraryBusy else {
            notice = L("Wait for the library operation to finish.")
            return false
        }
        do {
            try library?.edit(id, fields: fields, restoringTags: restoringTags)
            refreshLibrary(refreshPlayerMetadata: true)
            return true
        } catch {
            notice = L("The song couldn’t be updated: \(error.localizedDescription)")
            return false
        }
    }
    /// Saves edited tags and artwork changes. Open pages stay put, so navigation isn't reset.
    func editTrack(_ id: String, fields: TrackFields, artwork artworkUpdate: TrackArtworkUpdate, restoringTags: Bool)
        async -> Bool
    {
        guard !libraryBusy else {
            notice = L("Wait for the library operation to finish.")
            return false
        }
        do {
            let artworkChanged =
                try await library?.edit(id, fields: fields, artwork: artworkUpdate, restoringTags: restoringTags)
                ?? false
            if artworkChanged {
                self.artwork.clear()
                artworkRevision = UUID()
                artworkKeysRevision += 1
            }
            refreshLibrary(refreshPlayerMetadata: true, artworkChanged: artworkChanged)
            return true
        } catch {
            notice = L("The song couldn’t be updated: \(error.localizedDescription)")
            return false
        }
    }
    /// Reads the original embedded cover directly from the audio file, for restore previews.
    func originalEmbeddedArtwork(for id: String) async -> Data? {
        await library?.originalEmbeddedArtwork(for: id)
    }
    /// What "Remove from MeloRoam" does to this song's file, for the confirmation.
    func removalMessage(for song: Song) -> String {
        guard let folderID = track(song.id)?.folderID else {
            return L("Its file is deleted from MeloRoam’s music folder.")
        }
        let name = library?.index.folder(folderID)?.name ?? L("its folder")
        return L("The file stays in “\(name)”. You can bring it back from Music Folders in Settings.")
    }
    func removeSong(_ song: Song) {
        guard !libraryBusy else {
            notice = L("Wait for the library operation to finish.")
            return
        }
        do {
            guard let library, let track = library.track(song.id) else { return }
            try library.remove(song.id)
            finishRemoval([track])
        } catch { notice = error.localizedDescription }
    }

    func removeLibrarySongs(_ plan: LibraryRemoval, progress: Progress) async throws -> Set<String> {
        guard let library, !libraryBusy else { throw BatchError.stale }
        savingBatch = true
        defer {
            savingBatch = false
            Task { await processImports() }
        }
        let removed = try await library.removeSelected(plan, progress: progress)
        let ids = finishRemoval(removed)
        await library.waitForWrites()
        await waitForCatalogUpdate()
        return ids
    }

    @discardableResult
    private func finishRemoval(_ tracks: [LocalTrack]) -> Set<String> {
        let ids = Set(tracks.map(\.id))
        guard !ids.isEmpty else { return ids }
        if tracks.contains(where: { $0.folderID == nil }) {
            var counts = playCounts
            for track in tracks where track.folderID == nil { counts.remove(track.id) }
            playCounts = counts
            PlaybackStorage.save(counts, to: LibraryLocations.counts)
        }
        player.removeFromQueue(ids)
        syncPlaylists { $0.removeSongs(ids) }
        if recentlyPlayed.removeTracks(ids) { scheduleSaveRecentlyPlayed() }
        libraryDidChange()
        if FeatureAccessPolicy.canCommitNewTrack(existingTrackCount: currentTrackCount, status: pro.status) {
            backgroundQuotaWarning = nil
        }
        return ids
    }
}

func countedSongs(_ count: Int) -> String {
    count == 1 ? L("1 song") : L("\(count) songs")
}

/// "1 song", "2 songs": a count with its noun.
func counted(_ count: Int, _ singular: String, _ plural: String? = nil) -> String {
    "\(count) \(count == 1 ? singular : plural ?? singular + "s")"
}
