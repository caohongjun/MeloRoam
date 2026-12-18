import Foundation
import Testing
@testable import MeloRoamCore

@Suite("Audio Effects & Equalizer")
struct AudioEffectsTests {
    @Test("Default configuration starts off with flat EQ, 0 dB gains, and 0 custom presets")
    func defaults() {
        let config = AudioEffectsConfiguration()
        #expect(!config.isEnabled)
        #expect(config.selection == .builtIn(.flat))
        #expect(config.bandGains == Array(repeating: 0, count: 10))
        #expect(config.preampDB == 0)
        #expect(config.bassBoostDB == 0)
        #expect(config.reverb == .off)
        #expect(config.customPresets.isEmpty)
        #expect(config.isAtDefaults)
    }

    @Test("Manual EQ adjustment clamps gain and switches selection to custom")
    func manualEQAdjustment() {
        var config = AudioEffectsConfiguration()
        config.selectBuiltIn(.pop)
        config.setBandGain(at: 0, to: 18)
        config.setBandGain(at: 9, to: -20)

        #expect(config.bandGains[0] == 12)
        #expect(config.bandGains[9] == -12)
        #expect(config.selection == .customUnsaved)
        #expect(!config.isAtDefaults)
    }

    @Test("Custom presets support save, select, rename, and delete")
    func customPresetsLifecycle() {
        var config = AudioEffectsConfiguration()
        config.setBandGain(at: 2, to: 4.5)
        config.setPreamp(2.0)
        config.setBassBoost(3.5)
        config.setReverb(.hall)

        let saved = config.saveCustomPreset(name: "  Late Night  ")
        #expect(saved != nil)
        #expect(saved?.name == "Late Night")
        #expect(config.customPresets.count == 1)
        #expect(config.selection == .customPreset(id: saved!.id))

        config.selectBuiltIn(.rock)
        #expect(config.selection == .builtIn(.rock))

        let selected = config.selectCustomPreset(id: saved!.id)
        #expect(selected)
        #expect(config.bandGains[2] == 4.5)
        #expect(config.preampDB == 2.0)
        #expect(config.bassBoostDB == 3.5)
        #expect(config.reverb == .hall)

        let renamed = config.renameCustomPreset(id: saved!.id, to: "Studio Warm")
        #expect(renamed)
        #expect(config.customPresets.first?.name == "Studio Warm")

        let deleted = config.deleteCustomPreset(id: saved!.id)
        #expect(deleted)
        #expect(config.customPresets.isEmpty)
        #expect(config.selection == .customUnsaved)
    }

    @Test("Reset restores parameters while preserving master toggle and custom presets")
    func resetToDefaults() {
        var config = AudioEffectsConfiguration(isEnabled: true)
        config.setBandGain(at: 1, to: 6)
        config.setPreamp(3)
        config.setBassBoost(4)
        config.setReverb(.cathedral)
        _ = config.saveCustomPreset(name: "Mine")

        config.resetToDefaults()

        #expect(config.isEnabled)
        #expect(config.customPresets.count == 1)
        #expect(config.isAtDefaults)
        #expect(config.selection == .builtIn(.flat))
        #expect(config.preampDB == 0)
        #expect(config.bassBoostDB == 0)
        #expect(config.reverb == .off)
    }

    @Test("Entitlement gating enforces Free vs Pro render state")
    func entitlementGating() {
        var config = AudioEffectsConfiguration(isEnabled: false)
        config.selectBuiltIn(.pop)
        config.setPreamp(3)
        config.setBassBoost(5)
        config.setReverb(.room)

        // Master switch off -> bypassed regardless of entitlement
        #expect(config.effectiveRenderState(for: .pro) == .bypassed)
        #expect(config.effectiveRenderState(for: .free) == .bypassed)

        config.isEnabled = true

        // Free user with free preset (.pop) -> gets Pop EQ only; advanced effects neutral
        let freePop = config.effectiveRenderState(for: .free)
        #expect(freePop.isEnabled)
        #expect(freePop.bandGains == AudioEffectPreset.pop.bandGains)
        #expect(freePop.preampDB == 0)
        #expect(freePop.bassBoostDB == 0)
        #expect(freePop.reverb == .off)

        // Free user with Pro preset (.jazz) -> falls back to flat
        config.selectBuiltIn(.jazz)
        let freeJazz = config.effectiveRenderState(for: .free)
        #expect(freeJazz.bandGains == AudioEffectPreset.flat.bandGains)

        // Pro user -> gets full effects
        let proJazz = config.effectiveRenderState(for: .pro)
        #expect(proJazz.isEnabled)
        #expect(proJazz.bandGains == AudioEffectPreset.jazz.bandGains)
        #expect(proJazz.preampDB == 3)
        #expect(proJazz.bassBoostDB == 5)
        #expect(proJazz.reverb == .room)
    }

    @Test("FeatureAccessPolicy marks Flat/Pop/Rock free and others Pro")
    func accessPolicy() {
        for preset in [AudioEffectPreset.flat, .pop, .rock] {
            #expect(FeatureAccessPolicy.canUseAudioEffectPreset(preset, status: .free))
        }
        for preset in [AudioEffectPreset.acoustic, .classical, .dance, .vocal, .jazz] {
            #expect(!FeatureAccessPolicy.canUseAudioEffectPreset(preset, status: .free))
            #expect(FeatureAccessPolicy.canUseAudioEffectPreset(preset, status: .pro))
        }
        #expect(!FeatureAccessPolicy.canUseAdvancedAudioEffects(status: .free))
        #expect(FeatureAccessPolicy.canUseAdvancedAudioEffects(status: .pro))
    }

    @Test("Configuration round-trips cleanly through JSON Codable")
    func codablePersistence() throws {
        var config = AudioEffectsConfiguration(isEnabled: true)
        config.setBandGain(at: 4, to: -3.5)
        config.setPreamp(-1.5)
        config.setBassBoost(2.5)
        config.setReverb(.chamber)
        _ = config.saveCustomPreset(name: "Night")

        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(AudioEffectsConfiguration.self, from: data)
        #expect(decoded == config)
    }
}
