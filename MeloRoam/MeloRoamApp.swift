import SwiftUI
import MeloRoamCore

@main
struct MeloRoamApp: App {
    @State private var store = AppStore()
    @AppStorage("appearance") private var appearance = AppearanceMode.system
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environmentObject(store.player)
                .environmentObject(store.player.interface)
                .environmentObject(store.appearance)
                .onAppear { appearance.apply() }
                .onChange(of: appearance) { _, mode in mode.apply() }
                // No scroll bars anywhere; this reaches every scroll view and list, sheets included.
                .scrollIndicators(.never)
        }
    }
}

private enum AppTab: Hashable {
    case library, settings, search
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @EnvironmentObject private var appearance: ArtworkAppearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = AppTab.library
    @State private var searchQuery = ""
    @State private var searchPresented = false

    var body: some View {
        @Bindable var store = store
        appContent
            .musicImporter()
            .task { await store.launch() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                // Pick up files added to linked folders (for example in iCloud Drive) while away.
                case .active:
                    store.pro.handleSceneDidBecomeActive()
                    Task { await store.rescanLinkedFolders() }
                // A long import may be suspended with the app; keep what it has added so far.
                case .background: store.saveLibrary()
                default: break
                }
            }
            .onOpenURL { url in Task { await store.importFiles([url]) } }
            .overlay(alignment: .top) {
                if store.importShowsProgress {
                    HStack {
                        ProgressView(); Text(store.importProgress)
                    }
                    .padding().glassEffect().padding(.top, 8)
                }
            }
            .background {
                PlayerPresentation(store: store, isPresented: interface.expanded, reduceMotion: reduceMotion)
            }
            .allowsHitTesting(!interface.expanded)
            .accessibilityHidden(interface.expanded)
            .background(AppBackground())
            .alert(
                "MeloRoam",
                isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.dismissNotice() } })
            ) {
                if let reason = store.noticeUpgradeReason {
                    if store.pro.status == .unknown {
                        Button("Retry Verification") {
                            store.dismissNotice()
                            Task { await store.pro.refreshEntitlements() }
                        }
                    } else if !store.pro.isPro {
                        Button("Upgrade to Pro") {
                            store.dismissNotice()
                            store.pro.presentPaywall(reason)
                        }
                    }
                }
                Button("OK", role: .cancel) { store.dismissNotice() }
            } message: {
                Text(store.notice ?? "")
            }
            .sheet(
                item: Binding(
                    get: { !interface.expanded ? store.pro.paywallContext : nil },
                    set: { if $0 == nil { store.pro.dismissPaywall() } })
            ) { context in
                ProPaywallView(context: context)
                    .environment(store)
                    .environment(\.appTheme, appearance.theme.library(for: store.effectiveColorTheme))
            }
            // Song menus in the player's sheets present their own prompts.
            .songPrompts(isActive: !interface.expanded)
            .environment(\.appTheme, appearance.theme.library(for: store.effectiveColorTheme))
            .tint(appearance.theme.library(for: store.effectiveColorTheme).accent)
            .task(id: "\(interface.expanded):\(store.sessionID):\(interface.current?.coverArt ?? "")") {
                guard !interface.expanded else { return }
                await appearance.update(
                    coverArt: interface.current?.coverArt, library: store.library, cache: store.artwork,
                    reduceMotion: reduceMotion)
            }
    }

    private var appContent: some View {
        TabView(selection: $selection) {
            Tab("Library", systemImage: "music.note.square.stack", value: AppTab.library) {
                AlbumNavigationStack(isActive: selection == .library && !interface.expanded) { LibraryHomeView() }
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                NavigationStack { SettingsView() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: .search, role: .search) {
                AlbumNavigationStack(isActive: selection == .search && !interface.expanded) {
                    MusicSearchView(query: $searchQuery)
                }
                .searchable(
                    text: $searchQuery, isPresented: $searchPresented, prompt: "Albums, artists, tracks"
                )
            }
        }
        .tabViewSearchActivation(.searchTabSelection)
        .onChange(of: selection) { _, tab in
            if tab != .search { searchPresented = false }
        }
        // Settings has no library pages, so pages opened from the player go to Library.
        .onChange(of: store.pageRequest) { _, page in
            if page != nil, selection == .settings { selection = .library }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(BottomMiniPlayerAccessory(enabled: interface.current != nil))
    }
}

private struct BottomMiniPlayerAccessory: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: enabled) {
                MiniPlayer()
            }
        } else {
            content.overlay(alignment: .bottom) {
                if enabled {
                    MiniPlayer()
                        .glassEffect(.regular, in: .capsule)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 64)
                }
            }
        }
    }
}
