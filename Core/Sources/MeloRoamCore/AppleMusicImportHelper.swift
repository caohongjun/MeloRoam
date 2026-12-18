import Foundation

public enum AppleMusicItemEligibility: Equatable, Sendable {
    case importable
    case drmProtected
    case notDownloaded
    case unexportable
}

public enum AppleMusicImportHelper {
    /// Classifies an Apple Music / Media Library item before attempting export.
    public static func classify(
        hasProtectedAsset: Bool,
        isCloudItem: Bool,
        hasAssetURL: Bool
    ) -> AppleMusicItemEligibility {
        if hasProtectedAsset {
            return .drmProtected
        }
        if isCloudItem || !hasAssetURL {
            return .notDownloaded
        }
        return .importable
    }

    /// Produces a safe display filename for an exported Media Library track.
    public static func suggestedExportFilename(
        title: String?,
        artist: String?,
        fileExtension: String = "m4a"
    ) -> String {
        let cleanTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let safeExt = ext.isEmpty ? "m4a" : ext

        let stem: String
        if !cleanArtist.isEmpty && !cleanTitle.isEmpty {
            stem = "\(cleanArtist) - \(cleanTitle)"
        } else if !cleanTitle.isEmpty {
            stem = cleanTitle
        } else {
            stem = "track"
        }

        let sanitizedStem = WiFiTransferFilename.sanitize(stem, fallbackExtension: safeExt)
        let existingExt = (sanitizedStem as NSString).pathExtension.lowercased()
        if existingExt == safeExt {
            return sanitizedStem
        }
        return "\(sanitizedStem).\(safeExt)"
    }

    /// Maps an AVFileType raw identifier string to a file extension.
    public static func fileExtension(forAVFileTypeIdentifier identifier: String) -> String {
        switch identifier {
        case "com.apple.m4a-audio", "public.mpeg-4":
            return "m4a"
        case "com.microsoft.waveform-audio":
            return "wav"
        case "public.aiff-audio", "public.aifc-audio":
            return "aiff"
        case "com.apple.coreaudio-format":
            return "caf"
        case "public.mp3":
            return "mp3"
        default:
            return "m4a"
        }
    }
}
