import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum MusicImportMode: String, Identifiable {
    /// `files` copies songs into MeloRoam; `link` opens a folder in place, so its songs play from where they are;
    /// `folder` copies a folder's songs into MeloRoam and indexes its directory tree.
    case files, link, folder
    var id: Self { self }
}

/// Import copies so playback does not depend on access to the provider's original URL.
struct MusicFilePicker: UIViewControllerRepresentable {
    let mode: MusicImportMode
    let onSelection: ([URL]) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        switch mode {
        case .link, .folder:
            // Opened in place (not as a copy) for lasting, recursive access to the folder.
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        case .files:
            // Reuse the system document picker (covering On My iPhone and iCloud Drive).
            // Some providers expose audio (especially FLAC) as generic data, so include `.data`
            // alongside `.audio` and validate actual audio playability with AVFoundation during import.
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio, .data], asCopy: true)
            picker.shouldShowFileExtensions = true
        }
        picker.allowsMultipleSelection = mode == .files
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var parent: MusicFilePicker
        init(parent: MusicFilePicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onSelection(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

extension View {
    /// Presents the import picker for `AppStore.importMode`.
    func musicImporter() -> some View {
        modifier(MusicImporter())
    }
}

private struct MusicImporter: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        @Bindable var store = store
        content.sheet(item: $store.importMode) { mode in
            MusicFilePicker(mode: mode) { urls in
                let playlistID = store.importPlaylistID
                store.importPlaylistID = nil
                store.importMode = nil
                Task {
                    switch mode {
                    case .files: await store.importPickedFiles(urls, playlistID: playlistID)
                    case .link: if let url = urls.first { await store.linkFolder(url) }
                    case .folder: if let url = urls.first { await store.importFolder(url, playlistID: playlistID) }
                    }
                }
            } onCancel: {
                store.importMode = nil
                store.reconnectingFolderID = nil
                store.importPlaylistID = nil
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let remaining = store.remainingFreeSlots {
                    Text(L("\(countedSongs(remaining)) remaining in your free library."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
        }
    }
}
