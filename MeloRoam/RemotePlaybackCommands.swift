import MediaPlayer
import MeloRoamCore
import os

/// Owns lock-screen command registrations for the lifetime of the player.
@MainActor
final class RemotePlaybackCommands {
    private var targets: [(MPRemoteCommand, Any)] = []
    private let favoriteSongID = OSAllocatedUnfairLock<String?>(initialState: nil)

    init(player: PlayerStore) {
        let center = MPRemoteCommandCenter.shared()
        bind(center.playCommand, player: player) { $0.resume() }
        bind(center.pauseCommand, player: player) { $0.pause() }
        bind(center.togglePlayPauseCommand, player: player) { $0.toggle() }
        center.likeCommand.isEnabled = false
        let favoriteTarget = center.likeCommand.addTarget { @Sendable [weak player, favoriteSongID] event in
            guard let feedback = event as? MPFeedbackCommandEvent else { return .commandFailed }
            guard let id = favoriteSongID.withLock({ $0 }) else { return .noActionableNowPlayingItem }
            let value = !feedback.isNegative
            Task { @MainActor in
                // A skip may have reached the player while this remote event was in flight.
                guard let player, let song = player.current, song.id == id else { return }
                player.onFavoriteChange?(song, value)
            }
            return .success
        }
        targets.append((center.likeCommand, favoriteTarget))
        bind(center.nextTrackCommand, player: player) { $0.next() }
        bind(center.previousTrackCommand, player: player) { $0.previous() }
        let target = center.changePlaybackPositionCommand.addTarget { [weak player] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in player?.seek(position) }
            return .success
        }
        targets.append((center.changePlaybackPositionCommand, target))
        registerPlaybackModes(center, player: player)
        syncPlaybackModes(shuffled: player.queue.shuffled, repeatMode: player.queue.repeatMode)
    }

    func syncFavorite(songID: String?, selected: Bool?) {
        let command = MPRemoteCommandCenter.shared().likeCommand
        favoriteSongID.withLock { $0 = selected == nil ? nil : songID }
        command.isActive = selected == true
        command.localizedTitle = command.isActive ? L("Remove from Favorites") : L("Add to Favorites")
        command.isEnabled = songID != nil && selected != nil
    }

    /// CarPlay and system media controls read the current shuffle and repeat states from these commands.
    private func registerPlaybackModes(_ center: MPRemoteCommandCenter, player: PlayerStore) {
        center.changeShuffleModeCommand.isEnabled = true
        let shuffleTarget = center.changeShuffleModeCommand.addTarget { [weak player] event in
            guard let event = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            let enabled = event.shuffleType != .off
            Task { @MainActor in player?.setShuffleEnabled(enabled) }
            return .success
        }
        targets.append((center.changeShuffleModeCommand, shuffleTarget))

        center.changeRepeatModeCommand.isEnabled = true
        let repeatTarget = center.changeRepeatModeCommand.addTarget { [weak player] event in
            guard let event = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            let mode: RepeatMode =
                switch event.repeatType {
                case .off: .off
                case .one: .one
                default: .all
                }
            Task { @MainActor in player?.setRepeatMode(mode) }
            return .success
        }
        targets.append((center.changeRepeatModeCommand, repeatTarget))
    }

    func syncPlaybackModes(shuffled: Bool, repeatMode: RepeatMode) {
        let center = MPRemoteCommandCenter.shared()
        center.changeShuffleModeCommand.currentShuffleType = shuffled ? .items : .off
        center.changeRepeatModeCommand.currentRepeatType =
            switch repeatMode {
            case .off: .off
            case .all: .all
            case .one: .one
            }
    }

    private func bind(_ command: MPRemoteCommand, player: PlayerStore, action: @escaping (PlayerStore) -> Void) {
        let target = command.addTarget { [weak player] _ in
            Task { @MainActor in if let player { action(player) } }
            return .success
        }
        targets.append((command, target))
    }

}
