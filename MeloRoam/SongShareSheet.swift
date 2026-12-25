import MeloRoamCore
import SwiftUI
import UIKit

struct SongShareSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let song: Song

    @State private var card: UIImage?
    @State private var unavailable = false
    @State private var preparing: Task<Void, Never>?
    @State private var shareFile: SongShareFile?
    @State private var failure: String?
    @State private var copied = false

    private var info: SongShareInfo { SongShareInfo(song) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Group {
                        if let card {
                            Image(uiImage: card).resizable()
                        } else {
                            theme.surfaceContainerHigh.overlay { ProgressView() }
                        }
                    }
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .frame(maxWidth: 264)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: [info.title, info.subtitle].joined(separator: " ")))

                    Text("Image only, no audio")
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                    Button {
                        prepare(original: false)
                    } label: {
                        Label("Share Song Card", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                    .foregroundStyle(theme.inverseOnSurface)
                    .disabled(card == nil || preparing != nil)

                    VStack(spacing: 0) {
                        Button(action: copyInfo) {
                            Label(
                                copied ? L("Song info copied") : L("Copy Song Info"),
                                systemImage: copied ? "checkmark" : "doc.on.doc"
                            )
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        Divider()
                        Button {
                            prepare(original: true)
                        } label: {
                            HStack {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Share Original File")
                                        Text(fileDetails).font(.caption).foregroundStyle(theme.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "doc.badge.arrow.up")
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(theme.secondary)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .disabled(unavailable || preparing != nil)
                        .opacity(unavailable ? 0.65 : 1)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.onSurface)
                    .font(.body)
                    .padding(.horizontal, 16)
                    .background(theme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 20))
                    if preparing != nil {
                        HStack {
                            ProgressView()
                            Text("Preparing to share…")
                            Spacer()
                            Button("Cancel") { cancelPreparation() }
                        }
                        .font(.subheadline)
                    } else if unavailable {
                        Button("Retry") { checkFile() }
                    }
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(theme.surfaceContainer)
            .navigationTitle("Share Song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .tint(theme.accent)
        .presentationDragIndicator(.visible)
        .task {
            var cover: UIImage?
            if let id = song.coverArt, let library = store.library {
                cover = await store.artwork.image(id: id, library: library, size: 1200)
            }
            guard !Task.isCancelled else { return }
            let renderer = ImageRenderer(content: SongCard(info: info, cover: cover))
            renderer.scale = 3
            renderer.isOpaque = true
            card = renderer.uiImage
            if card == nil { failure = L("Could not create the song card.") }
        }
        .onAppear { checkFile() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkFile() }
        }
        .onDisappear { cancelPreparation() }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
        .sheet(item: $shareFile) { file in
            SongActivitySheet(file: file) { failed in
                shareFile = nil
                if failed { failure = L("Sharing failed. Please try again.") }
            }
        }
        .alert("Share Song", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private var fileDetails: String {
        guard !unavailable else { return L("File unavailable. Check its location.") }
        var parts = [String]()
        if let suffix = song.suffix, !suffix.isEmpty { parts.append(suffix.uppercased()) }
        if let size = store.track(song.id)?.fingerprint?.size {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        parts.append(L("Includes embedded tags"))
        return parts.joined(separator: " · ")
    }

    private func checkFile() {
        // Preview must not trigger a download from a linked file provider.
        guard let library = store.library, let track = library.track(song.id),
            track.folderID == nil || library.allowsLinkedFolderAccess, let url = library.url(for: track)
        else {
            unavailable = true
            return
        }
        unavailable = !FileManager.default.fileExists(atPath: url.path)
    }

    private func copyInfo() {
        let chinese = store.appLanguage == .simplifiedChinese || store.appLanguage == .traditionalChinese
        UIPasteboard.general.string = info.text(albumLabel: L("Album"), useBookTitles: chinese)
        copied = true
        UIAccessibility.post(notification: .announcement, argument: L("Song info copied"))
    }

    private func cancelPreparation() {
        preparing?.cancel()
        preparing = nil
    }

    private func prepare(original: Bool) {
        guard preparing == nil else { return }
        preparing = Task {
            defer { if !Task.isCancelled { preparing = nil } }
            do {
                let file: SongShareFile
                if original {
                    guard let library = store.library else { throw LocalLibraryError.missing }
                    let source = try library.fileURL(song.id)
                    file = try await SongShareFile.original(
                        source: source, originalFilename: library.track(song.id)?.originalFilename)
                } else {
                    guard let card,
                        let png = await Task.detached(
                            priority: .userInitiated,
                            operation: {
                                card.pngData()
                            }
                        ).value
                    else { throw CocoaError(.fileWriteUnknown) }
                    file = try await SongShareFile.card(png: png, title: song.title)
                }
                try Task.checkCancellation()
                shareFile = file
            } catch {
                guard !Task.isCancelled else { return }
                checkFile()
                failure =
                    original
                    ? L("Could not share the original file. Check access and available storage.")
                    : L("Could not create the song card.")
            }
        }
    }
}

/// Retain the temporary copy through completion, including while an extension is reading it.
private struct SongActivitySheet: UIViewControllerRepresentable {
    let file: SongShareFile
    let completion: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { [file] _, _, _, error in
            withExtendedLifetime(file) { completion(error != nil) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// One fixed-size layout for both the preview and the exported 1080 × 1350 PNG.
private struct SongCard: View {
    let info: SongShareInfo
    let cover: UIImage?
    private let bars = [
        18, 39, 68, 33, 58, 90, 100, 65, 34, 45, 28, 69, 85, 70, 30, 44, 20, 18, 44, 72, 94, 49, 58, 22, 37, 52, 25, 14,
    ]

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let edge = min(geometry.size.width, geometry.size.height)
                Group {
                    if let cover {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        Image("VinylRecordPlaceholder").resizable().scaledToFill()
                    }
                }
                .frame(width: edge, height: edge)
                .clipped()
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            .frame(maxHeight: 306)
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: info.title)
                    .font(.system(size: 26, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                if let duration = info.duration {
                    Text(verbatim: duration).font(.system(size: 12, design: .monospaced)).fixedSize()
                }
            }
            .padding(.top, 12)
            if !info.subtitle.isEmpty {
                Text(verbatim: info.subtitle)
                    .font(.system(size: 14))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(Color(hex: 0x655847))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            Spacer(minLength: 7)
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: 306, y: 0))
            }
            .stroke(Color(hex: 0xBDAE95), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .frame(height: 1)
            HStack(spacing: 6) {
                Image("ShareAppIcon").resizable().frame(width: 23, height: 23)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                Text(verbatim: "MeloRoam").font(.system(size: 12, weight: .bold))
                Spacer()
                HStack(spacing: 2.4) {
                    ForEach(bars.indices, id: \.self) { index in
                        Capsule().fill(Color(hex: 0xD35625)).frame(width: 2.8, height: CGFloat(bars[index]) * 0.21)
                    }
                }
            }
            .frame(height: 41)
        }
        .padding(.horizontal, 27)
        .padding(.top, 27)
        .frame(width: 360, height: 450)
        .foregroundStyle(Color(hex: 0x282117))
        .background(Color(hex: 0xF8F1DF))
        .environment(\.colorScheme, .light)
    }
}
