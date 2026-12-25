import AVFoundation
import MediaPlayer
import SwiftUI
import MeloRoamCore

/// The three play modes the round button cycles through, in order.
enum PlayMode: CaseIterable, Identifiable, Sendable {
    case shuffle, sequential, repeatOne

    var id: Self { self }
    var symbol: String {
        switch self {
        case .shuffle: "shuffle"
        // Loop arrows: the list plays in order and starts over after the last song.
        case .sequential: "repeat"
        case .repeatOne: "repeat.1"
        }
    }
    var localizedName: String {
        switch self {
        case .shuffle: L("Shuffle")
        case .sequential: L("In Order")
        case .repeatOne: L("Repeat One")
        }
    }
    var next: PlayMode {
        switch self {
        case .shuffle: .sequential
        case .sequential: .repeatOne
        case .repeatOne: .shuffle
        }
    }
}

/// Library, queue and accessory views observe controls without observing the playback clock.
@MainActor
final class PlaybackInterfaceState: ObservableObject {
    @Published fileprivate(set) var queue = PlaybackQueue()
    var current: Song? { queue.current }
    @Published fileprivate(set) var sleep: SleepSetting = .off
    @Published fileprivate(set) var expanded = false
    @Published fileprivate(set) var isPlaying = false
    @Published fileprivate(set) var buffering = false
    @Published fileprivate(set) var error: String?
    @Published fileprivate(set) var feedbackMessage: String?
    /// The playing audio's levels, which drive the visualizer beside the playing song.
    let levels = AudioLevelMeter()
}

@MainActor
final class PlayerStore: ObservableObject {
    let interface = PlaybackInterfaceState()
    @Published private(set) var queue = PlaybackQueue() {
        didSet {
            queueGeneration = UUID()
            interface.queue = queue
            PlaybackStorage.saveQueue(queue)
            updateSequenceLimit()
            remoteCommands?.syncPlaybackModes(shuffled: queue.shuffled, repeatMode: queue.repeatMode)
            if oldValue.current?.id != queue.current?.id { syncFavoriteCommand() }
        }
    }
    @Published private(set) var isPlaying = false {
        didSet { if interface.isPlaying != isPlaying { interface.isPlaying = isPlaying } }
    }
    @Published private(set) var buffering = false {
        didSet { if interface.buffering != buffering { interface.buffering = buffering } }
    }
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var canSeek = false
    @Published private(set) var playbackID = UUID()
    @Published var error: String? {
        didSet { if interface.error != error { interface.error = error } }
    }
    @Published var expanded = false {
        didSet {
            if interface.expanded != expanded { interface.expanded = expanded }
        }
    }
    /// Called once per playback session when a track genuinely starts playing.
    var onTrackStartedPlaying: (@MainActor (Song) -> Void)?
    /// Called when a track finishes naturally (excluding manual skips and seeks to the end).
    var onTrackCompletedNaturally: (@MainActor (Song) -> Void)?
    var onLinkedFolderAccessRequired: (@MainActor (@escaping @MainActor () -> Void) -> Void)?
    private var recordedPlaybackID: UUID?
    private let player = AVPlayer()
    private(set) var queueGeneration = UUID()
    private var widgetTask: Task<Void, Never>?
    private var sequenceTask: Task<Void, Never>?
    private var vorbisPlayback: VorbisPlayback?
    private var sequence: GaplessSequence?
    private var clipStart: Double { sequence?.current.range.start.seconds ?? 0 }
    private var activeItem: AVPlayerItem?
    private var sleepTask: Task<Void, Never>?
    private var session = ListeningSession()
    private var lastSample: Double?
    private var lastSave = Date.distantPast
    private var restoring = false
    private var volumeTask: Task<Void, Never>?
    private var mixTask: Task<Void, Never>?
    private var gains: [URL: Float] = [:]
    var onValidPlay: ((Song) -> Void)?
    var favoriteStatus: ((String) -> Bool?)?
    var onFavoriteChange: ((Song, Bool) -> Void)?
    @Published var transition =
        PlaybackTransition(rawValue: UserDefaults.standard.string(forKey: "transition") ?? "") ?? .standard
    {
        didSet {
            UserDefaults.standard.set(transition.rawValue, forKey: "transition")
            guard transition != oldValue else { return }
            if activeItem != nil || sequenceTask != nil {
                if transition == .gapless || oldValue == .gapless {
                    reloadCurrent(autoplay: wantsPlayback)
                } else if let item = activeItem {
                    meterAudio(of: item.asset, item: item)
                }
            }
        }
    }
    @Published var leveling = UserDefaults.standard.bool(forKey: "leveling") {
        didSet {
            UserDefaults.standard.set(leveling, forKey: "leveling")
            updateVolume()
        }
    }
    let audioEffects = AudioEffectsProcessor()
    private var library: LocalMusicLibrary?
    private var periodic: Any?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var notifications: [NSObjectProtocol] = []
    private var remoteCommands: RemotePlaybackCommands?
    private var artworkTask: Task<Void, Never>?
    private var assetTimingTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private let artwork: ArtworkCache
    private var mediaArtwork: MPMediaItemArtwork?
    private var artworkRevision: UUID?
    private var placeholderArtwork: MPMediaItemArtwork?
    var artworkTheme: AppColorThemeOption = .systemDefault {
        didSet {
            guard artworkTheme != oldValue else { return }
            placeholderArtwork = nil
            if mediaArtwork == nil { updateNowPlaying(force: true) }
        }
    }
    private var publication = NowPlayingPublication()
    private var timeline = PlaybackTimeline()
    private var resumeAfterInterruption = false
    private var wantsPlayback = false
    private var bufferingTask: Task<Void, Never>?
    private var atEnd = false
    private var endDuringSeek = false
    private var seekedNearEnd = false
    private let reviewPromptPolicy = ReviewPromptPolicy()
    /// A position to restore once the next item is ready, used when a queued copy is swapped.
    private var pendingStart: Double?
    var current: Song? { queue.current }

    init(artwork: ArtworkCache) {
        self.artwork = artwork
        configurePlayerObservation()
        configureAudioObservation()
        remoteCommands = RemotePlaybackCommands(player: self)
    }

    private func configurePlayerObservation() {
        player.actionAtItemEnd = .pause
        periodic = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main
        ) { [weak self] _ in
            // This callback is delivered on main. Read the current item/time now rather than
            // enqueueing a captured timestamp that may belong to an earlier seek or track.
            MainActor.assumeIsolated { self?.tick() }
        }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) {
            [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                switch player.timeControlStatus {
                case .playing:
                    self.bufferingTask?.cancel()
                    self.bufferingTask = nil
                    if !self.isPlaying { self.isPlaying = true }
                    if self.buffering { self.buffering = false }
                    self.recordStart()
                case .waitingToPlayAtSpecifiedRate:
                    if self.wantsPlayback {
                        // Local files start within a few frames; delay the spinner so track switches don't flash.
                        if !self.isPlaying { self.isPlaying = true }
                        if self.bufferingTask == nil, !self.buffering {
                            let id = self.playbackID
                            self.bufferingTask = Task { [weak self] in
                                try? await Task.sleep(for: .milliseconds(180))
                                guard let self, !Task.isCancelled, self.playbackID == id,
                                    self.wantsPlayback,
                                    self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                                else { return }
                                self.buffering = true
                            }
                        }
                    } else {
                        self.bufferingTask?.cancel()
                        self.bufferingTask = nil
                        if self.isPlaying { self.isPlaying = false }
                        if self.buffering { self.buffering = false }
                    }
                case .paused:
                    self.bufferingTask?.cancel()
                    self.bufferingTask = nil
                    if self.buffering { self.buffering = false }
                    if !self.wantsPlayback, self.isPlaying { self.isPlaying = false }
                @unknown default:
                    break
                }
                self.tick()
                self.updateNowPlaying()
            }
        }
        notifications.append(
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
            ) { [weak self] event in
                let item = event.object as? AVPlayerItem
                MainActor.assumeIsolated {
                    guard let self, let item, item === self.activeItem else { return }
                    self.didReachEnd(item)
                }
            })
        notifications.append(
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.timeJumpedNotification, object: nil, queue: .main
            ) { [weak self] event in
                let item = event.object as? AVPlayerItem
                MainActor.assumeIsolated {
                    guard let self, let item, item === self.player.currentItem,
                        self.timeline.pendingSeek == nil
                    else { return }
                    self.tick()
                    self.updateNowPlaying(force: true)
                }
            })
        notifications.append(
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main
            ) { [weak self] event in
                let item = event.object as? AVPlayerItem
                MainActor.assumeIsolated {
                    guard let self, let item, item === self.player.currentItem else {
                        return
                    }
                    self.fail(L("Playback was interrupted. Try this track again."))
                }
            })
    }

    private func configureAudioObservation() {
        #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                notifications.append(
                    NotificationCenter.default.addObserver(
                        forName: AVAudioSession.didBecomeInactiveNotification, object: nil, queue: .main
                    ) { [weak self] event in
                        guard
                            let context = event.userInfo?[AVAudioSession.deactivationContextKey]
                                as? AVAudioSession.DeactivationContext,
                            context.source == .system
                        else { return }
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            self.resumeAfterInterruption = self.resumeAfterInterruption || self.wantsPlayback
                            self.wantsPlayback = false
                            self.player.pause()
                        }
                    })
                notifications.append(
                    NotificationCenter.default.addObserver(
                        forName: AVAudioSession.resumptionRecommendationNotification, object: nil, queue: .main
                    ) { [weak self] event in
                        guard
                            let context = event.userInfo?[AVAudioSession.resumptionContextKey]
                                as? AVAudioSession.ResumptionContext
                        else { return }
                        let shouldResume = context.recommendation == .shouldResume
                        MainActor.assumeIsolated {
                            guard let self, self.resumeAfterInterruption else { return }
                            self.resumeAfterInterruption = false
                            if shouldResume { self.resume() } else { self.wantsPlayback = false }
                        }
                    })
            } else {
                observeStandardAudioInterruptions()
            }
        #else
            observeStandardAudioInterruptions()
        #endif
        notifications.append(
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
            ) { [weak self] event in
                let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    MainActor.assumeIsolated { self?.pause() }
                }
            })
    }

    private func observeStandardAudioInterruptions() {
        notifications.append(
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] event in
                let typeValue = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let optionsValue = event.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                MainActor.assumeIsolated {
                    guard let self, let typeValue,
                        let type = AVAudioSession.InterruptionType(rawValue: typeValue)
                    else { return }
                    switch type {
                    case .began:
                        self.resumeAfterInterruption = self.resumeAfterInterruption || self.wantsPlayback
                        self.wantsPlayback = false
                        self.player.pause()
                        self.tick()
                        self.updateNowPlaying()
                    case .ended:
                        guard self.resumeAfterInterruption else { return }
                        self.resumeAfterInterruption = false
                        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
                        if options.contains(.shouldResume) {
                            self.resume()
                        } else {
                            self.wantsPlayback = false
                        }
                    @unknown default: break
                    }
                }
            })
    }

    func configure(library: LocalMusicLibrary?) { self.library = library }

    func syncFavoriteCommand() {
        let id = current?.id
        remoteCommands?.syncFavorite(songID: id, selected: id.flatMap { favoriteStatus?($0) })
    }
    func refreshMetadata(_ songs: [Song], artworkChanged: Bool = false) {
        let previous = current
        queue.refreshMetadata(songs)
        let refreshCover = artworkChanged || current?.coverArt != previous?.coverArt
        if refreshCover {
            artworkTask?.cancel()
            if previous?.coverArt != current?.coverArt {
                mediaArtwork = nil
                artworkRevision = nil
            }
            if let id = current?.coverArt, let library {
                loadArtwork(id: id, library: library, playbackID: playbackID)
            }
        }
        if let current, let library,
            refreshCover || previous?.title != current.title || previous?.artistName != current.artistName
        {
            updateWidget(song: current, library: library)
        }
        updateNowPlaying(force: true)
    }
    func play(_ songs: [Song], at index: Int = 0, shuffle: Bool = false, source: PlaybackSource? = nil) {
        guard !songs.isEmpty else { return }
        queue.replace(songs, startingAt: index, shuffle: shuffle, source: source)
        loadCurrent()
    }

    /// Starts playing a list from its Play button, honoring Shuffle if the user already chose it.
    func playList(_ songs: [Song], source: PlaybackSource? = nil) {
        guard !songs.isEmpty else { return }
        if queue.shuffled {
            shuffle(songs, source: source)
        } else {
            play(songs, at: 0, shuffle: false, source: source)
        }
    }

    /// Playing a song from a list, as its row does. Tapping the song that's already playing keeps
    /// it where it is (resuming if paused) instead of starting it over.
    func playRow(_ songs: [Song], at index: Int, source: PlaybackSource? = nil) {
        guard songs.indices.contains(index) else { return }
        if carriesOn(with: songs[index]) {
            var updated = queue
            let sourceChanged = updated.source != source
            updated.source = source
            if updated.sync(with: songs) || sourceChanged {
                queue = updated
                updateNowPlaying(force: true)
            }
            return
        }
        play(songs, at: index, shuffle: queue.shuffled, source: source)
    }

    /// Keeps the active queue aligned when its source collection is edited, sorted, or receives imports.
    func syncQueue(for source: PlaybackSource, songs: [Song]) {
        guard queue.source == source, queue.current != nil else { return }
        var updated = queue
        guard updated.sync(with: songs) else { return }
        queue = updated
        updateNowPlaying(force: true)
    }

    func clearSource() {
        guard queue.source != nil else { return }
        queue.source = nil
    }

    /// True when `song` is the current one, so the taps that pick it needn't load it again.
    private func carriesOn(with song: Song) -> Bool {
        guard current?.id == song.id else { return false }
        if !wantsPlayback { resume() }
        return true
    }

    /// Plays the songs in random order, starting from a random one.
    func shuffle(_ songs: [Song], source: PlaybackSource? = nil) {
        guard !songs.isEmpty else { return }
        play(songs, at: Int.random(in: songs.indices), shuffle: true, source: source)
    }

    /// Queues the songs right after the current one, in order. With nothing playing they play now.
    func playNext(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        guard current != nil else { return play(songs) }
        queue.append(songs, next: true)
        updateNowPlaying(force: true)
        showFeedback(
            songs.count == 1
                ? L("Playing Next")
                : L("Added \(songs.count) songs to Play Next")
        )
    }

    private func showFeedback(_ message: String) {
        feedbackTask?.cancel()
        interface.feedbackMessage = message
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            self?.interface.feedbackMessage = nil
        }
    }

    /// Removes a song from Up Next; `index` is its position in the queue.
    func removeFromUpNext(at index: Int, songID: String) {
        guard queue.upcoming.indices.contains(index), queue.songs[index].id == songID else { return }
        queue.removeUpcoming(at: [index])
        updateNowPlaying(force: true)
    }
    func clearUpNext() {
        queue.clearUpcoming()
        updateNowPlaying(force: true)
    }
    func toggleShuffle() { queue.toggleShuffle() }

    /// Sets shuffle directly for system controls such as CarPlay, keeping the existing mode rules.
    func setShuffleEnabled(_ enabled: Bool) {
        guard queue.current != nil, queue.shuffled != enabled else { return }
        queue.toggleShuffle()
        updateNowPlaying(force: true)
    }

    /// Sets the queue's repeat mode directly for system controls such as CarPlay.
    func setRepeatMode(_ mode: RepeatMode) {
        guard queue.current != nil else { return }
        // The app keeps shuffle and repeat-one mutually exclusive, as the phone's play button does.
        if mode == .one && queue.shuffled { queue.toggleShuffle() }
        guard queue.repeatMode != mode else { return }
        queue.repeatMode = mode
        updateNowPlaying(force: true)
    }

    /// The mode the round play-mode button shows: shuffle, in order, or repeat one.
    var playMode: PlayMode {
        if queue.shuffled { return .shuffle }
        return queue.repeatMode == .one ? .repeatOne : .sequential
    }

    /// Advances to the next play mode. With nothing playing, `songs` start in the new mode.
    func cyclePlayMode(over songs: [Song] = [], source: PlaybackSource? = nil) {
        setPlayMode(playMode.next, over: songs, source: source)
    }

    /// Applies `mode` without interrupting what is playing; starts `songs` when the queue is empty.
    func setPlayMode(_ mode: PlayMode, over songs: [Song] = [], source: PlaybackSource? = nil) {
        guard queue.current != nil else {
            guard !songs.isEmpty else { return }
            let start = mode == .shuffle ? Int.random(in: songs.indices) : 0
            play(songs, at: start, shuffle: mode == .shuffle, source: source)
            apply(mode)
            return
        }
        apply(mode)
    }

    /// Sets the queue's order and repeat flags. Order and loop flag move together so the button's
    /// three states always describe the queue exactly.
    private func apply(_ mode: PlayMode) {
        switch mode {
        case .shuffle:
            queue.repeatMode = .all
            if !queue.shuffled { queue.toggleShuffle() }
        case .sequential:
            // In order, restarting at the first song after the last.
            queue.repeatMode = .all
            if queue.shuffled { queue.toggleShuffle() }
        case .repeatOne:
            queue.repeatMode = .one
            if queue.shuffled { queue.toggleShuffle() }
        }
    }

    func select(_ index: Int) {
        guard queue.songs.indices.contains(index) else { return }
        // Play Next can contain another occurrence of the current track.
        if index == queue.index {
            if !wantsPlayback { resume() }
            return
        }
        queue.select(index)
        loadCurrent()
    }

    func toggle() { wantsPlayback ? pause() : resume() }
    func pause() {
        wantsPlayback = false
        resumeAfterInterruption = false
        bufferingTask?.cancel()
        bufferingTask = nil
        if isPlaying { isPlaying = false }
        if buffering { buffering = false }
        player.pause()
        tick()
        saveProgress()
        updateNowPlaying()
    }
    func resume() {
        guard current != nil else { return }
        restoring = false
        if error != nil || (activeItem == nil && sequenceTask == nil) {
            retry()
            return
        }
        do {
            try activateAudio()
            resumeAfterInterruption = false
            if atEnd { loadCurrent(); return }
            wantsPlayback = true
            if pendingStart == nil && activeItem != nil { player.play() }
            updateSequenceLimit()
            updateNowPlaying()
        } catch { fail(L("Audio playback could not start. Try again.")) }
    }

    func retry() { reloadCurrent(autoplay: true) }

    private func reloadCurrent(autoplay: Bool) {
        let sleep = interface.sleep
        let start = atEnd ? 0 : pendingStart ?? elapsed
        loadCurrent(autoplay: autoplay, at: start, continuing: atEnd ? nil : session)
        if sleep == .endOfTrack { setSleep(sleep) }
    }

    func seek(_ seconds: Double) {
        guard let item = player.currentItem, item.status == .readyToPlay else { return }
        refreshTiming(for: item)
        guard canSeek else { return }
        guard let request = timeline.beginSeek(to: seconds) else { return }
        let playbackID = playbackID
        lastSample = nil
        atEnd = false
        updateSequenceLimit()
        endDuringSeek = false
        seekedNearEnd = reviewPromptPolicy.isSeekNearEnd(target: request.target, duration: timeline.duration)
        publishTimeline()
        // Mark the new request before cancelling: cancellation can immediately complete an old seek.
        item.cancelPendingSeeks()
        player.seek(
            to: CMTime(seconds: clipStart + request.target, preferredTimescale: 48000), toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self, weak item] finished in
            Task { @MainActor in
                guard let self, let item, self.playbackID == playbackID, self.player.currentItem === item,
                    self.timeline.completeSeek(request, at: item.currentTime().seconds - self.clipStart)
                else { return }
                self.publishTimeline()
                self.lastSample = self.elapsed
                self.saveProgress()
                self.updateNowPlaying()
                let reachedEnd = self.endDuringSeek
                self.endDuringSeek = false
                if finished && reachedEnd { self.didReachEnd(item, fromSeek: true) }
            }
        }
        updateNowPlaying()
    }

    func previous() {
        if queue.previous() {
            loadCurrent()
        } else {
            seek(0)
        }
    }

    func next(automatic: Bool = false) {
        if queue.advance(automatic: automatic) {
            loadCurrent()
        } else if automatic {
            pause()
            atEnd = true
            tick()
        }
    }

    /// Takes removed songs out of the queue without interrupting playback. A removed current song
    /// gives way to the next one in the same play/pause state; a replaced copy resumes where it was.
    func removeFromQueue(_ ids: Set<String>, replacements: [String: Song] = [:]) {
        guard current != nil else { return }
        let playing = wantsPlayback
        switch queue.remove(ids, replacements: replacements) {
        case .unchanged: break
        case .replaced: reloadCurrent(autoplay: playing)
        case .advanced: loadCurrent(autoplay: playing)
        case .ended: stop()
        }
    }

    func cycleRepeat() {
        switch queue.repeatMode {
        case .off: queue.repeatMode = .all
        case .all: queue.repeatMode = .one
        case .one: queue.repeatMode = .off
        }
    }

    func stop() {
        setSleep(.off)
        restoring = false
        activeItem = nil
        sequence = nil
        playbackID = UUID()
        timeline.reset(duration: 0)
        wantsPlayback = false
        resumeAfterInterruption = false
        atEnd = false
        endDuringSeek = false
        seekedNearEnd = false
        pendingStart = nil
        canSeek = false
        player.currentItem?.cancelPendingSeeks()
        player.pause()
        player.replaceCurrentItem(with: nil)
        cancelItemWork()
        mediaArtwork = nil
        artworkRevision = nil
        publication.reset()
        widgetTask?.cancel()
        PlaybackWidget.clear()
        queue = PlaybackQueue()
        elapsed = 0
        duration = 0
        isPlaying = false
        buffering = false
        error = nil
        expanded = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func cancelItemWork() {
        volumeTask?.cancel()
        mixTask?.cancel()
        vorbisPlayback = nil
        sequenceTask?.cancel()
        sequenceTask = nil
        itemStatusObservation = nil
        bufferingTask?.cancel()
        bufferingTask = nil
        assetTimingTask?.cancel()
        assetTimingTask = nil
        artworkTask?.cancel()
        artworkTask = nil
    }

    private func activateAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try session.setActive(true)
    }

    private func loadCurrent(
        autoplay: Bool = true, at start: Double = 0,
        continuing: ListeningSession? = nil
    ) {
        guard let song = current, let library else { return }
        if autoplay { restoring = false }
        if interface.sleep == .endOfTrack { setSleep(.off) }
        session = continuing ?? ListeningSession()
        lastSample = start
        let playbackID = UUID()
        self.playbackID = playbackID
        if continuing != nil && start > 0 { recordedPlaybackID = playbackID }
        timeline.reset(duration: Double(song.duration ?? 0))
        publishTimeline()
        error = nil
        canSeek = false
        resumeAfterInterruption = false
        wantsPlayback = autoplay
        if !autoplay {
            isPlaying = false
            buffering = false
        }
        atEnd = false
        endDuringSeek = false
        seekedNearEnd = false
        pendingStart = start > 0 ? start : nil
        mediaArtwork = nil
        artworkRevision = nil
        cancelItemWork()
        sequence = nil
        activeItem = nil
        player.actionAtItemEnd = .pause
        player.currentItem?.cancelPendingSeeks()
        player.pause()
        player.replaceCurrentItem(with: nil)
        saveProgress()
        updateWidget(song: song, library: library)
        do {
            // Leave other apps' audio alone when the new item starts paused.
            if autoplay { try activateAudio() }
            let url = try library.fileURL(song.id)
            guard FileManager.default.fileExists(atPath: url.path) else { throw LocalLibraryError.missing }
            let vorbis = library.track(song.id)?.metadata?.oggCodec == .vorbis
            let gapless = transition == .gapless && queue.repeatMode != .one && !queue.upcoming.isEmpty
            guard vorbis || gapless else {
                install(makeItem(url))
                return
            }
            let upcoming = queue.upcoming
            sequenceTask = Task { [weak self] in
                do {
                    let decoded = vorbis ? try await VorbisPlayback.prepare(url) : nil
                    try Task.checkCancellation()
                    let source = decoded?.url ?? url
                    let result = gapless
                        ? await GaplessSequence.prepare(first: song, url: source, upcoming: upcoming, library: library)
                        : nil
                    guard let self, !Task.isCancelled, self.playbackID == playbackID else { return }
                    sequenceTask = nil
                    vorbisPlayback = decoded
                    sequence = result
                    install(result.map { AVPlayerItem(asset: $0.asset) } ?? makeItem(source))
                } catch {
                    guard let self, !Task.isCancelled, self.playbackID == playbackID else { return }
                    sequenceTask = nil
                    fail(error.localizedDescription)
                }
            }
        } catch LocalLibraryError.linkedFolderAccessRequired {
            fail(LocalLibraryError.linkedFolderAccessRequired.localizedDescription)
            guard !restoring else { return }
            onLinkedFolderAccessRequired? { [weak self] in
                guard let self, self.playbackID == playbackID else { return }
                self.loadCurrent(autoplay: autoplay, at: start, continuing: self.session)
            }
        } catch LocalLibraryError.folderUnavailable where !library.foldersOpened {
            // Linked folders open in the background at launch; try once more when they're ready.
            // They're open by then, so a second failure reports normally instead of retrying.
            Task {
                await library.openLinkedFolders()
                guard self.playbackID == playbackID else { return }
                loadCurrent(autoplay: wantsPlayback, at: start, continuing: session)
            }
        } catch let error as LocalLibraryError {
            // Linked-folder problems say what to do (reconnect the folder, or wait for iCloud).
            fail(error.localizedDescription)
        } catch {
            fail(L("Playback could not start. Check that the imported file is still available."))
        }
    }

    private func install(_ item: AVPlayerItem) {
        activeItem = item
        if let sequence { timeline.updatePreciseDuration(sequence.current.range.duration.seconds) }
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                self.refreshTiming(for: item)
                if item.status == .readyToPlay, let start = self.pendingStart {
                    self.pendingStart = nil
                    self.seek(start)
                    if self.wantsPlayback { self.player.play() }
                }
                if item.status == .failed {
                    if let clip = self.sequence?.current {
                        self.pendingStart = self.elapsed > 0 ? self.elapsed : self.pendingStart
                        if let decoded = clip.vorbisPlayback { self.vorbisPlayback = decoded }
                        self.sequence = nil
                        self.install(self.makeItem(clip.url))
                    } else {
                        self.fail(L("This audio format could not be played. Import a supported file and try again."))
                    }
                }
            }
        }
        player.replaceCurrentItem(with: item)
        updateSequenceLimit()
        updateVolume()
        if wantsPlayback && pendingStart == nil && transition == .standard { player.play() }
        updateNowPlaying()
        if sequence == nil { loadPreciseTiming(asset: item.asset, item: item, playbackID: playbackID) }
        meterAudio(of: item.asset, item: item)
        if let id = current?.coverArt, let library {
            loadArtwork(id: id, library: library, playbackID: playbackID)
        }
    }

    /// Feeds the item's audio through the effects processor and into the visualizer. It's set once
    /// the audio track has loaded, which doesn't interrupt playback.
    private func meterAudio(of asset: AVAsset, item: AVPlayerItem) {
        let meter = interface.levels
        let effects = audioEffects
        meter.reset()
        mixTask?.cancel()
        mixTask = Task { [weak self, weak item] in
            let track = try? await asset.loadTracks(withMediaType: .audio).first
            let duration = try? await asset.load(.duration)
            guard let self, let item, activeItem === item, !Task.isCancelled else { return }
            if let track {
                item.audioMix = effects.audioMix(
                    for: track, meter: meter,
                    fadeDuration: transition == .fade ? duration?.seconds ?? 0 : 0)
            }
            if wantsPlayback && pendingStart == nil && player.rate == 0 && !atEnd { player.play() }
            updateSequenceLimit()
        }
    }

    private func loadPreciseTiming(asset: AVAsset, item: AVPlayerItem, playbackID: UUID) {
        assetTimingTask = Task { [weak self, weak item] in
            do {
                let (duration, precise) = try await asset.load(.duration, .providesPreciseDurationAndTiming)
                guard !Task.isCancelled, precise, let self, let item,
                    self.playbackID == playbackID, self.player.currentItem === item
                else { return }
                self.timeline.updatePreciseDuration(duration.seconds)
                self.refreshTiming(for: item)
                self.tick()
                self.updateNowPlaying()
            } catch { /* Library duration remains available when precise timing cannot load. */  }
        }
    }

    private func loadArtwork(id: String, library: LocalMusicLibrary, playbackID: UUID) {
        let artwork = artwork
        artworkTask = Task { [weak self] in
            let image = await artwork.image(id: id, library: library, size: 1024)
            guard !Task.isCancelled, let self, self.playbackID == playbackID else { return }
            self.mediaArtwork = image.map(Self.mediaArtwork)
            // A failed read also completes the lookup and should publish the fallback.
            self.artworkRevision = UUID()
            self.updateNowPlaying()
        }
    }

    private func nowPlayingArtwork(for song: Song) -> MPMediaItemArtwork? {
        if let mediaArtwork { return mediaArtwork }
        // Avoid flashing the placeholder while a real cover is still loading.
        guard song.coverArt == nil || artworkRevision != nil else { return nil }
        if let placeholderArtwork { return placeholderArtwork }

        let renderer = ImageRenderer(
            content: ArtworkPlaceholder()
                .environment(\.appTheme, AppTheme.fallback.player(for: artworkTheme))
                .frame(width: 1024, height: 1024))
        renderer.isOpaque = true
        placeholderArtwork = renderer.uiImage.map(Self.mediaArtwork)
        return placeholderArtwork
    }

    /// MediaPlayer asks for the artwork on a background queue, so the provider closure must not be
    /// MainActor-isolated; building it from a nonisolated context avoids the runtime queue assertion.
    /// The system lays out its lock-screen artwork slot from the artwork's aspect ratio and asks for
    /// a specific size, so both must be square at the full resolution we can supply. A raw non-square
    /// cover makes the slot wide and the art shrink inside it, and undersized bounds drop the art into
    /// the compact slot.
    private nonisolated static func mediaArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        let square = squareCover(image)
        let bounds = square.size
        return MPMediaItemArtwork(boundsSize: bounds) { requested in
            let side = min(requested.width, requested.height)
            let target = CGSize(width: side, height: side)
            guard side > 0, side < bounds.width else { return square }
            return square.preparingThumbnail(of: target) ?? square
        }
    }

    /// Matches the square, center-filled framing used by `ArtworkView` so system surfaces show the
    /// same cover crop instead of the source image's original canvas.
    private nonisolated static func squareCover(_ image: UIImage) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0, size.width != size.height else { return image }
        let side = min(size.width, size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { _ in
            image.draw(
                in: CGRect(
                    x: (side - size.width) / 2, y: (side - size.height) / 2,
                    width: size.width, height: size.height))
        }
    }

    private func tick() {
        guard current != nil, let item = player.currentItem, item === activeItem,
            item.status == .readyToPlay, pendingStart == nil
        else { return }
        refreshTiming(for: item)
        advanceWithinSequence(at: item.currentTime().seconds)
        guard timeline.tick(at: item.currentTime().seconds - clipStart) else {
            return
        }
        publishTimeline()
        if player.timeControlStatus == .playing {
            recordStart()
            creditPlayback(at: elapsed)
            if Date().timeIntervalSince(lastSave) >= 5 { saveProgress() }
        }
    }

    private func refreshTiming(for item: AVPlayerItem) {
        let oldDuration = timeline.duration
        if sequence == nil, item.status == .readyToPlay { timeline.updateAssetDuration(item.duration.seconds) }
        let available = item.status == .readyToPlay && timeline.duration > 0 && error == nil
        if canSeek != available { canSeek = available }
        publishTimeline()
        if timeline.duration != oldDuration { updateNowPlaying() }
    }

    private func publishTimeline() {
        if elapsed != timeline.elapsed { elapsed = timeline.elapsed }
        if duration != timeline.duration { duration = timeline.duration }
    }

    private func fail(_ message: String) {
        wantsPlayback = false
        resumeAfterInterruption = false
        bufferingTask?.cancel()
        bufferingTask = nil
        if isPlaying { isPlaying = false }
        if buffering { buffering = false }
        endDuringSeek = false
        if let request = timeline.pendingSeek {
            timeline.completeSeek(request, at: player.currentTime().seconds - clipStart)
            publishTimeline()
        }
        player.currentItem?.cancelPendingSeeks()
        player.pause()
        canSeek = false
        error = message
        updateNowPlaying()
    }

    private func didReachEnd(_ item: AVPlayerItem, fromSeek: Bool = false) {
        guard player.currentItem === item else { return }
        if timeline.pendingSeek != nil {
            endDuringSeek = true
            return
        }
        advanceWithinSequence(at: item.currentTime().seconds)
        let end = sequence?.current.range.duration.seconds ?? item.duration.seconds
        let position = item.currentTime().seconds - clipStart
        // An end notification queued before a backward seek must not skip the current song.
        guard !end.isFinite || end <= 0 || position >= end - 0.25 else { return }
        creditPlayback(at: position)
        let finishedSong = current
        let isNaturalCompletion = !fromSeek && !seekedNearEnd && wantsPlayback
        seekedNearEnd = false
        if interface.sleep == .endOfTrack {
            atEnd = true
            pause()
            setSleep(.off)
        } else if wantsPlayback {
            next(automatic: true)
        } else {
            atEnd = true
            tick()
        }
        if isNaturalCompletion, let finishedSong {
            onTrackCompletedNaturally?(finishedSong)
        }
    }

    private func updateNowPlaying(force: Bool = false) {
        guard !restoring, let song = current else { return }
        let rate: Float =
            timeline.pendingSeek == nil && error == nil && wantsPlayback && player.timeControlStatus == .playing
            ? player.rate : 0
        let state = NowPlayingPublication.State(
            playbackID: playbackID, duration: duration, rate: rate,
            artworkRevision: artworkRevision, seekID: timeline.pendingSeek?.id,
            failed: error != nil)
        guard publication.shouldPublish(state, force: force) else { return }
        // Capture the precise reference time on transport changes rather than the last UI tick.
        let actualTime = player.currentItem?.currentTime().seconds ?? .nan
        let position = timeline.pendingSeek == nil && actualTime.isFinite ? max(0, actualTime - clipStart) : elapsed
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title, MPMediaItemPropertyArtist: song.artistName,
            MPMediaItemPropertyAlbumTitle: song.album ?? "", MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: duration > 0 ? min(duration, position) : position,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        info[MPMediaItemPropertyArtwork] = nowPlayingArtwork(for: song)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

}

extension PlayerStore {
    enum RestoreOutcome {
        case noSavedQueue, restored, unavailable, unreadable, corrupted
    }
    func restore(in songs: [String: Song]) -> RestoreOutcome {
        switch PlaybackQueue.Snapshot.read(from: LibraryLocations.queue) {
        case .missing:
            PlaybackWidget.clear()
            return .noSavedQueue
        case .unreadable:
            // A transient I/O error should leave the queue and position intact for the next launch.
            return .unreadable
        case .corrupted:
            PlaybackStorage.saveQueue(PlaybackQueue())
            PlaybackWidget.clear()
            return .corrupted
        case .value(let saved):
            guard let restored = saved.resolve(in: songs) else {
                PlaybackStorage.saveQueue(PlaybackQueue())
                PlaybackWidget.clear()
                return .unavailable
            }
            let last = PlaybackStorage.read(PlaybackStorage.Position.self, from: LibraryLocations.position)
            let position = last?.songID == restored.current?.id ? last : nil
            restoring = true
            queue = restored
            loadCurrent(autoplay: false, at: position?.seconds ?? 0, continuing: position?.session)
            return error == nil ? .restored : .unavailable
        }
    }

    func saveProgress() {
        guard let current else { return }
        lastSave = Date()
        let saved = PlaybackStorage.Position(
            songID: current.id, seconds: atEnd ? 0 : pendingStart ?? elapsed,
            session: atEnd ? ListeningSession() : session)
        PlaybackStorage.save(saved, to: LibraryLocations.position)
    }

    func setSleep(_ setting: SleepSetting) {
        sleepTask?.cancel()
        interface.sleep = setting
        updateSequenceLimit()
        if case .deadline(let date) = setting {
            sleepTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow)))
                guard let self, !Task.isCancelled, interface.sleep == setting else { return }
                setSleep(.off)
                pause()
            }
        }
    }

    func moveUpcoming(from: Int, to: Int, generation: UUID) {
        guard generation == queueGeneration else { return }
        queue.moveUpcoming(from: from, to: to)
        updateNowPlaying(force: true)
    }

    private func recordStart() {
        guard player.timeControlStatus == .playing, let current, recordedPlaybackID != playbackID else { return }
        recordedPlaybackID = playbackID
        onTrackStartedPlaying?(current)
    }

    private func creditPlayback(at time: Double) {
        guard time.isFinite, timeline.pendingSeek == nil, let current else { return }
        defer { lastSample = time }
        guard let previous = lastSample, session.listen(seconds: time - previous, duration: duration) else { return }
        onValidPlay?(current)
        saveProgress()
    }

    private func makeItem(_ url: URL) -> AVPlayerItem {
        AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
    }

    /// Changing the queue or a timer truncates only the future part of the asset.
    private func updateSequenceLimit() {
        guard let sequence, let item = activeItem else { return }
        let limit =
            atEnd || interface.sleep == .endOfTrack || queue.repeatMode == .one
            || sequence.next?.id != queue.automaticNext?.id
        let end = limit ? sequence.current.range.end : CMTime.invalid
        if item.forwardPlaybackEndTime.isValid != end.isValid || (end.isValid && item.forwardPlaybackEndTime != end) {
            item.forwardPlaybackEndTime = end
        }
    }

    /// Move the public queue and track clock without touching the running audio pipeline.
    private func advanceWithinSequence(at time: Double) {
        guard !atEnd, timeline.pendingSeek == nil, let library else { return }
        while let run = sequence, let next = run.next, time >= run.current.range.end.seconds,
            interface.sleep != .endOfTrack, queue.repeatMode != .one, queue.automaticNext?.id == next.id
        {
            let finished = current
            let natural = wantsPlayback && !seekedNearEnd
            creditPlayback(at: run.current.range.duration.seconds)
            sequence?.index += 1
            _ = queue.advance(automatic: true)
            playbackID = UUID()
            session = ListeningSession()
            lastSample = 0
            seekedNearEnd = false
            timeline.reset(duration: next.range.duration.seconds)
            publishTimeline()
            saveProgress()
            artworkTask?.cancel()
            mediaArtwork = nil
            artworkRevision = nil
            if let current {
                updateWidget(song: current, library: library)
                if let id = current.coverArt { loadArtwork(id: id, library: library, playbackID: playbackID) }
            }
            updateVolume()
            updateNowPlaying(force: true)
            recordStart()
            if natural, let finished { onTrackCompletedNaturally?(finished) }
        }
    }

    private func updateVolume() {
        volumeTask?.cancel()
        player.volume = 1
        guard leveling, let item = activeItem, let url = sequence?.current.url ?? (item.asset as? AVURLAsset)?.url
        else { return }
        if let gain = gains[url] { player.volume = gain; return }
        let worker = Task.detached(priority: .utility) { LevelAnalyzer.gain(for: url) }
        volumeTask = Task { [weak self, weak item] in
            let gain = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, !Task.isCancelled, let item, item === activeItem, leveling else { return }
            if gains.count >= 256 { gains.removeAll(keepingCapacity: true) }
            gains[url] = gain
            player.volume = gain
        }
    }

    private func updateWidget(song: Song, library: LocalMusicLibrary) {
        widgetTask?.cancel()
        widgetTask = Task { [weak self] in
            guard let self else { return }
            var cover: UIImage?
            if let id = song.coverArt { cover = await artwork.image(id: id, library: library, size: 300) }
            guard !Task.isCancelled, current?.id == song.id else { return }
            PlaybackWidget.publish(song, cover: cover)
        }
    }
}
