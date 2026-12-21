import SwiftUI
import MeloRoamCore

/// Folders whose songs MeloRoam plays in place, such as a music folder in iCloud Drive.
struct MusicFoldersView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @State private var unlinking: LinkedFolder?

    var body: some View {
        List {
            Section {
                ForEach(store.linkedFolders) { folder in row(folder) }
                Button("Link Folder…", systemImage: "folder.badge.plus") {
                    store.requestLinkFolder()
                }
                .disabled(store.libraryBusy)
            } footer: {
                Text(
                    "Songs in a linked folder play from where they are, so nothing is copied into MeloRoam. New, moved and deleted files are picked up when you open MeloRoam. For iCloud Drive, choose Keep Downloaded on the folder in Files so songs play offline. MeloRoam never changes or deletes files in a linked folder."
                )
            }
            .listRowBackground(theme.surface)
            if let quotaWarning = store.backgroundQuotaWarning, !store.pro.isPro {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(theme.accent)
                        Text(quotaWarning)
                            .font(.subheadline)
                            .foregroundStyle(theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Pro") {
                            store.pro.presentPaywall(.songLimit) {
                                Task { await store.rescanLinkedFolders(minimumInterval: 0) }
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                    }
                }
                .listRowBackground(theme.surface)
            }
            if store.importing || store.refreshingLibrary {
                Section { LibraryProgressRow() }.listRowBackground(theme.surface)
            }
        }
        .scrollIndicators(.never)
        .navigationTitle("Music Folders").navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .confirmationDialog(
            "Unlink “\(unlinking?.name ?? "")”?",
            isPresented: Binding(get: { unlinking != nil }, set: { if !$0 { unlinking = nil } }),
            titleVisibility: .visible, presenting: unlinking
        ) { folder in
            Button("Unlink Folder", role: .destructive) { store.unlinkFolder(folder.id) }
        } message: { _ in
            Text("Its songs are removed from MeloRoam and from your playlists. The files stay in the folder.")
        }
    }

    private func row(_ folder: LinkedFolder) -> some View {
        let available = store.isFolderAvailable(folder.id)
        let count = store.songCount(inFolder: folder.id)
        return Menu {
            if available {
                Button("Rescan", systemImage: "arrow.clockwise") { store.rescanFolder(folder.id) }
            } else {
                Button("Reconnect…", systemImage: "link") {
                    store.requestLinkFolder(reconnecting: folder.id)
                }
            }
            if !folder.hidden.isEmpty {
                Button(
                    folder.hidden.count == 1
                        ? L("Show 1 Removed Song")
                        : L("Show \(folder.hidden.count) Removed Songs"),
                    systemImage: "eye"
                ) {
                    Task { await store.showHiddenSongs(inFolder: folder.id) }
                }
            }
            Button("Unlink", systemImage: "folder.badge.minus", role: .destructive) { unlinking = folder }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: available ? "folder.fill" : "exclamationmark.triangle.fill")
                    .font(.title2).foregroundStyle(available ? theme.accent : .orange).frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(folder.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    Text(detail(folder, count: count, available: available))
                        .font(.caption).foregroundStyle(theme.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "ellipsis").foregroundStyle(theme.secondary)
            }
            .contentShape(Rectangle())
        }
        .disabled(store.libraryBusy)
        .accessibilityHint("Folder actions")
    }

    private func detail(_ folder: LinkedFolder, count: Int, available: Bool) -> String {
        guard available else { return L("Can’t be opened. Tap to reconnect it.") }
        var parts = [countedSongs(count)]
        if let scanned = folder.lastScan {
            let formatted = scanned.formatted(.relative(presentation: .named))
            parts.append(L("scanned \(formatted)"))
        }
        return parts.joined(separator: " · ")
    }
}
