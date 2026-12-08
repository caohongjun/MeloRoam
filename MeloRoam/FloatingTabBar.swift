import SwiftUI

enum AppTab: Hashable {
    case library, playlist, settings, search
}

/// Floating pill navigation bar (Library / Playlists / Settings) + detached circular Search button,
/// matching Carbon & Ember's bottom chrome.
struct FloatingTabBar: View {
    @Environment(\.appTheme) private var theme
    @Binding var selection: AppTab
    let onSearch: () -> Void

    private var primaryTabs: [(tab: AppTab, title: LocalizedStringKey, symbol: String, activeSymbol: String)] {
        [
            (.library, "Library", "music.note.square.stack", "music.note.square.stack.fill"),
            (.playlist, "Playlists", "music.note.list", "music.note.list"),
            (.settings, "Settings", "gearshape", "gearshape.fill"),
        ]
    }

    var body: some View {
        GlassEffectContainer(spacing: Theme.Spacing.gutterMD) {
            HStack(spacing: Theme.Spacing.gutterMD) {
                HStack(spacing: Theme.Spacing.gutterXS) {
                    ForEach(primaryTabs, id: \.tab) { item in
                        let isSelected = selection == item.tab
                        Button {
                            withAnimation(Theme.Motion.stateChange) {
                                selection = item.tab
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: isSelected ? item.activeSymbol : item.symbol)
                                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                                Text(item.title)
                                    .font(Theme.Typography.labelSm)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSelected ? theme.accent : theme.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background {
                                if isSelected {
                                    Capsule().fill(theme.surfaceContainerHigh.opacity(0.28))
                                }
                            }
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(6)
                // Clear glass rather than a tinted material, so the page underneath shows through.
                .glassEffect(.regular, in: Capsule())

                let isSearchSelected = selection == .search
                Button(action: onSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(isSearchSelected ? theme.accent : theme.onSurface)
                        .frame(width: 56, height: 56)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search library")
                .accessibilityAddTraits(isSearchSelected ? .isSelected : [])
            }
        }
    }
}
