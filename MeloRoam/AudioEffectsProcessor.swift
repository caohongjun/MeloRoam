import AVFoundation
import AudioToolbox
import MediaToolbox
import MeloRoamCore
import os

/// Real-time audio effects processor embedded directly into AVPlayer's `MTAudioProcessingTap`.
/// Applies Preamp, 10-band Peaking EQ, Low-Shelf Bass Boost, Reverb, and Peak Limiting without
/// replacing AVPlayer or interrupting playback, background audio, Bluetooth, or lock-screen controls.
final class AudioEffectsProcessor: @unchecked Sendable {
    private struct SharedState {
        var renderState: AudioEffectsRenderState = .bypassed
        var version: UInt64 = 0
    }

    private let shared = OSAllocatedUnfairLock(initialState: SharedState())

    func update(_ renderState: AudioEffectsRenderState) {
        shared.withLock { state in
            guard state.renderState != renderState else { return }
            state.renderState = renderState
            state.version &+= 1
        }
    }

    fileprivate func snapshot() -> (AudioEffectsRenderState, UInt64) {
        shared.withLock { ($0.renderState, $0.version) }
    }

    /// Creates an `AVAudioMix` that processes `track`'s audio through the active effects chain
    /// and feeds the resulting buffers into `meter` for the visualizer.
    func audioMix(for track: AVAssetTrack, meter: AudioLevelMeter, fadeDuration: Double = 0) -> AVAudioMix? {
        let client = TapClient(processor: self, meter: meter)
        let retainedClient = Unmanaged.passRetained(client)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(retainedClient.toOpaque()),
            init: { _, clientInfo, storage in
                storage.pointee = clientInfo
            },
            finalize: { tap in
                Unmanaged<TapClient>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, maxFrames, processingFormat in
                let client = Unmanaged<TapClient>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue()
                client.prepare(maxFrames: Int(maxFrames), format: processingFormat.pointee)
            },
            unprepare: { tap in
                let client = Unmanaged<TapClient>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue()
                client.unprepare()
            },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard
                    MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut)
                        == noErr
                else { return }
                let client = Unmanaged<TapClient>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue()
                client.process(buffers: buffers, frames: Int(framesOut.pointee))
            }
        )

        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap else {
            // A failed create never invokes finalize, so drop the retain taken for the tap.
            retainedClient.release()
            return nil
        }

        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let ramp = PlaybackTransition.rampDuration(fadeDuration)
        if ramp > 0 {
            let length = CMTime(seconds: ramp, preferredTimescale: 48000)
            let start = CMTime(seconds: fadeDuration - ramp, preferredTimescale: 48000)
            parameters.setVolumeRamp(
                fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: .zero, duration: length))
            parameters.setVolumeRamp(
                fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: start, duration: length))
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}

/// Per-tap client retained for the lifetime of an `MTAudioProcessingTap`.
private final class TapClient {
    let processor: AudioEffectsProcessor
    let meter: AudioLevelMeter
    var session: TapSession?

    init(processor: AudioEffectsProcessor, meter: AudioLevelMeter) {
        self.processor = processor
        self.meter = meter
    }

    func prepare(maxFrames: Int, format: AudioStreamBasicDescription) {
        session?.teardown()
        session = TapSession(maxFrames: maxFrames, format: format)
    }

    func unprepare() {
        session?.teardown()
        session = nil
    }

    func process(buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        if frames > 0 {
            let (renderState, version) = processor.snapshot()
            if renderState.isEnabled {
                session?.render(buffers: buffers, frames: frames, state: renderState, version: version)
            } else if let session, session.wasEnabled {
                session.resetUnits()
            }
        }
        meter.consume(UnsafeMutableAudioBufferListPointer(buffers), frames: frames)
    }
}

/// Holds initialized Core Audio `AudioUnit` instances and preallocated scratch buffers for one tap.
/// All methods after `init` run on Core Audio's real-time thread with zero heap allocations.
private final class TapSession {
    private static let totalEQBands = AudioEffectsConfiguration.bandCount + 1  // 10 EQ + 1 Low-Shelf Bass Boost
    private static let bassBoostBandIndex = AudioEffectsConfiguration.bandCount

    let maxFrames: Int
    let bufferCount: Int
    let bytesPerBufferCapacity: Int

    private var eqUnit: AudioUnit?
    private var reverbUnit: AudioUnit?
    private var limiterUnit: AudioUnit?

    /// Preallocated scratch audio buffer list used as input to each AudioUnit stage.
    private var scratchData: UnsafeMutableRawPointer?
    private var scratchList: UnsafeMutableAudioBufferListPointer?

    /// Points to the active input `AudioBufferList` during `AudioUnitRender`.
    fileprivate var activeInput: UnsafeMutablePointer<AudioBufferList>?
    private var sampleTime: Float64 = 0
    private var appliedVersion: UInt64 = .max
    private(set) var wasEnabled = false

    init?(maxFrames: Int, format: AudioStreamBasicDescription) {
        guard maxFrames > 0,
            format.mFormatID == kAudioFormatLinearPCM,
            (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0,
            format.mChannelsPerFrame > 0
        else { return nil }

        let isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let bufferCount = isNonInterleaved ? Int(format.mChannelsPerFrame) : 1
        let channelsPerBuffer = isNonInterleaved ? 1 : Int(format.mChannelsPerFrame)
        let bytesPerFrame = max(Int(format.mBytesPerFrame), MemoryLayout<Float>.size * channelsPerBuffer)
        let bytesPerBuffer = maxFrames * bytesPerFrame

        self.maxFrames = maxFrames
        self.bufferCount = bufferCount
        self.bytesPerBufferCapacity = bytesPerBuffer

        let totalBytes = bytesPerBuffer * bufferCount
        guard let rawStorage = UnsafeMutableRawPointer.allocate(byteCount: totalBytes, alignment: 16) as UnsafeMutableRawPointer?
        else { return nil }
        self.scratchData = rawStorage

        let abl = AudioBufferList.allocate(maximumBuffers: bufferCount)
        for index in 0..<bufferCount {
            abl[index] = AudioBuffer(
                mNumberChannels: UInt32(channelsPerBuffer),
                mDataByteSize: UInt32(bytesPerBuffer),
                mData: rawStorage.advanced(by: index * bytesPerBuffer)
            )
        }
        self.scratchList = abl

        guard
            let eq = Self.makeUnit(subType: kAudioUnitSubType_NBandEQ),
            let reverb = Self.makeUnit(subType: kAudioUnitSubType_Reverb2),
            let limiter = Self.makeUnit(subType: kAudioUnitSubType_PeakLimiter)
        else {
            teardown()
            return nil
        }

        self.eqUnit = eq
        self.reverbUnit = reverb
        self.limiterUnit = limiter

        guard
            configureUnit(eq, format: format, maxFrames: UInt32(maxFrames)),
            configureEQBands(eq),
            configureUnit(reverb, format: format, maxFrames: UInt32(maxFrames)),
            configureUnit(limiter, format: format, maxFrames: UInt32(maxFrames)),
            configureLimiter(limiter),
            AudioUnitInitialize(eq) == noErr,
            AudioUnitInitialize(reverb) == noErr,
            AudioUnitInitialize(limiter) == noErr
        else {
            teardown()
            return nil
        }
    }

    deinit {
        teardown()
    }

    func teardown() {
        if let eqUnit {
            AudioUnitUninitialize(eqUnit)
            AudioComponentInstanceDispose(eqUnit)
            self.eqUnit = nil
        }
        if let reverbUnit {
            AudioUnitUninitialize(reverbUnit)
            AudioComponentInstanceDispose(reverbUnit)
            self.reverbUnit = nil
        }
        if let limiterUnit {
            AudioUnitUninitialize(limiterUnit)
            AudioComponentInstanceDispose(limiterUnit)
            self.limiterUnit = nil
        }
        if let scratchList {
            scratchList.unsafeMutablePointer.deallocate()
            self.scratchList = nil
        }
        if let scratchData {
            scratchData.deallocate()
            self.scratchData = nil
        }
        activeInput = nil
    }

    func resetUnits() {
        wasEnabled = false
        if let eqUnit { AudioUnitReset(eqUnit, kAudioUnitScope_Global, 0) }
        if let reverbUnit { AudioUnitReset(reverbUnit, kAudioUnitScope_Global, 0) }
        if let limiterUnit { AudioUnitReset(limiterUnit, kAudioUnitScope_Global, 0) }
    }

    func render(
        buffers: UnsafeMutablePointer<AudioBufferList>,
        frames: Int,
        state: AudioEffectsRenderState,
        version: UInt64
    ) {
        guard frames > 0, frames <= maxFrames,
            let eqUnit, let reverbUnit, let limiterUnit, let scratchList
        else { return }

        if version != appliedVersion || !wasEnabled {
            applyParameters(state, eqUnit: eqUnit, reverbUnit: reverbUnit)
            appliedVersion = version
        }
        wasEnabled = true

        var timeStamp = AudioTimeStamp()
        timeStamp.mFlags = .sampleTimeValid
        timeStamp.mSampleTime = sampleTime

        // Stage 1: Preamp + 10-band EQ + Bass Boost
        runStage(eqUnit, buffers: buffers, scratch: scratchList, frames: UInt32(frames), timeStamp: &timeStamp)

        // Stage 2: Spatial Reverb (skipped when off)
        if state.reverb != .off {
            runStage(reverbUnit, buffers: buffers, scratch: scratchList, frames: UInt32(frames), timeStamp: &timeStamp)
        }

        // Stage 3: Peak Limiter for headroom & anti-clipping protection
        runStage(limiterUnit, buffers: buffers, scratch: scratchList, frames: UInt32(frames), timeStamp: &timeStamp)

        sampleTime += Double(frames)
    }

    private func runStage(
        _ unit: AudioUnit,
        buffers: UnsafeMutablePointer<AudioBufferList>,
        scratch: UnsafeMutableAudioBufferListPointer,
        frames: UInt32,
        timeStamp: inout AudioTimeStamp
    ) {
        let src = UnsafeMutableAudioBufferListPointer(buffers)
        let count = min(src.count, scratch.count)
        for index in 0..<count {
            let bytes = min(Int(src[index].mDataByteSize), bytesPerBufferCapacity)
            scratch[index].mDataByteSize = UInt32(bytes)
            if let sData = src[index].mData, let dData = scratch[index].mData, bytes > 0 {
                memcpy(dData, sData, bytes)
            }
        }
        activeInput = scratch.unsafeMutablePointer
        var actionFlags = AudioUnitRenderActionFlags()
        let status = AudioUnitRender(unit, &actionFlags, &timeStamp, 0, frames, buffers)
        activeInput = nil

        // If rendering fails for any reason, restore the stage input so playback never drops out.
        if status != noErr {
            for index in 0..<count {
                let bytes = min(Int(scratch[index].mDataByteSize), Int(src[index].mDataByteSize))
                if let sData = scratch[index].mData, let dData = src[index].mData, bytes > 0 {
                    memcpy(dData, sData, bytes)
                }
            }
        }
    }

    private func applyParameters(
        _ state: AudioEffectsRenderState, eqUnit: AudioUnit, reverbUnit: AudioUnit
    ) {
        // Apply preamp global gain.
        AudioUnitSetParameter(
            eqUnit, kAUNBandEQParam_GlobalGain, kAudioUnitScope_Global, 0, state.preampDB, 0)

        // Apply 10-band peaking EQ gains.
        for index in 0..<AudioEffectsConfiguration.bandCount {
            let gain = index < state.bandGains.count ? state.bandGains[index] : 0
            AudioUnitSetParameter(
                eqUnit,
                AudioUnitParameterID(kAUNBandEQParam_Gain) + UInt32(index),
                kAudioUnitScope_Global, 0, gain, 0)
        }

        // Apply low-shelf Bass Boost gain on band 10.
        AudioUnitSetParameter(
            eqUnit,
            AudioUnitParameterID(kAUNBandEQParam_Gain) + UInt32(Self.bassBoostBandIndex),
            kAudioUnitScope_Global, 0, state.bassBoostDB, 0)

        // Apply Reverb2 parameters.
        let reverbConfig = Self.reverbParameters(for: state.reverb)
        AudioUnitSetParameter(
            reverbUnit, kReverb2Param_DryWetMix, kAudioUnitScope_Global, 0, reverbConfig.dryWetMix, 0)
        AudioUnitSetParameter(
            reverbUnit, kReverb2Param_Gain, kAudioUnitScope_Global, 0, reverbConfig.gain, 0)
        AudioUnitSetParameter(
            reverbUnit, kReverb2Param_MinDelayTime, kAudioUnitScope_Global, 0, reverbConfig.minDelay, 0)
        AudioUnitSetParameter(
            reverbUnit, kReverb2Param_MaxDelayTime, kAudioUnitScope_Global, 0, reverbConfig.maxDelay, 0)
        AudioUnitSetParameter(
            reverbUnit, kReverb2Param_DecayTimeAt0Hz, kAudioUnitScope_Global, 0, reverbConfig.decay0Hz, 0)
        AudioUnitSetParameter(
            reverbUnit, kReverb2Param_DecayTimeAtNyquist, kAudioUnitScope_Global, 0, reverbConfig.decayNyquist, 0)
    }

    private struct ReverbTuning {
        let dryWetMix: Float
        let gain: Float
        let minDelay: Float
        let maxDelay: Float
        let decay0Hz: Float
        let decayNyquist: Float
    }

    private static func reverbParameters(for preset: ReverbPreset) -> ReverbTuning {
        switch preset {
        case .off:
            ReverbTuning(dryWetMix: 0, gain: 0, minDelay: 0.008, maxDelay: 0.02, decay0Hz: 0.4, decayNyquist: 0.3)
        case .room:
            ReverbTuning(dryWetMix: 18, gain: -0.5, minDelay: 0.008, maxDelay: 0.03, decay0Hz: 0.65, decayNyquist: 0.45)
        case .chamber:
            ReverbTuning(dryWetMix: 26, gain: -0.8, minDelay: 0.012, maxDelay: 0.05, decay0Hz: 1.25, decayNyquist: 0.85)
        case .hall:
            ReverbTuning(dryWetMix: 34, gain: -1.2, minDelay: 0.020, maxDelay: 0.08, decay0Hz: 2.20, decayNyquist: 1.40)
        case .cathedral:
            ReverbTuning(dryWetMix: 42, gain: -1.5, minDelay: 0.030, maxDelay: 0.12, decay0Hz: 3.60, decayNyquist: 2.10)
        }
    }

    private static func makeUnit(subType: OSType) -> AudioUnit? {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: subType,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let component = AudioComponentFindNext(nil, &description) else { return nil }
        var unit: AudioUnit?
        guard AudioComponentInstanceNew(component, &unit) == noErr else { return nil }
        return unit
    }

    private func configureUnit(
        _ unit: AudioUnit, format: AudioStreamBasicDescription, maxFrames: UInt32
    ) -> Bool {
        var fmt = format
        let fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard
            AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, fmtSize)
                == noErr,
            AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &fmt, fmtSize)
                == noErr
        else { return false }

        var frames = maxFrames
        guard
            AudioUnitSetProperty(
                unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
                &frames, UInt32(MemoryLayout<UInt32>.size)
            ) == noErr
        else { return false }

        var callback = AURenderCallbackStruct(
            inputProc: Self.inputRenderCallback,
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        guard
            AudioUnitSetProperty(
                unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0,
                &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)
            ) == noErr
        else { return false }

        return true
    }

    private func configureEQBands(_ eqUnit: AudioUnit) -> Bool {
        var bandCount = UInt32(Self.totalEQBands)
        guard
            AudioUnitSetProperty(
                eqUnit, kAUNBandEQProperty_NumberOfBands, kAudioUnitScope_Global, 0,
                &bandCount, UInt32(MemoryLayout<UInt32>.size)
            ) == noErr
        else { return false }

        for index in 0..<AudioEffectsConfiguration.bandCount {
            let offset = UInt32(index)
            AudioUnitSetParameter(
                eqUnit, AudioUnitParameterID(kAUNBandEQParam_FilterType) + offset,
                kAudioUnitScope_Global, 0, Float(kAUNBandEQFilterType_Parametric), 0)
            AudioUnitSetParameter(
                eqUnit, AudioUnitParameterID(kAUNBandEQParam_Frequency) + offset,
                kAudioUnitScope_Global, 0, AudioEffectsConfiguration.bandFrequencies[index], 0)
            AudioUnitSetParameter(
                eqUnit, AudioUnitParameterID(kAUNBandEQParam_Bandwidth) + offset,
                kAudioUnitScope_Global, 0, 1.0, 0)
            AudioUnitSetParameter(
                eqUnit, AudioUnitParameterID(kAUNBandEQParam_BypassBand) + offset,
                kAudioUnitScope_Global, 0, 0, 0)
            AudioUnitSetParameter(
                eqUnit, AudioUnitParameterID(kAUNBandEQParam_Gain) + offset,
                kAudioUnitScope_Global, 0, 0, 0)
        }

        // Band 10: Low-Shelf Bass Boost at 85 Hz.
        let bassOffset = UInt32(Self.bassBoostBandIndex)
        AudioUnitSetParameter(
            eqUnit, AudioUnitParameterID(kAUNBandEQParam_FilterType) + bassOffset,
            kAudioUnitScope_Global, 0, Float(kAUNBandEQFilterType_LowShelf), 0)
        AudioUnitSetParameter(
            eqUnit, AudioUnitParameterID(kAUNBandEQParam_Frequency) + bassOffset,
            kAudioUnitScope_Global, 0, 85.0, 0)
        AudioUnitSetParameter(
            eqUnit, AudioUnitParameterID(kAUNBandEQParam_Bandwidth) + bassOffset,
            kAudioUnitScope_Global, 0, 0.7, 0)
        AudioUnitSetParameter(
            eqUnit, AudioUnitParameterID(kAUNBandEQParam_BypassBand) + bassOffset,
            kAudioUnitScope_Global, 0, 0, 0)
        AudioUnitSetParameter(
            eqUnit, AudioUnitParameterID(kAUNBandEQParam_Gain) + bassOffset,
            kAudioUnitScope_Global, 0, 0, 0)

        return true
    }

    private func configureLimiter(_ limiterUnit: AudioUnit) -> Bool {
        AudioUnitSetParameter(
            limiterUnit, kLimiterParam_AttackTime, kAudioUnitScope_Global, 0, 0.005, 0)
        AudioUnitSetParameter(
            limiterUnit, kLimiterParam_DecayTime, kAudioUnitScope_Global, 0, 0.05, 0)
        AudioUnitSetParameter(
            limiterUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, 0.0, 0)
        return true
    }

    private static let inputRenderCallback: AURenderCallback = {
        inRefCon, _, _, _, _, ioData -> OSStatus in
        guard let ioData else { return noErr }
        let session = Unmanaged<TapSession>.fromOpaque(inRefCon).takeUnretainedValue()
        guard let sourcePtr = session.activeInput else { return noErr }
        let src = UnsafeMutableAudioBufferListPointer(sourcePtr)
        let dst = UnsafeMutableAudioBufferListPointer(ioData)
        let count = min(src.count, dst.count)
        for index in 0..<count {
            let bytes = min(Int(src[index].mDataByteSize), Int(dst[index].mDataByteSize))
            dst[index].mDataByteSize = UInt32(bytes)
            if let sData = src[index].mData, let dData = dst[index].mData, bytes > 0 {
                memcpy(dData, sData, bytes)
            }
        }
        return noErr
    }
}
