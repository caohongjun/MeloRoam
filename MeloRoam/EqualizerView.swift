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
                            let label = AudioEffectsConfiguration.bandLabels[index]
                            VStack(spacing: 8) {
                                AudioEffectSlider(
                                    axis: .vertical,
                                    value: config.bandGains[index],
                                    range: AudioEffectsConfiguration.eqRange,
                                    isLocked: !isPro,
                                    onChange: { store.setEqualizerBandGain(at: index, to: $0) },
                                    onLockedAttempt: { store.pro.presentPaywall(.audioEffects) }
                                )
                                .accessibilityLabel(label)

                                Text(label)
                                    .font(.system(size: 10, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .accessibilityHidden(true)
                            }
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

                AudioEffectSlider(
                    axis: .horizontal,
                    value: config.bassBoostDB,
                    range: AudioEffectsConfiguration.bassBoostRange,
                    isLocked: !isPro,
                    onChange: { store.setBassBoostDB($0) },
                    onLockedAttempt: { store.pro.presentPaywall(.audioEffects) }
                )
                .accessibilityLabel("Bass Boost")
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

                AudioEffectSlider(
                    axis: .horizontal,
                    value: config.preampDB,
                    range: AudioEffectsConfiguration.preampRange,
                    isLocked: !isPro,
                    onChange: { store.setPreampDB($0) },
                    onLockedAttempt: { store.pro.presentPaywall(.audioEffects) }
                )
                .accessibilityLabel("Preamp")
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

// MARK: - Equalizer, bass boost and preamp

private struct AudioEffectSlider: View {
    @Environment(\.appTheme) private var theme
    let axis: Axis
    let value: Float
    let range: ClosedRange<Float>
    let isLocked: Bool
    let onChange: (Float) -> Void
    let onLockedAttempt: () -> Void

    @Namespace private var trackSpace
    @GestureState private var adjustment: Adjustment?
    private let thumbSize: CGFloat = 18
    private let gripSize: CGFloat = 36

    private struct Adjustment: Equatable {
        let start: Float
        let target: Float
        let hasMoved: Bool
    }

    var body: some View {
        let vertical = axis == .vertical
        GeometryReader { proxy in
            let size = proxy.size
            let travel = max(1, (vertical ? size.height : size.width) - thumbSize)
            let displayed = isLocked ? value : (adjustment?.target ?? value)
            let fraction = CGFloat((displayed - range.lowerBound) / (range.upperBound - range.lowerBound))
            let fill = thumbSize / 2 + min(max(fraction, 0), 1) * travel
            let center = CGPoint(x: vertical ? size.width / 2 : fill, y: vertical ? size.height - fill : size.height / 2)
            // Keep each grip within its own band so adjacent sliders never overlap.
            let grip = CGSize(width: min(size.width, gripSize), height: min(size.height, gripSize))

            ZStack(alignment: vertical ? .bottom : .leading) {
                Capsule()
                    .fill(theme.surfaceContainerHighest)
                    .frame(width: vertical ? 4 : size.width, height: vertical ? size.height : 4)
                    .allowsHitTesting(false)
                Capsule()
                    .fill(theme.accent)
                    .frame(width: vertical ? 4 : fill, height: vertical ? fill : 4)
                    .allowsHitTesting(false)
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .scaleEffect(adjustment == nil ? 1 : 1.18)
                    .frame(width: grip.width, height: grip.height)
                    .contentShape(Rectangle())
                    .highPriorityGesture(thumbDrag(center: center, grip: grip, travel: travel))
                    .position(center)
            }
            .coordinateSpace(name: trackSpace)
        }
        .frame(height: vertical ? 152 : 28)
        .onChange(of: adjustment) { previous, current in
            guard let current, current.hasMoved else { return }
            if isLocked {
                if previous?.hasMoved != true { onLockedAttempt() }
            } else if current.target != value {
                onChange(current.target)
            }
        }
        .accessibilityElement()
        .accessibilityValue(EqualizerView.formatDecibels(value))
        .accessibilityAdjustableAction { direction in
            guard !isLocked else { onLockedAttempt(); return }
            let next = value + (direction == .increment ? 0.5 : -0.5)
            let target = min(range.upperBound, max(range.lowerBound, next))
            if target != value { onChange(target) }
        }
    }

    private func thumbDrag(center: CGPoint, grip: CGSize, travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(trackSpace))
            .updating($adjustment) { event, state, _ in
                if state == nil {
                    // Reject touches on the track even if the system expands the hit area.
                    let start = event.startLocation
                    guard abs(start.x - center.x) <= grip.width / 2,
                        abs(start.y - center.y) <= grip.height / 2 else { return }
                }
                let delta = axis == .vertical ? -event.translation.height : event.translation.width
                let initial = state?.start ?? value
                let raw = initial + Float(delta / travel) * (range.upperBound - range.lowerBound)
                let stepped = (raw * 10).rounded() / 10
                let target = min(range.upperBound, max(range.lowerBound, stepped))
                let moved = state?.hasMoved == true || abs(delta) >= 1
                state = Adjustment(start: initial, target: moved ? target : initial, hasMoved: moved)
            }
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
