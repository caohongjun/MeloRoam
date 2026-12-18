import SwiftUI
import MeloRoamCore

struct EqualizerView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var showingCustomPresets = false

    private var config: AudioEffectsConfiguration { store.audioEffects }
    private var isPro: Bool { store.pro.isPro }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterLG) {
                header
                masterSwitchCard
                Group {
                    presetsCard
                    equalizerCard
                    bassBoostCard
                    reverbCard
                    preampCard
                }
                .opacity(config.isEnabled ? 1 : 0.65)
                .animation(Theme.Motion.stateChange, value: config.isEnabled)

                if !isPro {
                    proFooterBanner
                }
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, Theme.Spacing.gutterMD)
            .padding(.bottom, Theme.Spacing.section)
            .background { NativeScrollToTop().frame(width: 0, height: 0) }
        }
        .scrollIndicators(.never)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .onAppear { store.hidesBottomControls = true }
        .onDisappear { store.hidesBottomControls = false }
        .sheet(isPresented: $showingCustomPresets) {
            CustomPresetsSheet()
                .environment(store)
                .environment(\.appTheme, theme)
                .environment(\.locale, store.appLanguage.locale)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: Header

    private var header: some View {
        ZStack {
            HStack {
                CarbonIconButton(
                    systemName: "chevron.left",
                    accessibilityLabel: "Back",
                    size: 40,
                    foreground: theme.onSurface
                ) {
                    dismiss()
                }
                Spacer()
                Button {
                    withAnimation(Theme.Motion.stateChange) {
                        store.resetAudioEffects()
                    }
                } label: {
                    Text("Reset")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(
                            config.isAtDefaults ? theme.onSurfaceVariant.opacity(0.6) : theme.onSurface
                        )
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(theme.surfaceContainer))
                        .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(config.isAtDefaults)
            }

            Text("Equalizer & Audio Effects")
                .font(Theme.Typography.titleLg)
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: 1. Master Switch

    private var masterSwitchCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                Circle()
                    .fill(theme.accentSoft)
                    .frame(width: 40, height: 40)
                    .overlay {
                        Image(systemName: "slider.vertical.3")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(theme.accent)
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Audio Effects")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    Text("Apply equalizer and audio effects below")
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Toggle(
                    "Audio Effects",
                    isOn: Binding(
                        get: { config.isEnabled },
                        set: { store.setAudioEffectsEnabled($0) }
                    )
                )
                .labelsHidden()
                .tint(theme.accent)
            }
        }
    }

    // MARK: 2. Presets

    private var presetsCard: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        return CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack(alignment: .center) {
                    Text("Audio Presets")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    Spacer()
                    Button {
                        if isPro {
                            showingCustomPresets = true
                        } else {
                            store.pro.presentPaywall(.audioEffects) {
                                showingCustomPresets = true
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(L("Custom (\(config.customPresets.count))"))
                                .font(Theme.Typography.labelMd)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(theme.accent)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(AudioEffectPreset.allCases) { preset in
                        presetPill(preset)
                    }
                }
            }
        }
    }

    private func presetPill(_ preset: AudioEffectPreset) -> some View {
        let selected = config.selection == .builtIn(preset)
        let showProBadge = preset.requiresPro && !isPro
        return Button {
            withAnimation(Theme.Motion.stateChange) {
                store.selectAudioEffectPreset(preset)
            }
        } label: {
            HStack(spacing: 4) {
                Text(preset.localizedTitle)
                    .font(Theme.Typography.labelMd)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if showProBadge {
                    compactProBadge
                }
            }
            .foregroundStyle(selected ? theme.inverseOnSurface : theme.onSurface)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 9)
            .background(
                Capsule().fill(selected ? theme.accent : theme.surfaceContainerHigh)
            )
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: 3. 10-Band Equalizer

    private var equalizerCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterLG) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Text("Equalizer (10-Band)")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    if !isPro {
                        proBadge
                    }
                    Spacer()
                }

                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .trailing) {
                        Text("+12 dB")
                        Spacer()
                        Text("0 dB")
                        Spacer()
                        Text("−12 dB")
                    }
                    .font(Theme.Typography.labelSm)
                    .monospacedDigit()
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 40, height: 152, alignment: .trailing)

                    HStack(spacing: 0) {
                        ForEach(0..<AudioEffectsConfiguration.bandCount, id: \.self) { index in
                            EQBandSlider(
                                label: AudioEffectsConfiguration.bandLabels[index],
                                value: config.bandGains[index],
                                range: AudioEffectsConfiguration.eqRange,
                                isLocked: !isPro,
                                onChange: { newValue in
                                    store.setEqualizerBandGain(at: index, to: newValue)
                                },
                                onLockedAttempt: {
                                    store.pro.presentPaywall(.audioEffects)
                                }
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    // MARK: 4. Bass Boost

    private var bassBoostCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "hifispeaker")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 22)
                    Text("Bass Boost")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    if !isPro {
                        proBadge
                    }
                    Spacer()
                    Text(Self.formatDecibels(config.bassBoostDB))
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(theme.onSurfaceVariant)
                }

                AudioEffectHorizontalSlider(
                    value: config.bassBoostDB,
                    range: AudioEffectsConfiguration.bassBoostRange,
                    isLocked: !isPro,
                    onChange: { store.setBassBoostDB($0) },
                    onLockedAttempt: { store.pro.presentPaywall(.audioEffects) }
                )
            }
        }
    }

    // MARK: 5. Reverb

    private var reverbCard: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 22)
                    Text("Reverb")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    if !isPro {
                        proBadge
                    }
                    Spacer()
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ReverbPreset.allCases) { preset in
                        let selected = config.reverb == preset
                        Button {
                            withAnimation(Theme.Motion.stateChange) {
                                store.selectReverbPreset(preset)
                            }
                        } label: {
                            Text(preset.localizedTitle)
                                .font(Theme.Typography.labelMd)
                                .lineLimit(1)
                                .foregroundStyle(selected ? theme.inverseOnSurface : theme.onSurface)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule().fill(selected ? theme.accent : theme.surfaceContainerHigh)
                                )
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }

    // MARK: 6. Preamp

    private var preampCard: some View {
        CarbonCard(padding: Theme.Spacing.gutterLG, cornerRadius: Theme.Radius.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.gutterMD) {
                HStack(spacing: Theme.Spacing.gutterSM) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 22)
                    Text("Preamp")
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    if !isPro {
                        proBadge
                    }
                    Spacer()
                    Text(Self.formatDecibels(config.preampDB))
                        .font(Theme.Typography.monoMd)
                        .monospacedDigit()
                        .foregroundStyle(theme.onSurfaceVariant)
                }

                AudioEffectHorizontalSlider(
                    value: config.preampDB,
                    range: AudioEffectsConfiguration.preampRange,
                    isLocked: !isPro,
                    onChange: { store.setPreampDB($0) },
                    onLockedAttempt: { store.pro.presentPaywall(.audioEffects) }
                )
            }
        }
    }

    // MARK: Pro Footer & Badges

    private var proFooterBanner: some View {
        HStack(spacing: Theme.Spacing.gutterSM) {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.onSurfaceVariant)
            Text("Some advanced audio effects require MeloRoam Pro.")
                .font(Theme.Typography.labelSm)
                .foregroundStyle(theme.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                store.pro.presentPaywall(.audioEffects)
            } label: {
                HStack(spacing: 2) {
                    Text("Learn about Pro")
                        .font(Theme.Typography.labelSm)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private var proBadge: some View {
        Text("Pro")
            .font(Theme.Typography.labelSm)
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(theme.accentSoft))
            .overlay(Capsule().strokeBorder(theme.accent.opacity(0.35), lineWidth: 1))
    }

    private var compactProBadge: some View {
        Text("Pro")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(theme.accentSoft))
    }

    static func formatDecibels(_ value: Float) -> String {
        let rounded = (value * 10).rounded() / 10
        if abs(rounded) < 0.05 { return "0.0 dB" }
        return rounded > 0 ? String(format: "+%.1f dB", rounded) : String(format: "%.1f dB", rounded)
    }
}

// MARK: - Vertical 10-Band EQ Slider

private struct EQBandSlider: View {
    @Environment(\.appTheme) private var theme
    let label: String
    let value: Float
    let range: ClosedRange<Float>
    let isLocked: Bool
    let onChange: (Float) -> Void
    let onLockedAttempt: () -> Void

    @State private var triggeredPaywallInDrag = false

    private let trackHeight: CGFloat = 152
    private let trackWidth: CGFloat = 4
    private let thumbSize: CGFloat = 13

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let usableHeight = max(1, proxy.size.height - thumbSize)
                let normalized = CGFloat(
                    (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                )
                let clamped = min(max(normalized, 0), 1)
                let thumbY = (1 - clamped) * usableHeight + thumbSize / 2
                let fillHeight = max(thumbSize / 2, proxy.size.height - thumbY)

                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(theme.surfaceContainerHighest)
                        .frame(width: trackWidth, height: proxy.size.height)

                    Capsule()
                        .fill(theme.accent)
                        .frame(width: trackWidth, height: fillHeight)

                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 0.5))
                        .shadow(color: Color.black.opacity(0.25), radius: 2, y: 1)
                        .frame(width: thumbSize, height: thumbSize)
                        .position(x: proxy.size.width / 2, y: thumbY)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if isLocked {
                                if !triggeredPaywallInDrag {
                                    triggeredPaywallInDrag = true
                                    onLockedAttempt()
                                }
                                return
                            }
                            let y = min(max(gesture.location.y - thumbSize / 2, 0), usableHeight)
                            let ratio = Float(1 - y / usableHeight)
                            let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                            let stepped = (raw * 2).rounded() / 2
                            if stepped != value {
                                onChange(stepped)
                            }
                        }
                        .onEnded { _ in
                            triggeredPaywallInDrag = false
                        }
                )
            }
            .frame(height: trackHeight)

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(theme.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(EqualizerView.formatDecibels(value))
    }
}

// MARK: - Horizontal Audio Effect Slider

private struct AudioEffectHorizontalSlider: View {
    @Environment(\.appTheme) private var theme
    let value: Float
    let range: ClosedRange<Float>
    let isLocked: Bool
    let onChange: (Float) -> Void
    let onLockedAttempt: () -> Void

    @State private var triggeredPaywallInDrag = false

    private let trackHeight: CGFloat = 4
    private let thumbSize: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            let usableWidth = max(1, proxy.size.width - thumbSize)
            let normalized = CGFloat(
                (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            )
            let clamped = min(max(normalized, 0), 1)
            let thumbX = clamped * usableWidth + thumbSize / 2

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.surfaceContainerHighest)
                    .frame(height: trackHeight)

                Capsule()
                    .fill(theme.accent)
                    .frame(width: max(thumbSize / 2, thumbX), height: trackHeight)

                Circle()
                    .fill(Color.white)
                    .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 0.5))
                    .shadow(color: Color.black.opacity(0.25), radius: 2, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: thumbX, y: proxy.size.height / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if isLocked {
                            if !triggeredPaywallInDrag {
                                triggeredPaywallInDrag = true
                                onLockedAttempt()
                            }
                            return
                        }
                        let x = min(max(gesture.location.x - thumbSize / 2, 0), usableWidth)
                        let ratio = Float(x / usableWidth)
                        let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        let stepped = (raw * 2).rounded() / 2
                        if stepped != value {
                            onChange(stepped)
                        }
                    }
                    .onEnded { _ in
                        triggeredPaywallInDrag = false
                    }
            )
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityValue(EqualizerView.formatDecibels(value))
    }
}

// MARK: - Custom Presets Sheet

private struct CustomPresetsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var showingSavePrompt = false
    @State private var newPresetName = ""
    @State private var renamingPreset: CustomAudioEffectPreset?
    @State private var renameText = ""

    private var presets: [CustomAudioEffectPreset] { store.audioEffects.customPresets }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.gutterLG) {
                    Button {
                        newPresetName = ""
                        showingSavePrompt = true
                    } label: {
                        HStack(spacing: Theme.Spacing.gutterSM) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Save Current Settings")
                                .font(Theme.Typography.labelLg)
                        }
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(theme.accent))
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)

                    if presets.isEmpty {
                        CarbonCard(padding: Theme.Spacing.gutterXL, cornerRadius: Theme.Radius.xl) {
                            VStack(spacing: Theme.Spacing.gutterSM) {
                                Image(systemName: "slider.vertical.3")
                                    .font(.system(size: 28))
                                    .foregroundStyle(theme.onSurfaceVariant)
                                Text("No Custom Presets")
                                    .font(Theme.Typography.titleMd)
                                    .foregroundStyle(theme.onSurface)
                                Text("Save your current equalizer, preamp, bass boost, and reverb settings for quick switching.")
                                    .font(Theme.Typography.labelMd)
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Theme.Spacing.gutterSM)
                        }
                    } else {
                        CarbonGroupedList {
                            ForEach(Array(presets.enumerated()), id: \.element.id) { index, preset in
                                if index > 0 {
                                    Divider().overlay(theme.outlineVariant)
                                }
                                customPresetRow(preset)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, Theme.Spacing.gutterLG)
                .padding(.bottom, Theme.Spacing.section)
            }
            .scrollIndicators(.never)
            .navigationTitle("Custom Presets")
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground(reservesBottomChrome: false)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
            .alert("Save Custom Preset", isPresented: $showingSavePrompt) {
                TextField("Preset Name", text: $newPresetName)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    store.saveCustomAudioEffectPreset(name: newPresetName)
                }
                .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert(
                "Rename Preset",
                isPresented: Binding(
                    get: { renamingPreset != nil },
                    set: { if !$0 { renamingPreset = nil } }
                )
            ) {
                TextField("Preset Name", text: $renameText)
                Button("Cancel", role: .cancel) { renamingPreset = nil }
                Button("Save") {
                    if let preset = renamingPreset {
                        store.renameCustomAudioEffectPreset(id: preset.id, to: renameText)
                    }
                    renamingPreset = nil
                }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func customPresetRow(_ preset: CustomAudioEffectPreset) -> some View {
        let isSelected = store.audioEffects.selection == .customPreset(id: preset.id)
        return HStack(spacing: Theme.Spacing.gutterMD) {
            Button {
                withAnimation(Theme.Motion.stateChange) {
                    store.selectCustomAudioEffectPreset(id: preset.id)
                }
                dismiss()
            } label: {
                HStack(spacing: Theme.Spacing.gutterMD) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.name)
                            .font(Theme.Typography.bodyMd)
                            .foregroundStyle(isSelected ? theme.accent : theme.onSurface)
                            .lineLimit(1)
                        Text(presetSummary(preset))
                            .font(Theme.Typography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(theme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button("Rename", systemImage: "pencil") {
                    renameText = preset.name
                    renamingPreset = preset
                }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    withAnimation(Theme.Motion.stateChange) {
                        store.deleteCustomAudioEffectPreset(id: preset.id)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, Theme.Spacing.gutterLG)
        .padding(.vertical, Theme.Spacing.gutterMD)
    }

    private func presetSummary(_ preset: CustomAudioEffectPreset) -> String {
        var parts: [String] = []
        if abs(preset.preampDB) >= 0.05 {
            parts.append("\(L("Preamp")) \(EqualizerView.formatDecibels(preset.preampDB))")
        }
        if preset.bassBoostDB >= 0.05 {
            parts.append("\(L("Bass Boost")) \(EqualizerView.formatDecibels(preset.bassBoostDB))")
        }
        if preset.reverb != .off {
            parts.append(preset.reverb.localizedTitle)
        }
        return parts.isEmpty ? L("10-Band EQ") : parts.joined(separator: " · ")
    }
}

// MARK: - Localized Titles

extension AudioEffectPreset {
    var localizedTitle: String {
        switch self {
        case .flat: L("Flat")
        case .pop: L("Pop")
        case .rock: L("Rock")
        case .acoustic: L("Acoustic")
        case .classical: L("Classical")
        case .dance: L("Dance")
        case .vocal: L("Vocal")
        case .jazz: L("Jazz")
        }
    }
}

extension ReverbPreset {
    var localizedTitle: String {
        switch self {
        case .off: L("Off")
        case .room: L("Room")
        case .chamber: L("Chamber")
        case .hall: L("Hall")
        case .cathedral: L("Cathedral")
        }
    }
}
