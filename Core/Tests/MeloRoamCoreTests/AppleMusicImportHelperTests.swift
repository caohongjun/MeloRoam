import Foundation
import Testing
@testable import MeloRoamCore

@Suite("AppleMusicImportHelper")
struct AppleMusicImportHelperTests {
    @Test("Classifies DRM-protected, cloud/not-downloaded, and importable items")
    func eligibilityClassification() {
        #expect(
            AppleMusicImportHelper.classify(hasProtectedAsset: true, isCloudItem: false, hasAssetURL: true)
                == .drmProtected
        )
        #expect(
            AppleMusicImportHelper.classify(hasProtectedAsset: true, isCloudItem: true, hasAssetURL: false)
                == .drmProtected
        )
        #expect(
            AppleMusicImportHelper.classify(hasProtectedAsset: false, isCloudItem: true, hasAssetURL: false)
                == .notDownloaded
        )
        #expect(
            AppleMusicImportHelper.classify(hasProtectedAsset: false, isCloudItem: false, hasAssetURL: false)
                == .notDownloaded
        )
        #expect(
            AppleMusicImportHelper.classify(hasProtectedAsset: false, isCloudItem: false, hasAssetURL: true)
                == .importable
        )
    }

    @Test("Builds safe export filenames from title and artist")
    func exportFilename() {
        #expect(
            AppleMusicImportHelper.suggestedExportFilename(title: "Tokyo Rain", artist: "Haruki Sato")
                == "Haruki Sato - Tokyo Rain.m4a"
        )
        #expect(
            AppleMusicImportHelper.suggestedExportFilename(title: "Unknown Track", artist: nil, fileExtension: "wav")
                == "Unknown Track.wav"
        )
        #expect(
            AppleMusicImportHelper.suggestedExportFilename(title: "../bad/name", artist: nil)
                == "name.m4a"
        )
    }

    @Test("Maps AVFileType identifiers to audio file extensions")
    func avFileTypeMapping() {
        #expect(AppleMusicImportHelper.fileExtension(forAVFileTypeIdentifier: "com.apple.m4a-audio") == "m4a")
        #expect(AppleMusicImportHelper.fileExtension(forAVFileTypeIdentifier: "com.microsoft.waveform-audio") == "wav")
        #expect(AppleMusicImportHelper.fileExtension(forAVFileTypeIdentifier: "public.aiff-audio") == "aiff")
        #expect(AppleMusicImportHelper.fileExtension(forAVFileTypeIdentifier: "com.apple.coreaudio-format") == "caf")
    }
}
