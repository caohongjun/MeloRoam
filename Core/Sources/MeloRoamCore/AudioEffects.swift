import Foundation

/// Built-in 10-band equalizer presets.
public enum AudioEffectPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case flat
    case pop
    case rock
    case acoustic
    case classical
    case dance
    case vocal
    case jazz

    public var id: String { rawValue }

    /// Flat, Pop, and Rock are free; all other presets require MeloRoam Pro.
    public var requiresPro: Bool {
        switch self {
        case .flat, .pop, .rock: false
        case .acoustic, .classical, .dance, .vocal, .jazz: true
        }
    }

    /// Gain in dB for each of the 10 bands: 31, 62, 125, 250, 500, 1K, 2K, 4K, 8K, 16K Hz.
    public var bandGains: [Float] {
        switch self {
        case .flat:      [0.0,  0.0,  0.0,  0.0,  0.0,  0.0,  0.0,  0.0,  0.0,  0.0]
        case .pop:       [-1.5, 1.5,  3.5,  4.0,  2.5,  0.0, -1.0, -1.0,  1.5,  2.0]
        case .rock:      [4.5,  3.0,  1.5,  0.5, -1.0, -0.5,  1.5,  3.0,  4.0,  4.5]
        case .acoustic:  [3.0,  2.5,  1.5,  1.0,  2.0,  1.5,  2.5,  3.0,  2.5,  1.5]
        case .classical: [3.5,  2.5,  1.5,  0.5, -0.5, -0.5,  0.0,  1.5,  2.5,  3.5]
        case .dance:     [5.0,  4.5,  2.5,  0.0,  1.0,  2.5,  3.5,  3.0,  2.5,  1.5]
        case .vocal:     [-2.0, -1.5, -0.5, 1.5,  3.5,  4.0,  3.0,  1.5,  0.5, -1.0]
        case .jazz:      [2.5,  2.0,  1.0,  1.5, -1.0, -1.0,  0.5,  1.5,  2.5,  3.0]
        }
    }
}

/// Spatial reverb environments.
public enum ReverbPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case room
    case chamber
    case hall
    case cathedral

    public var id: String { rawValue }
    public var requiresPro: Bool { self != .off }
}

/// A user-saved custom equalizer & audio effects preset.
public struct CustomAudioEffectPreset: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var bandGains: [Float]
    public var preampDB: Float
    public var bassBoostDB: Float
    public var reverb: ReverbPreset

    public init(
        id: String = UUID().uuidString,
        name: String,
        bandGains: [Float],
        preampDB: Float,
        bassBoostDB: Float,
        reverb: ReverbPreset
    ) {
        self.id = id
        self.name = name
        self.bandGains = AudioEffectsConfiguration.normalizedBandGains(bandGains)
        self.preampDB = AudioEffectsConfiguration.clamp(preampDB, to: AudioEffectsConfiguration.preampRange)
        self.bassBoostDB = AudioEffectsConfiguration.clamp(bassBoostDB, to: AudioEffectsConfiguration.bassBoostRange)
        self.reverb = reverb
    }
}

/// Tracks which preset (if any) the current equalizer configuration corresponds to.
public enum AudioEffectsSelection: Codable, Equatable, Sendable {
    case builtIn(AudioEffectPreset)
    case customPreset(id: String)
    case customUnsaved
}

/// Real-time audio rendering snapshot consumed by the audio processing tap.
public struct AudioEffectsRenderState: Equatable, Sendable {
    public let isEnabled: Bool
    public let bandGains: [Float]
    public let preampDB: Float
    public let bassBoostDB: Float
    public let reverb: ReverbPreset

    public static let bypassed = AudioEffectsRenderState(
        isEnabled: false,
        bandGains: AudioEffectPreset.flat.bandGains,
        preampDB: 0,
        bassBoostDB: 0,
        reverb: .off
    )

    public init(
        isEnabled: Bool,
        bandGains: [Float],
        preampDB: Float,
        bassBoostDB: Float,
        reverb: ReverbPreset
    ) {
        self.isEnabled = isEnabled
        self.bandGains = AudioEffectsConfiguration.normalizedBandGains(bandGains)
        self.preampDB = AudioEffectsConfiguration.clamp(preampDB, to: AudioEffectsConfiguration.preampRange)
        self.bassBoostDB = AudioEffectsConfiguration.clamp(bassBoostDB, to: AudioEffectsConfiguration.bassBoostRange)
        self.reverb = reverb
    }
}

/// Persisted equalizer & audio effects configuration.
public struct AudioEffectsConfiguration: Codable, Equatable, Sendable {
    public static let bandCount = 10
    public static let bandFrequencies: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let bandLabels: [String] = ["31", "62", "125", "250", "500", "1K", "2K", "4K", "8K", "16K Hz"]
    public static let eqRange: ClosedRange<Float> = -12...12
    public static let preampRange: ClosedRange<Float> = -12...12
    public static let bassBoostRange: ClosedRange<Float> = 0...12

    public var isEnabled: Bool
    public var selection: AudioEffectsSelection
    public var bandGains: [Float]
    public var preampDB: Float
    public var bassBoostDB: Float
    public var reverb: ReverbPreset
    public var customPresets: [CustomAudioEffectPreset]

    public init(
        isEnabled: Bool = false,
        selection: AudioEffectsSelection = .builtIn(.flat),
        bandGains: [Float] = AudioEffectPreset.flat.bandGains,
        preampDB: Float = 0,
        bassBoostDB: Float = 0,
        reverb: ReverbPreset = .off,
        customPresets: [CustomAudioEffectPreset] = []
    ) {
        self.isEnabled = isEnabled
        self.selection = selection
        self.bandGains = Self.normalizedBandGains(bandGains)
        self.preampDB = Self.clamp(preampDB, to: Self.preampRange)
        self.bassBoostDB = Self.clamp(bassBoostDB, to: Self.bassBoostRange)
        self.reverb = reverb
        self.customPresets = customPresets
    }

    public static func clamp(_ value: Float, to range: ClosedRange<Float>) -> Float {
        guard value.isFinite else { return 0 }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    public static func normalizedBandGains(_ gains: [Float]) -> [Float] {
        var result = Array(repeating: Float(0), count: bandCount)
        for index in 0..<min(gains.count, bandCount) {
            result[index] = clamp(gains[index], to: eqRange)
        }
        return result
    }

    public var isAtDefaults: Bool {
        selection == .builtIn(.flat)
            && bandGains == AudioEffectPreset.flat.bandGains
            && preampDB == 0
            && bassBoostDB == 0
            && reverb == .off
    }

    public mutating func selectBuiltIn(_ preset: AudioEffectPreset) {
        selection = .builtIn(preset)
        bandGains = preset.bandGains
    }

    public mutating func setBandGain(at index: Int, to value: Float) {
        guard bandGains.indices.contains(index) else { return }
        bandGains[index] = Self.clamp(value, to: Self.eqRange)
        selection = .customUnsaved
    }

    public mutating func setPreamp(_ value: Float) {
        preampDB = Self.clamp(value, to: Self.preampRange)
    }

    public mutating func setBassBoost(_ value: Float) {
        bassBoostDB = Self.clamp(value, to: Self.bassBoostRange)
    }

    public mutating func setReverb(_ preset: ReverbPreset) {
        reverb = preset
    }

    @discardableResult
    public mutating func saveCustomPreset(name: String) -> CustomAudioEffectPreset? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let preset = CustomAudioEffectPreset(
            name: trimmed,
            bandGains: bandGains,
            preampDB: preampDB,
            bassBoostDB: bassBoostDB,
            reverb: reverb
        )
        customPresets.append(preset)
        selection = .customPreset(id: preset.id)
        return preset
    }

    @discardableResult
    public mutating func selectCustomPreset(id: String) -> Bool {
        guard let preset = customPresets.first(where: { $0.id == id }) else { return false }
        bandGains = Self.normalizedBandGains(preset.bandGains)
        preampDB = Self.clamp(preset.preampDB, to: Self.preampRange)
        bassBoostDB = Self.clamp(preset.bassBoostDB, to: Self.bassBoostRange)
        reverb = preset.reverb
        selection = .customPreset(id: preset.id)
        return true
    }

    @discardableResult
    public mutating func renameCustomPreset(id: String, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = customPresets.firstIndex(where: { $0.id == id }) else {
            return false
        }
        customPresets[index].name = trimmed
        return true
    }

    @discardableResult
    public mutating func deleteCustomPreset(id: String) -> Bool {
        guard let index = customPresets.firstIndex(where: { $0.id == id }) else { return false }
        customPresets.remove(at: index)
        if case .customPreset(let activeID) = selection, activeID == id {
            selection = .customUnsaved
        }
        return true
    }

    /// Resets all equalizer and audio effect parameters to defaults while preserving master toggle and saved custom presets.
    public mutating func resetToDefaults() {
        selection = .builtIn(.flat)
        bandGains = AudioEffectPreset.flat.bandGains
        preampDB = 0
        bassBoostDB = 0
        reverb = .off
    }

    /// Resolves the effective real-time DSP parameters according to the user's entitlement status.
    public func effectiveRenderState(for status: ProEntitlementStatus) -> AudioEffectsRenderState {
        guard isEnabled else { return .bypassed }
        if status.isPro {
            return AudioEffectsRenderState(
                isEnabled: true,
                bandGains: bandGains,
                preampDB: preampDB,
                bassBoostDB: bassBoostDB,
                reverb: reverb
            )
        }
        // Free users only get Flat, Pop, and Rock presets; advanced effects remain neutral.
        let freeGains: [Float]
        if case .builtIn(let preset) = selection, !preset.requiresPro {
            freeGains = preset.bandGains
        } else {
            freeGains = AudioEffectPreset.flat.bandGains
        }
        return AudioEffectsRenderState(
            isEnabled: true,
            bandGains: freeGains,
            preampDB: 0,
            bassBoostDB: 0,
            reverb: .off
        )
    }
}
