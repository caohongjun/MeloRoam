import MeloRoamCore
import PhotosUI
import SwiftUI

enum BatchScope {
    case pending([String]?)
    case folder(FolderDestination)
    case album(String)

    var title: String {
        switch self {
        case .pending: L("Needs Organizing")
        case .folder: L("Batch Edit Tags")
        case .album: L("Set Album Artwork")
        }
    }
}

struct OrganizationLink: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    var importedIDs: [String]?

    var body: some View {
        let pending = store.pendingOrganization
        let count = importedIDs.map { pending.intersection($0).count } ?? pending.count
        if importedIDs == nil || count > 0 {
            NavigationLink {
                BatchEditorView(scope: .pending(importedIDs))
            } label: {
                HStack {
                    Label(L("Needs Organizing"), systemImage: "tag")
                    Spacer()
                    Text("\(count)").monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(Theme.Typography.titleMd)
                .foregroundStyle(theme.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("batch.pending")
        }
    }
}

struct BatchEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    let scope: BatchScope

    private enum Filter { case all, artist, title }
    private struct Input: Equatable {
        let action: BatchAction
        let filter: Filter
        let revision: Int
    }

    @State private var report: String?
    @State private var order = FilenameOrder.artistFirst
    @State private var filter = Filter.all
    @State private var tags = FolderTags()
    @State private var year = ""
    @State private var overwriteCustom = false
    @State private var photo: PhotosPickerItem?
    @State private var cover: (data: Data, preview: UIImage)?
    @State private var loadingImage = false
    @State private var imageError = false
    @State private var ready: Input?
    @State private var applicable: [TrackProposal] = []
    @State private var review: [TrackProposal] = []
    @State private var selected: Set<String> = []
    @State private var editing: LocalTrack?
    @State private var correcting: TrackProposal?
    @State private var corrections: [String: TrackProposal] = [:]

    private var action: BatchAction {
        switch scope {
        case .pending: return .filenames(order)
        case .folder:
            var value = tags
            value.year = Int(year)
            return .tags(value)
        case .album: return .artwork(overwriteCustom: overwriteCustom)
        }
    }

    private var input: Input { Input(action: action, filter: filter, revision: store.libraryRevision) }
    private var validYear: Bool { year.isEmpty || (1...9999).contains(Int(year) ?? 0) }
    private var locked: Bool { action.requiresPro && !store.pro.isPro }
    private var canSave: Bool {
        if case .album = scope, cover == nil || loadingImage { return false }
        return ready == input && validYear && !selected.isEmpty && !store.libraryBusy
    }

    var body: some View {
        List {
            Section {
                options
            } footer: {
                Text("MeloRoam keeps your edits when you refresh metadata. The audio file isn’t modified.")
            }
            .listRowBackground(theme.surfaceContainer)
            if ready != input {
                ProgressView().listRowBackground(Color.clear)
            } else if applicable.isEmpty && review.isEmpty {
                ContentUnavailableView("No songs in this list", systemImage: "checkmark.circle")
                    .listRowBackground(Color.clear)
            } else {
                if !applicable.isEmpty {
                    Section {
                        selection
                        ForEach(applicable) { proposal in
                            preview(proposal)
                        }
                    } header: {
                        Text("Preview")
                    }
                    .listRowBackground(theme.surfaceContainer)
                }
                if !review.isEmpty {
                    Section {
                        ForEach(review) { proposal in preview(proposal) }
                    } header: {
                        Text(action.requiresPro ? L("Unchanged") : L("Needs Review"))
                    }
                    .listRowBackground(theme.surfaceContainer)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .tint(theme.accent)
        .navigationTitle(scope.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.savingBatch {
                    ProgressView()
                } else if locked {
                    Button("Unlock Pro") { store.pro.presentPaywall(.batchEditing) }
                } else {
                    BatchSaveButton(count: selected.count, undo: false, message: $report) {
                        .apply(applicable.filter { selected.contains($0.id) }, artwork: cover?.data)
                    }
                    .disabled(!canSave)
                }
            }
        }
        .pageBackground()
        .task(id: input) { await rebuild(input) }
        .task(id: photo) { if let photo { await load(photo) } }
        .sheet(item: $editing) { TrackEditView(track: $0) }
        .sheet(item: $correcting) { proposal in
            ProposalCorrection(proposal: proposal) { revised in
                if let index = applicable.firstIndex(where: { $0.id == revised.id }),
                    ready == input, applicable[index].action == revised.action
                {
                    corrections[revised.id] = revised
                    applicable[index] = revised
                    selected.insert(revised.id)
                }
            }
        }
        .interactiveDismissDisabled(store.savingBatch)
        .batchReport($report)
    }

    @ViewBuilder private var options: some View {
        switch scope {
        case .pending:
            Picker("Filter", selection: $filter) {
                Text("All").tag(Filter.all)
                Text("Missing Artist").tag(Filter.artist)
                Text("Missing Title").tag(Filter.title)
            }.pickerStyle(.segmented)
            Picker("Filename Order", selection: $order) {
                Text("Artist - Title").tag(FilenameOrder.artistFirst)
                Text("Title - Artist").tag(FilenameOrder.titleFirst)
            }
        case .folder(let destination):
            Label(store.folderName(destination), systemImage: "folder")
            Text("Includes subfolders. Leave a field blank to keep it unchanged.")
                .font(.footnote).foregroundStyle(theme.onSurfaceVariant)
            tagInput("Artist", text: $tags.artist, overwrite: $tags.overwriteArtist)
            tagInput("Album", text: $tags.album, overwrite: $tags.overwriteAlbum)
            tagInput("Year", text: $year, overwrite: $tags.overwriteYear)
                .keyboardType(.numberPad)
                .onChange(of: year) { _, value in year = String(value.filter(\.isNumber).prefix(4)) }
            if !validYear { Text("Enter a valid year.").foregroundStyle(.red) }
        case .album(let id):
            if let album = store.album(id) { Text(album.name).font(.headline) }
            let cover = self.cover, loadingImage = self.loadingImage
            PhotosPicker(selection: $photo, matching: .images, photoLibrary: .shared()) {
                HStack {
                    if let cover {
                        Image(uiImage: cover.preview).resizable().scaledToFit().frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md))
                    }
                    Label("Choose Artwork", systemImage: "photo")
                    if loadingImage { ProgressView() }
                }
            }
            if imageError { Text("Couldn’t load the selected image.").foregroundStyle(.red) }
            Toggle("Replace custom artwork", isOn: $overwriteCustom)
        }
        if store.lastBatch != nil { UndoBatchButton(report: $report) }
    }

    private func tagInput(_ label: LocalizedStringKey, text: Binding<String>, overwrite: Binding<Bool>) -> some View {
        VStack(alignment: .leading) {
            TextField(label, text: text)
            if !text.wrappedValue.isEmpty {
                Toggle("Overwrite existing values", isOn: overwrite).font(.footnote)
                    .accessibilityHint(Text(label))
            }
        }
        .onChange(of: text.wrappedValue) { _, value in
            if value.isEmpty { overwrite.wrappedValue = false }
        }
    }

    private var selection: some View {
        let all = selected.count == applicable.count
        return Button {
            selected = all ? [] : Set(applicable.map(\.id))
        } label: {
            HStack {
                Text(all ? L("Deselect All") : L("Select All"))
                Spacer()
                Text(verbatim: "\(selected.count) / \(applicable.count)").monospacedDigit()
            }
        }
    }

    private func preview(_ proposal: TrackProposal) -> some View {
        let checked = selected.contains(proposal.id)
        return HStack(alignment: .top, spacing: 12) {
            if proposal.issue == nil {
                Button {
                    if checked { selected.remove(proposal.id) } else { selected.insert(proposal.id) }
                } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(checked ? theme.accent : theme.onSurfaceVariant)
                        .frame(minWidth: 36, minHeight: 44)
                }.accessibilityLabel(proposal.track.song.title)
                    .accessibilityAddTraits(checked ? .isSelected : [])
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(proposal.track.originalFilename ?? proposal.track.song.title)
                    .font(.headline).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
                if case .album = scope {
                    HStack {
                        ArtworkView(id: proposal.track.song.coverArt, size: 96, cornerRadius: 6)
                            .frame(width: 44, height: 44)
                        if let cover, proposal.issue == nil {
                            Image(systemName: "arrow.right")
                            Image(uiImage: cover.preview).resizable().scaledToFill().frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                } else {
                    differences(proposal)
                }
                switch proposal.issue {
                case .conflict: Text("Existing tags don’t match the filename.")
                case .ambiguous: Text("No clear filename match.")
                case .customArtwork: Text("Custom artwork")
                case .unchanged: Text("Unchanged")
                case nil: EmptyView()
                }
                if case .pending = scope {
                    Button("Edit Tags") {
                        if proposal.issue == nil { correcting = proposal } else { editing = store.track(proposal.id) }
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(theme.onSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    @ViewBuilder private func differences(_ proposal: TrackProposal) -> some View {
        let old = proposal.current, new = proposal.proposed
        difference(L("Artist"), old.artist, new.artist)
        if case .pending = scope {
            difference(L("Title"), old.title, new.title)
        } else {
            difference(L("Album"), old.album, new.album)
            difference(L("Year"), old.year.map(String.init) ?? "", new.year.map(String.init) ?? "")
        }
    }

    private func difference(_ label: String, _ before: String, _ after: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.caption)
            VStack(alignment: .leading) {
                Text(before.isEmpty ? "—" : before)
                if before != after {
                    Label(after, systemImage: "arrow.right").foregroundStyle(theme.accent)
                }
            }
        }
    }

    private func rebuild(_ key: Input) async {
        guard key != ready else { return }
        if case .folder = scope {
            try? await Task.sleep(for: .milliseconds(180))
        }
        await store.waitForCatalogUpdate()
        guard !Task.isCancelled, key == input else { return }
        let ids: [String]
        switch scope {
        case .pending(let imported):
            let pending = store.pendingOrganization
            ids = (imported ?? store.songs.map(\.id)).filter(pending.contains)
        case .folder(let destination): ids = store.folderSubtreeSongs(destination).map(\.id)
        case .album(let id): ids = store.album(id)?.songs.map(\.id) ?? []
        }
        let tracks = ids.compactMap { store.track($0) }
        let drafts = corrections
        let proposals = await Task.detached(priority: .userInitiated) {
            tracks.compactMap { track -> TrackProposal? in
                if key.filter == .artist && !track.missingArtist { return nil }
                if key.filter == .title && !track.missingTitle { return nil }
                if let draft = drafts[track.id], draft.action == key.action, draft.matches(track) { return draft }
                return TrackProposal(track, action: key.action)
            }
        }.value
        guard !Task.isCancelled, key == input else { return }
        applicable = proposals.filter { $0.issue == nil }
        review = proposals.filter { $0.issue != nil }
        if case .album = scope, ready?.action != key.action {
            selected = Set(applicable.map(\.id))
        } else if ready?.filter != key.filter || ready?.action != key.action {
            selected.removeAll()
        } else {
            selected.formIntersection(applicable.map(\.id))
        }
        ready = key
    }

    private func load(_ item: PhotosPickerItem) async {
        loadingImage = true
        imageError = false
        cover = nil
        let bytes = try? await item.loadTransferable(type: Data.self)
        let value = await Task.detached(priority: .userInitiated) {
            bytes.flatMap { TrackEditView.prepareArtwork(from: $0, maxPixelSize: 1200) }
        }.value
        guard !Task.isCancelled else { return }
        cover = value
        imageError = value == nil
        loadingImage = false
        photo = nil
    }
}

private struct ProposalCorrection: View {
    @Environment(\.dismiss) private var dismiss
    let proposal: TrackProposal
    let save: (TrackProposal) -> Void
    @State private var artist: String?
    @State private var title: String?

    var body: some View {
        let revision = proposal.revised(artist: artist, title: title)
        NavigationStack {
            Form {
                Text(proposal.track.originalFilename ?? proposal.track.song.title)
                if proposal.proposed.artist != proposal.current.artist {
                    TextField(
                        "Artist", text: Binding(get: { artist ?? proposal.proposed.artist }, set: { artist = $0 }))
                }
                if proposal.proposed.title != proposal.current.title {
                    TextField("Title", text: Binding(get: { title ?? proposal.proposed.title }, set: { title = $0 }))
                }
            }
            .navigationTitle("Edit Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save(revision); dismiss()
                    }.disabled(revision.issue != nil)
                }
            }
        }
    }
}

extension View {
    func batchReport(_ report: Binding<String?>) -> some View {
        alert(
            "MeloRoam",
            isPresented: Binding(
                get: { report.wrappedValue != nil },
                set: { if !$0 { report.wrappedValue = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(report.wrappedValue ?? "")
        }
    }
}

struct UndoBatchButton: View {
    @Binding var report: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        if let batch = store.lastBatch {
            BatchSaveButton(count: batch.count, undo: true, message: $report) { .undo(batch.id) }
                .disabled(store.libraryBusy)
        }
    }
}

private struct BatchSaveButton: View {
    @Environment(AppStore.self) private var store
    let count: Int
    let undo: Bool
    @Binding var message: String?
    let operation: () -> BatchOperation
    @State private var pending: BatchOperation?

    var body: some View {
        let title = undo ? L("Undo Last Batch") : L("Apply")
        Button(title, systemImage: undo ? "arrow.uturn.backward" : "checkmark") {
            pending = operation()
        }
        .accessibilityIdentifier(undo ? "batch.undo" : "batch.apply")
        .confirmationDialog(
            title, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible, presenting: pending
        ) { value in
            Button(title) { Task { await save(value) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            let note = undo ? L("Later edits will be kept.") : L("This replaces the previous batch undo.")
            Text(countedSongs(count) + (undo || store.lastBatch != nil ? "\n" + note : ""))
        }
    }

    private func save(_ value: BatchOperation) async {
        let total = count
        do {
            let result = try await store.performBatch(value)
            var lines = [L("Updated \(result.changed) · Skipped \(result.skipped) · Failed \(0)")]
            if result.skipped > 0 { lines.append(L("Some songs changed or were removed.")) }
            if result.protectedFields > 0 { lines.append(L("Kept \(result.protectedFields) later edits.")) }
            message = lines.joined(separator: "\n")
        } catch {
            let reason: String
            switch error {
            case BatchError.requiresPro: reason = L("Edit folder tags and set album artwork with Pro.")
            case BatchError.missingArtwork: reason = L("Couldn’t load the selected image.")
            case BatchError.stale: reason = L("The library changed. Review the songs and try again.")
            default: reason = error.localizedDescription
            }
            message = L("Updated \(0) · Skipped \(0) · Failed \(total)") + "\n" + reason
        }
    }
}
