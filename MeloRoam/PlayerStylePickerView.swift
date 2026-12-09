import SwiftUI
import MeloRoamCore

struct PlayerStylePickerView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    /// Optional cover artwork for live style thumbnails (from Now Playing or current song).
    var coverArt: String?
    /// Optional binding used when opened from Now Playing so Free users can preview Vinyl temporarily.
    var previewStyle: Binding<PlayerStyleOption?>? = nil

    @State private var focusedStyle: PlayerStyleOption = .classic

    private var activeAppliedStyle: PlayerStyleOption {
        previewStyle?.wrappedValue ?? store.effectivePlayerStyle
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text("Choose how your Now Playing artwork looks.")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 14) {
                        ForEach(PlayerStyleOption.allCases) { option in
                            styleCard(option)
                        }
                    }

                    actionFooter
                }
                .padding(20)
            }
            .scrollIndicators(.never)
            .navigationTitle("Player Style")
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .onAppear {
            focusedStyle = activeAppliedStyle
        }
    }

    private func styleCard(_ option: PlayerStyleOption) -> some View {
        let isFocused = focusedStyle == option
        let isApplied = store.effectivePlayerStyle == option
        let isLocked = option.requiresPro && !store.pro.isPro

        return Button {
            focusedStyle = option
            if !isLocked {
                previewStyle?.wrappedValue = nil
                store.selectPlayerStyle(option)
            } else if let previewStyle {
                // Allow Free users to preview Vinyl live on the player without persisting it.
                previewStyle.wrappedValue = option
            }
        } label: {
            VStack(spacing: Theme.Spacing.gutterMD) {
                styleThumbnail(option)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Text(option.displayName)
                            .font(Theme.Typography.titleMd)
                            .foregroundStyle(theme.onSurface)
                        if isLocked {
                            Text("PRO")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accent.opacity(0.22), in: Capsule())
                                .foregroundStyle(theme.accent)
                        }
                    }
                    Text(statusText(option: option, isApplied: isApplied, isLocked: isLocked))
                        .font(Theme.Typography.labelMd)
                        .foregroundStyle(isApplied ? theme.accent : theme.onSurfaceVariant)
                }
            }
            .padding(Theme.Spacing.gutterMD)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                isFocused ? theme.surfaceContainerHigh : theme.surfaceContainerLow,
                in: RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous)
                    .strokeBorder(isFocused ? theme.accent : theme.outlineVariant, lineWidth: isFocused ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func styleThumbnail(_ option: PlayerStyleOption) -> some View {
        switch option {
        case .classic:
            ArtworkView(id: coverArt, size: 320, cornerRadius: Theme.Radius.lg)
        case .vinyl:
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                VinylArtworkView(coverArt: coverArt, isPlaying: false, isExpanded: false, diameter: side)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
    }

    @ViewBuilder
    private var actionFooter: some View {
        if focusedStyle.requiresPro && !store.pro.isPro {
            VStack(spacing: 10) {
                Button {
                    dismiss()
                    store.pro.presentPaywall(.playerStyle) {
                        store.selectedPlayerStyle = focusedStyle
                        previewStyle?.wrappedValue = nil
                    }
                } label: {
                    Text("Apply \(focusedStyle.displayName) · Unlock Pro")
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(theme.inverseOnSurface)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Capsule().fill(theme.accent))
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)

                if previewStyle != nil {
                    Button("Revert to Classic") {
                        previewStyle?.wrappedValue = nil
                        focusedStyle = .classic
                        store.selectPlayerStyle(.classic)
                        dismiss()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.secondary)
                    .frame(minHeight: 40)
                }
            }
        } else {
            Button {
                previewStyle?.wrappedValue = nil
                store.selectPlayerStyle(focusedStyle)
                dismiss()
            } label: {
                Text("Done")
                    .font(Theme.Typography.labelLg)
                    .foregroundStyle(theme.inverseOnSurface)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(theme.accent))
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
    }

    private func statusText(option: PlayerStyleOption, isApplied: Bool, isLocked: Bool) -> String {
        if isApplied { return String(localized: "Active") }
        if isLocked {
            return previewStyle?.wrappedValue == option
                ? String(localized: "Previewing") : String(localized: "Tap to preview")
        }
        return String(localized: "Free")
    }
}

extension PlayerStyleOption {
    var displayName: String {
        switch self {
        case .classic: String(localized: "Classic")
        case .vinyl: String(localized: "Vinyl")
        }
    }
}
