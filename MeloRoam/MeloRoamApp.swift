import SwiftUI
import MeloRoamCore

@main
struct MeloRoamApp: App {
    @State private var store = AppStore.shared
    @AppStorage("appearance") private var appearance = AppearanceMode.dark
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environmentObject(store.player)
                .environmentObject(store.player.interface)
                .environmentObject(store.appearance)
                .environment(\.locale, store.appLanguage.locale)
                .onAppear {
                    appearance.apply()
                    UserDefaults(suiteName: ShareImportConstants.appGroupID)?
                        .set(appearance.rawValue, forKey: ShareImportConstants.SharedDefaultsKey.appearance)
                }
                .onChange(of: appearance) { _, mode in
                    mode.apply()
                    UserDefaults(suiteName: ShareImportConstants.appGroupID)?
                        .set(mode.rawValue, forKey: ShareImportConstants.SharedDefaultsKey.appearance)
                }
                // No scroll bars anywhere; this reaches every scroll view and list, sheets included.
                .scrollIndicators(.never)
        }
    }
}

extension GeometryProxy {
    /// Reserved regions are local to the view. A split window may not intersect the fold at all.
    var activeDivision: CGRect? {
        if #available(iOS 27.1, *), let region = reservedRegions(kind: .division).first(where: { $0.isActive }) {
            let rect = region.frame
            let margins = region.margins
            return CGRect(x: rect.minX - margins.leading, y: rect.minY - margins.top,
                          width: rect.width + margins.leading + margins.trailing,
                          height: rect.height + margins.top + margins.bottom)
        }
        return nil
    }
}

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(AppStore.self) private var store
    @EnvironmentObject private var interface: PlaybackInterfaceState
    @EnvironmentObject private var appearance: ArtworkAppearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = AppTab.library
    @State private var searchQuery = ""
    @State private var searchRequest = 0
    @State private var searchFieldFocused = false
    @State private var keyboardVisible = false
    @State private var showingImport = false
    /// Picked once, after the music and playlists have loaded.
    @State private var choseStartTab = false
    @State private var bottomControlsHeight: CGFloat = 0

    var body: some View {
        @Bindable var store = store
        let content = GeometryReader { window in
            let columns = PlaybackColumns(width: window.size.width, height: window.size.height,
                                          regular: horizontalSize == .regular, division: window.activeDivision)
            let book = window.activeDivision.map { $0.height > $0.width } == true
            // Keep every tab's NavigationStack mounted while the sidebar appears or disappears.
            HStack(spacing: 0) {
                if let columns {
                    librarySidebar
                        .frame(width: book ? columns.leading : min(280, window.size.width * 0.30))
                    if book { Color.clear.frame(width: columns.gap) } else { Divider() }
                }
                appContent(sidebar: columns != nil, horizontalBar: window.size.width >= 620 && window.size.height < 480)
            }
        }
        content
            .musicImporter()
            .task {
                await store.launch()
                guard !choseStartTab else { return }
                choseStartTab = true
                withAnimation(Theme.Motion.stateChange) {
                    selection = store.songs.isEmpty || store.playlists.isEmpty ? .library : .playlist
                }
            }
            // Tapping anywhere that isn't a text field closes the keyboard, buttons included.
            .background {
                if store.newPlaylistRequest == nil {
                    KeyboardDismissalLayer().frame(width: 0, height: 0)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                // Pick up shared files staged by the Share Extension and files added to linked folders.
                case .active:
                    store.reviewPromptAppBecameActive()
                    Task {
                        await store.importPendingSharedFiles()
                        await store.rescanLinkedFolders()
                    }
                // A long import may be suspended with the app; keep what it has added so far.
                case .background:
                    store.reviewPromptAppEnteredBackground()
                    store.saveLibrary()
                default: break
                }
            }
            .onOpenURL { url in
                if url.scheme == "meloroam" && url.host == "player" {
                    Task {
                        await store.waitUntilLoaded()
                        if store.player.current != nil {
                            store.player.expanded = true
                        } else {
                            selection = .library
                        }
                    }
                } else if url.isFileURL {
                    Task { await store.importFiles([url]) }
                }
            }
            .overlay(alignment: .top) {
                if store.importShowsProgress {
                    HStack {
                        ProgressView(); Text(store.importProgress)
                    }
                    .padding().glassEffect().padding(.top, 8)
                } else if let feedback = interface.feedbackMessage {
                    HStack(spacing: Theme.Spacing.gutterSM) {
                        Image(systemName: "text.line.first.and.arrowtriangle.forward")
                            .font(.system(size: 14, weight: .semibold))
                        Text(feedback)
                            .font(Theme.Typography.labelLg)
                    }
                    .padding(.horizontal, Theme.Spacing.gutterLG)
                    .padding(.vertical, Theme.Spacing.gutterSM)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(Theme.Motion.stateChange, value: interface.feedbackMessage)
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
                if let receipt = store.noticeImport {
                    importActions(receipt)
                    if !receipt.failedFiles.isEmpty {
                        Button(L("Retry Failed (\(receipt.failedFiles.count))")) {
                            store.dismissNotice()
                            Task { await store.retryFailedFiles(receipt) }
                        }
                    }
                }
                if let reason = store.noticeUpgradeReason, !store.pro.isPro {
                    let batchID = store.noticeBatchID
                    Button(store.pro.status == .unknown ? L("Retry Verification") : L("Upgrade to Pro")) {
                        store.dismissNotice()
                        if reason == .songLimit {
                            store.requestQuotaUpgrade(for: batchID)
                        } else {
                            store.pro.presentPaywall(reason)
                        }
                    }
                }
                Button("OK", role: .cancel) { store.dismissNotice() }
            } message: {
                Text(store.notice ?? "")
            }
            .networkAccessAlert($store.networkAccessPrompt)
            .sheet(item: $store.presentedImport, onDismiss: { store.reviewPromptInteractionEnded() }) { receipt in
                ImportedSongsView(receipt: receipt)
            }
            .sheet(
                item: Binding(
                    get: { !interface.expanded ? store.pro.paywallContext : nil },
                    set: { if $0 == nil { store.pro.dismissPaywall() } }),
                onDismiss: {
                    store.pro.paywallDidDismiss()
                    store.reviewPromptInteractionEnded()
                }
            ) { context in
                ProPaywallView(context: context)
                    .environment(store)
                    .environment(\.appTheme, appearance.theme.library(for: context.previewTheme ?? store.effectiveColorTheme))
                    .environment(\.locale, store.appLanguage.locale)
            }
            // Song menus in the player's sheets present their own prompts.
            .songPrompts(isActive: !interface.expanded && store.presentedImport == nil)
            .environment(\.appTheme, appearance.theme.library(for: store.effectiveColorTheme))
            .tint(appearance.theme.library(for: store.effectiveColorTheme).accent)
    }

    private var showsMiniPlayer: Bool {
        interface.current != nil && !keyboardVisible && !(selection == .search && searchFieldFocused)
            && !(selection == .library && showingImport)
    }

    @ViewBuilder private func importActions(_ receipt: ImportReceipt) -> some View {
        if !receipt.songIDs.isEmpty {
            let count = receipt.songIDs.filter { store.track($0)?.needsOrganization == true }.count
            if count > 0 {
                Button(L("Needs Organizing (\(count))")) {
                    showImport(receipt, organize: true)
                }
            }
            Button("View This Import") { showImport(receipt, organize: false) }
        }
    }

    private func showImport(_ receipt: ImportReceipt, organize: Bool) {
        store.dismissNotice()
        store.player.expanded = false
        var batch = receipt
        batch.organize = organize
        store.presentedImport = batch
    }

    private var librarySidebar: some View {
        List {
            Section("MeloRoam") {
                sidebarItem(.library, "Library", "music.note.square.stack")
                sidebarItem(.playlist, "Playlists", "music.note.list")
                sidebarItem(.search, "Search library", "magnifyingglass")
                sidebarItem(.settings, "Settings", "gearshape")
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(.ultraThinMaterial)
    }

    private func sidebarItem(_ tab: AppTab, _ title: LocalizedStringKey, _ icon: String) -> some View {
        Button {
            if tab == .search { searchRequest += 1 }
            choseStartTab = true
            selection = tab
        } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .listRowSeparator(.hidden)
        .listRowBackground(RoundedRectangle(cornerRadius: Theme.Radius.md)
            .fill(selection == tab ? appearance.theme.library(for: store.effectiveColorTheme).accentSoft : Color.clear))
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
    }

    private func appContent(sidebar: Bool, horizontalBar: Bool) -> some View {
        // Keep tabContent full-height so NavigationStack never resizes mid-transition when a
        // detail page (such as Equalizer) hides bottomControls. Content scrolls underneath the
        // floating Liquid Glass chrome so it blurs through, while bottomChromeInset propagates
        // into each page inside NavigationStack so scrollable content can scroll above the bar.
        ZStack(alignment: .bottom) {
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(
                    \.bottomChromeInset,
                    store.hidesBottomControls || keyboardVisible || (sidebar && !showsMiniPlayer)
                        ? 0 : bottomControlsHeight)

            // Typing moves the floating navigation (mini player + tab bar) out of the way.
            if !store.hidesBottomControls && !keyboardVisible && (!sidebar || showsMiniPlayer) {
                bottomControls(sidebar: sidebar, horizontal: horizontalBar)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomControlsHeight = $0 }
                    .transition(.opacity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .animation(Theme.Motion.stateChange, value: store.hidesBottomControls)
        .onChange(of: selection) {
            choseStartTab = true
            if selection != .settings && store.hidesBottomControls {
                store.hidesBottomControls = false
            }
        }
        // Settings has no library pages, so pages opened from the player go to Library.
        .onChange(of: store.pageRequest) { _, page in
            if page != nil, selection == .settings { selection = .library }
        }
    }

    private var tabContent: some View {
        ZStack {
            tabLayer(.library) {
                AlbumNavigationStack(isActive: selection == .library && !interface.expanded, isLibraryTab: true) {
                    LibraryHomeView()
                }
                .onPreferenceChange(ImportPageVisible.self) { visible in
                    showingImport = visible
                    store.setImportPageVisible(visible)
                }
                .id(store.appLanguage)
            }
            tabLayer(.playlist) {
                AlbumNavigationStack(isActive: selection == .playlist && !interface.expanded) {
                    PlaylistsView()
                }
                .id(store.appLanguage)
            }
            tabLayer(.settings) {
                NavigationStack { SettingsView() }
            }
            tabLayer(.search) {
                AlbumNavigationStack(isActive: selection == .search && !interface.expanded) {
                    MusicSearchView(query: $searchQuery, isActive: selection == .search && !interface.expanded) {
                        searchFieldFocused = $0
                    }
                }
                .id("\(searchRequest):\(store.appLanguage.rawValue)")
            }
        }
    }

    private func bottomControls(sidebar: Bool, horizontal: Bool) -> some View {
        let layout = horizontal
            ? AnyLayout(HStackLayout(spacing: Theme.Spacing.gutterMD))
            : AnyLayout(VStackLayout(spacing: Theme.Spacing.gutterSM))
        return layout {
            if showsMiniPlayer {
                MiniPlayer()
            }
            if !sidebar {
                FloatingTabBar(selection: $selection) {
                    choseStartTab = true
                    searchRequest += 1
                    withAnimation(Theme.Motion.stateChange) { selection = .search }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.vertical, Theme.Spacing.gutterSM)
        .frame(maxWidth: .infinity)
        .zIndex(1)
    }

    @ViewBuilder
    private func tabLayer<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let active = selection == tab
        content()
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .zIndex(active ? 1 : 0)
    }
}

/// Puts the keyboard away, used by the tap-anywhere dismissal on pages with text fields.
@MainActor
func dismissKeyboard() {
    UIApplication.shared.sendAction(
        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

extension View {
    /// Closes the keyboard when a tap lands outside a text field. A sheet can be hosted in its
    /// own window, so every text-entry surface installs this; each window shares one recognizer.
    func dismissesKeyboardOnTap() -> some View {
        background(KeyboardDismissalLayer().frame(width: 0, height: 0))
    }
}

/// Closes the keyboard when a tap lands outside a text field, including on buttons. A tap
/// gesture on a SwiftUI container never fires over a ScrollView or a button, so this installs a
/// window-wide tap recognizer that runs alongside the touched control instead of swallowing it.
struct KeyboardDismissalLayer: UIViewRepresentable {
    func makeUIView(context: Context) -> HostView { HostView() }
    func updateUIView(_ uiView: HostView, context: Context) {}

    final class KeyboardDismissTap: UITapGestureRecognizer {}

    final class HostView: UIView, UIGestureRecognizerDelegate {
        private var keyBoardDismisser: KeyboardDismissTap?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else {
                if let keyBoardDismisser { keyBoardDismisser.view?.removeGestureRecognizer(keyBoardDismisser) }
                keyBoardDismisser = nil
                return
            }
            guard keyBoardDismisser == nil else { return }
            // The root page already covers the main window; only a new presentation window needs one.
            guard !(window.gestureRecognizers ?? []).contains(where: { $0 is KeyboardDismissTap }) else { return }
            let tap = KeyboardDismissTap(target: self, action: #selector(dismissKeyboardAction))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            keyBoardDismisser = tap
        }

        @objc private func dismissKeyboardAction() { dismissKeyboard() }

        /// Taps inside a field (or a field's own controls) must focus it, not close it.
        /// Taps while a UIAlertController is presented must reach the alert's own buttons
        /// without resigning first responder first (otherwise saving a text-field alert takes two taps).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if Self.hasPresentedAlert(in: touch.window ?? window) {
                return false
            }
            var responder: UIResponder? = touch.view
            while let current = responder {
                if current is UITextField
                    || current is UITextView
                    || current is UISearchBar
                    || current is UIAlertController
                {
                    return false
                }
                responder = current.next
            }
            return true
        }

        private static func hasPresentedAlert(in window: UIWindow?) -> Bool {
            var controller = window?.rootViewController
            while let current = controller {
                if current is UIAlertController { return true }
                controller = current.presentedViewController
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool { true }
    }
}
