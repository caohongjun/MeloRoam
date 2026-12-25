import Foundation

public enum PlayerStyleOption: String, CaseIterable, Identifiable, Codable, Sendable {
    case classic
    case vinyl
    case cassette

    public var id: String { rawValue }
    public var requiresPro: Bool { self != .classic }
}

public enum AppColorThemeOption: String, CaseIterable, Identifiable, Codable, Sendable {
    case systemDefault = "default"
    case midnight = "midnight"
    case velvetVinyl = "velvetVinyl"
    case sageMatcha = "sageMatcha"
    case rosewood = "rosewood"
    case goldenHour = "goldenHour"

    public var id: String { rawValue }
    public var requiresPro: Bool { self != .systemDefault }
}

public enum ProEntitlementStatus: String, Equatable, Sendable {
    case checking
    case free
    case pro
    case unknown

    public var isPro: Bool { self == .pro }
}

public enum ProUpgradeReason: String, Identifiable, Equatable, Sendable {
    case songLimit
    case playlistLimit
    case folderLimit
    case playerStyle
    case theme
    case dailyMix
    case duplicateReview
    case batchEditing
    case audioEffects
    case manualUpgrade

    public var id: String { rawValue }
}

public enum FeatureAccessPolicy {
    public static let maxFreeTracks = 100
    public static let maxFreePlaylists = 3
    public static let maxFreeLinkedFolders = 1

    public static func remainingTrackSlots(existingTrackCount: Int, status: ProEntitlementStatus) -> Int? {
        guard !status.isPro else { return nil }
        return max(0, maxFreeTracks - max(0, existingTrackCount))
    }

    public static func canCommitNewTrack(existingTrackCount: Int, status: ProEntitlementStatus) -> Bool {
        status.isPro || max(0, existingTrackCount) < maxFreeTracks
    }

    public static func batchImportAllowance(
        existingTrackCount: Int, candidateValidNewCount: Int, status: ProEntitlementStatus
    ) -> (allowed: Int, skippedForQuota: Int) {
        let validCount = max(0, candidateValidNewCount)
        guard let remaining = remainingTrackSlots(existingTrackCount: existingTrackCount, status: status) else {
            return (validCount, 0)
        }
        let allowed = min(validCount, remaining)
        return (allowed, validCount - allowed)
    }

    public static func canCreatePlaylist(existingPlaylistCount: Int, status: ProEntitlementStatus) -> Bool {
        status.isPro || max(0, existingPlaylistCount) < maxFreePlaylists
    }

    public static func canLinkFolder(
        existingFolderCount: Int, isReconnectingExisting: Bool, matchesExistingFolder: Bool,
        status: ProEntitlementStatus
    ) -> Bool {
        if isReconnectingExisting || matchesExistingFolder { return true }
        return status.isPro || max(0, existingFolderCount) < maxFreeLinkedFolders
    }

    public static func canApplyPlayerStyle(_ style: PlayerStyleOption, status: ProEntitlementStatus) -> Bool {
        !style.requiresPro || status.isPro
    }

    public static func effectivePlayerStyle(selected: PlayerStyleOption, status: ProEntitlementStatus)
        -> PlayerStyleOption
    {
        canApplyPlayerStyle(selected, status: status) ? selected : .classic
    }

    public static func canApplyColorTheme(_ theme: AppColorThemeOption, status: ProEntitlementStatus) -> Bool {
        !theme.requiresPro || status.isPro
    }

    public static func effectiveColorTheme(selected: AppColorThemeOption, status: ProEntitlementStatus)
        -> AppColorThemeOption
    {
        canApplyColorTheme(selected, status: status) ? selected : .systemDefault
    }

    public static func canUseDuplicateReview(status: ProEntitlementStatus) -> Bool {
        status.isPro
    }

    public static func canUseAudioEffectPreset(_ preset: AudioEffectPreset, status: ProEntitlementStatus) -> Bool {
        !preset.requiresPro || status.isPro
    }

    public static func canUseAdvancedAudioEffects(status: ProEntitlementStatus) -> Bool {
        status.isPro
    }
}

public enum EntitlementStateResolver {
    public struct Input: Sendable, Equatable {
        public let foundVerifiedActive: Bool
        public let sawRevocation: Bool
        public let sawUnverifiedFailure: Bool
        public let hadVerifiedInSession: Bool

        public init(
            foundVerifiedActive: Bool, sawRevocation: Bool, sawUnverifiedFailure: Bool,
            hadVerifiedInSession: Bool
        ) {
            self.foundVerifiedActive = foundVerifiedActive
            self.sawRevocation = sawRevocation
            self.sawUnverifiedFailure = sawUnverifiedFailure
            self.hadVerifiedInSession = hadVerifiedInSession
        }
    }

    public static func resolve(_ input: Input) -> ProEntitlementStatus {
        if input.foundVerifiedActive {
            return .pro
        }
        if input.sawRevocation {
            return .free
        }
        if input.sawUnverifiedFailure {
            return input.hadVerifiedInSession ? .pro : .unknown
        }
        return .free
    }
}
