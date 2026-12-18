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
            interface.queue = queue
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
                    if let song = self.current, self.recordedPlaybackID != self.playbackID {
                        self.recordedPlaybackID = self.playbackID
                        self.onTrackStartedPlaying?(song)
                    }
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
                    guard let self, let item, item === self.player.currentItem else {
                        return
                    }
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
    func refreshMetadata(_ songs: [Song], artworkChanged: Bool = false) {
        let oldArtwork = current?.coverArt
        queue.refreshMetadata(songs)
        if artworkChanged || current?.coverArt != oldArtwork {
            artworkTask?.cancel()
            if let id = current?.coverArt, let library {
                loadArtwork(id: id, library: library, playbackID: playbackID)
            } else {
                mediaArtwork = nil
                artworkRevision = nil
            }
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
    func removeFromUpNext(at index: Int) { queue.removeUpcoming(at: [index]) }
    func clearUpNext() { queue.clearUpcoming() }
    func toggleShuffle() { queue.toggleShuffle() }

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
        // Picking the song that's already playing lets it carry on, as a list row does.
        guard !carriesOn(with: queue.songs[index]) else { return }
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
        updateNowPlaying()
    }
    func resume() {
        guard current != nil else { return }
        if error != nil {
            loadCurrent()
            return
        }
        do {
            try activateAudio()
            resumeAfterInterruption = false
            if atEnd { seek(0) }
            wantsPlayback = true
            player.play()
            updateNowPlaying()
        } catch { fail(L("Audio playback could not start. Try again.")) }
    }

    func retry() { loadCurrent() }
    func seek(_ seconds: Double) {
        guard let item = player.currentItem, item.status == .readyToPlay else { return }
        refreshTiming(for: item)
        guard canSeek else { return }
        guard let request = timeline.beginSeek(to: seconds) else { return }
        let playbackID = playbackID
        atEnd = false
        endDuringSeek = false
        seekedNearEnd = reviewPromptPolicy.isSeekNearEnd(target: request.target, duration: timeline.duration)
        publishTimeline()
        // Mark the new request before cancelling: cancellation can immediately complete an old seek.
        item.cancelPendingSeeks()
        player.seek(
            to: CMTime(seconds: request.target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self, weak item] finished in
            Task { @MainActor in
                guard let self, let item, self.playbackID == playbackID, self.player.currentItem === item,
                    self.timeline.completeSeek(request, at: item.currentTime().seconds)
                else { return }
                self.publishTimeline()
                self.updateNowPlaying()
                let reachedEnd = self.endDuringSeek
                self.endDuringSeek = false
                if finished && reachedEnd { self.didReachEnd(item, fromSeek: true) }
            }
        }
        updateNowPlaying()
    }

    func previous() {
        if elapsed <= 3, queue.previous() {
            loadCurrent()
        } else {
            seek(0)
        }
    }

    func next(automatic: Bool = false) {
        if queue.repeatMode == .one, current != nil {
            loadCurrent()
        } else if queue.advance(automatic: automatic) {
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
        let position = elapsed
        switch queue.remove(ids, replacements: replacements) {
        case .unchanged: break
        case .replaced: loadCurrent(autoplay: playing, at: position)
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

    private func loadCurrent(autoplay: Bool = true, at start: Double = 0) {
        guard let song = current, let library else { return }
        let playbackID = UUID()
        self.playbackID = playbackID
        if start > 0 { recordedPlaybackID = playbackID }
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
        player.currentItem?.cancelPendingSeeks()
        player.pause()
        player.replaceCurrentItem(with: nil)
        do {
            // Leave other apps' audio alone when the new item starts paused.
            if autoplay { try activateAudio() }
            let asset = AVURLAsset(
                url: try library.fileURL(song.id),
                options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let item = AVPlayerItem(asset: asset)
            itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                Task { @MainActor in
                    guard let self, self.playbackID == playbackID, self.player.currentItem === item else { return }
                    self.refreshTiming(for: item)
                    if item.status == .readyToPlay, let start = self.pendingStart {
                        // Start only after restoring the position, so the beginning isn't heard.
                        self.pendingStart = nil
                        self.seek(start)
                        if self.wantsPlayback { self.player.play() }
                    }
                    if item.status == .failed {
                        self.fail(
                            L("This audio format could not be played. Import a supported file and try again."
                            )
                        )
                    }
                }
            }
            player.replaceCurrentItem(with: item)
            wantsPlayback = autoplay
            if autoplay && pendingStart == nil { player.play() }
            updateNowPlaying()
            loadPreciseTiming(asset: asset, item: item, playbackID: playbackID)
            meterAudio(of: asset, item: item)
            if let id = song.coverArt {
                loadArtwork(id: id, library: library, playbackID: playbackID)
            }
        } catch LocalLibraryError.linkedFolderAccessRequired {
            fail(LocalLibraryError.linkedFolderAccessRequired.localizedDescription)
            onLinkedFolderAccessRequired? { [weak self] in
                guard let self, self.playbackID == playbackID else { return }
                self.loadCurrent(autoplay: autoplay, at: start)
            }
        } catch LocalLibraryError.folderUnavailable where !library.foldersOpened {
            // Linked folders open in the background at launch; try once more when they're ready.
            // They're open by then, so a second failure reports normally instead of retrying.
            Task {
                await library.openLinkedFolders()
                guard self.playbackID == playbackID else { return }
                loadCurrent(autoplay: autoplay, at: start)
            }
        } catch let error as LocalLibraryError {
            // Linked-folder problems say what to do (reconnect the folder, or wait for iCloud).
            fail(error.localizedDescription)
        } catch {
            fail(L("Playback could not start. Check that the imported file is still available."))
        }
    }

    /// Feeds the item's audio through the effects processor and into the visualizer. It's set once
    /// the audio track has loaded, which doesn't interrupt playback.
    private func meterAudio(of asset: AVAsset, item: AVPlayerItem) {
        let meter = interface.levels
        let effects = audioEffects
        meter.reset()
        Task { [weak item] in
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first, let item else { return }
            item.audioMix = effects.audioMix(for: track, meter: meter)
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
            guard let image = await artwork.image(id: id, library: library, size: 600), !Task.isCancelled,
                let self, self.playbackID == playbackID
            else { return }
            self.mediaArtwork = Self.mediaArtwork(image)
            self.artworkRevision = UUID()
            self.updateNowPlaying()
        }
    }

    /// MediaPlayer asks for the artwork on a background queue, so the provider closure must not be
    /// MainActor-isolated; building it from a nonisolated context avoids the runtime queue assertion.
    private nonisolated static func mediaArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func tick() {
        guard current != nil, let item = player.currentItem, item.status == .readyToPlay else { return }
        refreshTiming(for: item)
        guard timeline.tick(at: item.currentTime().seconds) else {
            return
        }
        publishTimeline()
    }

    private func refreshTiming(for item: AVPlayerItem) {
        let oldDuration = timeline.duration
        if item.status == .readyToPlay { timeline.updateAssetDuration(item.duration.seconds) }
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
            timeline.completeSeek(request, at: player.currentTime().seconds)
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
        let end = item.duration.seconds
        let position = item.currentTime().seconds
        // An end notification queued before a backward seek must not skip the current song.
        guard !end.isFinite || end <= 0 || position >= end - 0.25 else { return }
        let finishedSong = current
        let isNaturalCompletion = !fromSeek && !seekedNearEnd && wantsPlayback
        seekedNearEnd = false
        if wantsPlayback {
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
        guard let song = current else { return }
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
        let position = timeline.pendingSeek == nil && actualTime.isFinite ? max(0, actualTime) : elapsed
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title, MPMediaItemPropertyArtist: song.artistName,
            MPMediaItemPropertyAlbumTitle: song.album ?? "", MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: duration > 0 ? min(duration, position) : position,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let mediaArtwork { info[MPMediaItemPropertyArtwork] = mediaArtwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

}
