import MediaPlayer
import MeloRoamCore

/// Owns lock-screen command registrations for the lifetime of the player.
@MainActor
final class RemotePlaybackCommands {
    private var targets: [(MPRemoteCommand, Any)] = []

    init(player: PlayerStore) {
        let center = MPRemoteCommandCenter.shared()
        bind(center.playCommand, player: player) { $0.resume() }
        bind(center.pauseCommand, player: player) { $0.pause() }
        bind(center.togglePlayPauseCommand, player: player) { $0.toggle() }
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
