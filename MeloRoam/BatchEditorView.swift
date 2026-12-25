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
    var compact = false

    var body: some View {
        let pending = store.pendingOrganization
        let count = importedIDs.map { pending.intersection($0).count } ?? pending.count
        if importedIDs == nil || count > 0 {
            NavigationLink {
                BatchEditorView(scope: .pending(importedIDs))
            } label: {
                Group {
                    if compact {
                        HStack(spacing: 6) {
                            Image(systemName: "tag")
                            Text("\(count)").monospacedDigit()
                        }
                        .font(Theme.Typography.labelLg)
                        .padding(.horizontal, Theme.Spacing.gutterMD)
                        .padding(.vertical, 6)
                        .background(theme.accent.opacity(0.12), in: Capsule())
                    } else {
                        HStack {
                            Label(L("Needs Organizing"), systemImage: "tag")
                            Spacer()
                            Text("\(count)").monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .font(Theme.Typography.titleMd)
                    }
                }
                .foregroundStyle(theme.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Needs Organizing (\(count))"))
            .accessibilityIdentifier(compact ? "library.pending" : "batch.pending")
        }
    }
}

struct BatchEditorView: View {
    let scope: BatchScope

    var body: some View {
        if case .pending(let importedIDs) = scope {
            PendingOrganizationView(importedIDs: importedIDs)
        } else {
            LegacyBatchEditor(scope: scope)
        }
    }
}

private struct LegacyBatchEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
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
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Spacing.pageMargin)
                .padding(.top, 8)
                .padding(.bottom, 8)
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
        }
        .tint(theme.accent)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .dismissesKeyboardOnTap()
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

    private var header: some View {
        HStack(spacing: 0) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }
            Spacer(minLength: 8)
            Text(scope.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if store.lastBatch != nil {
                    UndoBatchButton(report: $report, iconOnly: true)
                }
                if store.savingBatch {
                    ProgressView()
                        .tint(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(theme.accent))
                } else if locked {
                    Button(L("Unlock Pro")) { store.pro.presentPaywall(.batchEditing) }
                        .font(Theme.Typography.labelLg)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(Capsule().fill(theme.accent))
                        .buttonStyle(.plain)
                } else {
                    BatchSaveButton(count: selected.count, undo: false, iconOnly: true, message: $report) {
                        .apply(applicable.filter { selected.contains($0.id) }, artwork: cover?.data)
                    }
                    .disabled(!canSave)
                }
            }
        }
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
            .scrollDismissesKeyboard(.interactively)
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
        .dismissesKeyboardOnTap()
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
    var iconOnly = false

    var body: some View {
        if let batch = store.lastBatch {
            BatchSaveButton(count: batch.count, undo: true, iconOnly: iconOnly, message: $report) { .undo(batch.id) }
                .disabled(store.libraryBusy)
        }
    }
}

private struct BatchSaveButton: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let count: Int
    let undo: Bool
    var iconOnly = false
    @Binding var message: String?
    let operation: () -> BatchOperation
    @State private var pending: BatchOperation?

    var body: some View {
        let title = undo ? L("Undo Last Batch") : L("Apply")
        Button {
            pending = operation()
        } label: {
            if iconOnly {
                iconLabel
            } else {
                Label(title, systemImage: undo ? "arrow.uturn.backward" : "checkmark")
            }
        }
        .accessibilityLabel(Text(title))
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

    @ViewBuilder private var iconLabel: some View {
        if undo {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.onSurface)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceContainer))
                .overlay(Circle().strokeBorder(theme.outlineVariant, lineWidth: 1))
                .contentShape(.circle)
        } else {
            Image(systemName: "checkmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.white : theme.onSurfaceVariant.opacity(0.55))
                .frame(width: 44, height: 44)
                .background(Circle().fill(isEnabled ? theme.accent : theme.surfaceContainerHigh))
                .overlay {
                    if !isEnabled {
                        Circle().strokeBorder(theme.outlineVariant, lineWidth: 1)
                    }
                }
                .contentShape(.circle)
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

private struct PendingOrganizationView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let importedIDs: [String]?

    private enum Filter: Hashable, Sendable { case all, artist, title }
    private struct Draft: Equatable, Sendable {
        var artist: String
        var title: String
    }
    private struct Counts: Equatable {
        var total = 0
        var missingArtist = 0
        var missingTitle = 0
    }
    private struct LoadKey: Equatable, Sendable {
        let imported: [String]?
        let filter: Filter
        let order: FilenameOrder
        let revision: Int
    }
    private struct Row: Identifiable, Sendable {
        let base: TrackProposal
        var artist: String
        var title: String
        var id: String { base.id }
        var proposal: TrackProposal { base.applying(artist: artist, title: title) }
    }
    private enum Dialog: Identifiable {
        case apply(proposals: [TrackProposal], overwrites: Int)
        case adoptAll(overwrites: Int)
        var id: String {
            switch self {
            case .apply: "apply"
            case .adoptAll: "adoptAll"
            }
        }
    }

    @State private var filter = Filter.all
    @State private var order = FilenameOrder.artistFirst
    @State private var rows: [Row] = []
    @State private var selected: Set<String> = []
    @State private var drafts: [String: Draft] = [:]
    @State private var counts = Counts()
    @State private var loadedKey: LoadKey?
    @State private var report: String?
    @State private var dialog: Dialog?
    @State private var editing: LocalTrack?
    @State private var savingRowID: String?

    private var input: LoadKey {
        LoadKey(imported: importedIDs, filter: filter, order: order, revision: store.libraryRevision)
    }
    private var isReady: Bool { loadedKey == input }
    private var applicableIDs: Set<String> {
        Set(rows.filter { $0.proposal.issue == nil }.map(\.id))
    }
    private var applicableCount: Int { applicableIDs.count }
    private var selectedApplicableCount: Int { selected.intersection(applicableIDs).count }
    private var hasAdoptableSuggestions: Bool {
        rows.contains { $0.base.suggestion != nil && $0.proposal.issue != nil }
    }
    private var canApply: Bool {
        isReady && selectedApplicableCount > 0 && !store.libraryBusy
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                optionsCard
                    .padding(.top, 12)
                noteRow
                    .padding(.top, 12)
                    .padding(.horizontal, 4)
                content
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .pageBackground()
        .dismissesKeyboardOnTap()
        .task(id: input) { await rebuild(input) }
        .sheet(item: $editing) { TrackEditView(track: $0) }
        .batchReport($report)
        .confirmationDialog(
            dialogTitle,
            isPresented: Binding(
                get: { dialog != nil },
                set: { if !$0 { dialog = nil } }),
            titleVisibility: .visible,
            presenting: dialog
        ) { value in
            switch value {
            case .apply(let proposals, _):
                Button(L("Apply")) {
                    dialog = nil
                    Task { await apply(proposals) }
                }
            case .adoptAll(_):
                Button(L("Adopt All Suggestions")) {
                    dialog = nil
                    adoptAllSuggestions()
                }
            }
            Button(L("Cancel"), role: .cancel) { dialog = nil }
        } message: { value in
            switch value {
            case .apply(let proposals, let overwrites):
                let fill = proposals.count - overwrites
                Text(
                    String(
                        format: L("Fill missing fields: %lld · Overwrite existing tags: %lld"), fill, overwrites))
            case .adoptAll(let overwrites):
                Text(String(format: L("This will overwrite existing tags on %lld songs."), overwrites))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            CarbonIconButton(
                systemName: "chevron.left",
                accessibilityLabel: "Back",
                size: 44,
                foreground: theme.onSurface
            ) {
                dismiss()
            }
            Spacer(minLength: 8)
            Text(L("Needs Organizing"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if store.lastBatch != nil {
                    UndoBatchButton(report: $report, iconOnly: true)
                }
                Button {
                    prepareApply()
                } label: {
                    Group {
                        if store.savingBatch {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(
                                    canApply ? Color.white : theme.onSurfaceVariant.opacity(0.55))
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(canApply ? theme.accent : theme.surfaceContainerHigh))
                    .overlay {
                        if !canApply {
                            Circle().strokeBorder(theme.outlineVariant, lineWidth: 1)
                        }
                    }
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(!canApply)
                .accessibilityLabel(Text(verbatim: "\(L("Apply")) (\(selectedApplicableCount))"))
                .accessibilityIdentifier("batch.apply")
            }
        }
    }

    private var optionsCard: some View {
        VStack(spacing: 0) {
            Picker("Filter", selection: $filter) {
                Text(verbatim: "\(L("All")) (\(counts.total))").tag(Filter.all)
                Text(verbatim: "\(L("Missing Artist")) (\(counts.missingArtist))").tag(Filter.artist)
                Text(verbatim: "\(L("Missing Title")) (\(counts.missingTitle))").tag(Filter.title)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()
                .overlay(theme.outlineVariant)
                .padding(.horizontal, 16)

            Menu {
                Button {
                    order = .artistFirst
                } label: {
                    if order == .artistFirst {
                        Label(L("Artist - Title"), systemImage: "checkmark")
                    } else {
                        Text(L("Artist - Title"))
                    }
                }
                Button {
                    order = .titleFirst
                } label: {
                    if order == .titleFirst {
                        Label(L("Title - Artist"), systemImage: "checkmark")
                    } else {
                        Text(L("Title - Artist"))
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.onSurface)
                    Text(L("Filename Order"))
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.onSurface)
                    Spacer(minLength: 8)
                    Text(order == .artistFirst ? L("Artist - Title") : L("Title - Artist"))
                        .font(Theme.Typography.titleMd)
                        .foregroundStyle(theme.accent)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)

            if hasAdoptableSuggestions {
                Divider()
                    .overlay(theme.outlineVariant)
                    .padding(.horizontal, 16)
                Button {
                    prepareAdoptAll()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "wand.and.stars").font(.system(size: 13, weight: .medium))
                        Text(L("Adopt All Suggestions")).font(Theme.Typography.bodyMd)
                        Spacer()
                    }
                    .foregroundStyle(theme.accent)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.surfaceContainer)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        )
    }

    private var noteRow: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 12, weight: .medium))
                .padding(.top, 1)
            Text("MeloRoam keeps your edits when you refresh metadata. The audio file isn’t modified.")
                .font(Theme.Typography.labelMd)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(theme.onSurfaceVariant)
    }

    @ViewBuilder private var content: some View {
        if !isReady {
            ProgressView()
                .tint(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 56)
        } else if rows.isEmpty {
            ContentUnavailableView("No songs in this list", systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity)
                .padding(.top, 32)
        } else {
            // Group by the original proposal so editing a row never moves it to another ForEach
            // section and drops keyboard focus.
            let previewRows = rows.filter { $0.base.issue == nil }
            let reviewRows = rows.filter { $0.base.issue != nil }
            if !previewRows.isEmpty {
                sectionHeader(title: L("Preview"), count: previewRows.count, showsSelectAll: true)
                    .padding(.top, 18)
                VStack(spacing: 12) {
                    ForEach(previewRows) { row in card(row) }
                }
            }
            if !reviewRows.isEmpty {
                let canDeselectReview = previewRows.isEmpty && applicableCount > 0
                sectionHeader(
                    title: L("Needs Review"), count: reviewRows.count, showsSelectAll: canDeselectReview
                )
                .padding(.top, 18)
                VStack(spacing: 12) {
                    ForEach(reviewRows) { row in card(row) }
                }
            }
        }
    }

    private func sectionHeader(title: String, count: Int, showsSelectAll: Bool) -> some View {
        let all = applicableCount > 0 && selectedApplicableCount == applicableCount
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(title) (\(count))")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.onSurface)
            Spacer(minLength: 8)
            if showsSelectAll {
                Button(all ? L("Deselect All") : L("Select All")) {
                    if all {
                        selected.subtract(applicableIDs)
                    } else {
                        selected.formUnion(applicableIDs)
                    }
                }
                .font(Theme.Typography.labelMd)
                .foregroundStyle(theme.accent)
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 10)
    }

    private func card(_ row: Row) -> some View {
        let unresolvedConflict =
            row.base.issue == .conflict && row.base.suggestion != nil && row.proposal.issue != nil
        return VStack(alignment: .leading, spacing: 8) {
            Text(row.base.track.originalFilename ?? row.base.track.song.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            // Two 36pt fields plus their 8pt gap equal the 80pt cover, so the cover bottom
            // stays on the title field's bottom edge however many lines the filename wraps to.
            HStack(alignment: .top, spacing: 12) {
                ArtworkView(id: row.base.track.song.coverArt, size: 160, cornerRadius: Theme.Radius.md)
                    .frame(width: 80, height: 80)

                VStack(spacing: 8) {
                    fieldRow(row, icon: "person", label: L("Artist"), artist: true, conflict: unresolvedConflict)
                    fieldRow(row, icon: "music.note", label: L("Title"), artist: false, conflict: unresolvedConflict)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .bottom, spacing: 8) {
                Button {
                    openEditor(row.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "tag").font(.system(size: 11, weight: .medium))
                        Text(L("Edit Tags"))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(theme.onSurface)
                    .frame(width: 80, height: 30)
                    .background(Capsule().fill(theme.surfaceContainerHigh))
                    .overlay(Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Group {
                    if let warning = warningText(row) {
                        HStack(alignment: .bottom, spacing: 6) {
                            Image(systemName: "exclamationmark.circle")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(theme.onSurfaceVariant)
                            Text(warning)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.onSurfaceVariant)
                                .fixedSize(horizontal: false, vertical: true)
                            if unresolvedConflict {
                                Button(L("Adopt")) { adopt(row.id) }
                                    .font(Theme.Typography.labelLg)
                                    .foregroundStyle(theme.accent)
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 4)
                            }
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                saveRowButton(row)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.surfaceContainer)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        )
    }

    private func fieldRow(
        _ row: Row, icon: String, label: String, artist: Bool, conflict: Bool
    ) -> some View {
        let textColor = conflict ? theme.accent : theme.onSurface
        return HStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.onSurfaceVariant)
                .frame(width: 16, alignment: .leading)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(theme.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: 36, alignment: .leading)
                .padding(.leading, 12)
            HStack(spacing: 6) {
                TextField(label, text: fieldBinding(row, artist: artist))
                    .font(Theme.Typography.bodyMd)
                    .foregroundStyle(textColor)
                    .textFieldStyle(.plain)
                    .tint(theme.accent)
                    .autocorrectionDisabled()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(conflict ? theme.accent.opacity(0.75) : theme.onSurfaceVariant)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.surfaceContainerLow)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        conflict ? theme.accent.opacity(0.45) : theme.outline.opacity(0.35), lineWidth: 1)
            )
            .padding(.leading, 8)
        }
        .frame(height: 36)
    }

    private func canSaveRow(_ row: Row) -> Bool {
        isReady && !store.libraryBusy && savingRowID == nil
            && (drafts[row.id] != nil || row.base.issue == nil) && row.proposal.issue == nil
    }

    private func saveRowButton(_ row: Row) -> some View {
        let enabled = canSaveRow(row)
        let saving = savingRowID == row.id
        return Button {
            Task { await saveRow(row.proposal) }
        } label: {
            Group {
                if saving {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                } else {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(enabled ? Color.white : theme.onSurfaceVariant.opacity(0.5))
                }
            }
            .frame(width: 30, height: 30)
            .background(Circle().fill(enabled || saving ? theme.accent : theme.surfaceContainerHigh))
            .overlay {
                if !enabled && !saving {
                    Circle().strokeBorder(theme.outlineVariant, lineWidth: 1)
                }
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(L("Save")))
        .accessibilityIdentifier("batch.saveRow")
    }

    private func warningText(_ row: Row) -> String? {
        let proposal = row.proposal
        if proposal.overwritesExisting { return L("Will overwrite existing tags") }
        if case .conflict = row.base.issue, proposal.issue != nil {
            return L("Existing tags don’t match the filename.")
        }
        if case .ambiguous = row.base.issue, proposal.issue != nil {
            return L("No clear filename match.")
        }
        return nil
    }

    /// Unresolved conflicts preview the filename guess in place until the user adopts or edits it.
    private func displayedValue(_ row: Row, artist: Bool) -> String {
        if row.base.issue == .conflict, let suggestion = row.base.suggestion, row.proposal.issue != nil {
            return artist ? suggestion.artist : suggestion.title
        }
        return artist ? row.artist : row.title
    }

    private func fieldBinding(_ row: Row, artist: Bool) -> Binding<String> {
        Binding(
            get: {
                guard let current = rows.first(where: { $0.id == row.id }) else { return "" }
                return displayedValue(current, artist: artist)
            },
            set: { updateField(row.id, artist: artist, value: $0) }
        )
    }

    private func updateField(_ id: String, artist: Bool, value: String) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let base = rows[index].base
        if base.issue == .conflict, let suggestion = base.suggestion, rows[index].proposal.issue != nil {
            if artist {
                rows[index].artist = value
                rows[index].title = suggestion.title
            } else {
                rows[index].artist = suggestion.artist
                rows[index].title = value
            }
        } else if artist {
            rows[index].artist = value
        } else {
            rows[index].title = value
        }
        drafts[id] = Draft(artist: rows[index].artist, title: rows[index].title)
        if rows[index].proposal.issue == nil {
            selected.insert(id)
        } else {
            selected.remove(id)
        }
    }

    private func adopt(_ id: String) {
        guard let index = rows.firstIndex(where: { $0.id == id }),
            let suggestion = rows[index].base.suggestion
        else { return }
        rows[index].artist = suggestion.artist
        rows[index].title = suggestion.title
        drafts[id] = Draft(artist: suggestion.artist, title: suggestion.title)
        if rows[index].proposal.issue == nil {
            selected.insert(id)
        } else {
            selected.remove(id)
        }
    }

    private func adoptAllSuggestions() {
        for index in rows.indices {
            guard let suggestion = rows[index].base.suggestion,
                rows[index].proposal.issue != nil
            else { continue }
            rows[index].artist = suggestion.artist
            rows[index].title = suggestion.title
            drafts[rows[index].id] = Draft(artist: suggestion.artist, title: suggestion.title)
            if rows[index].proposal.issue == nil {
                selected.insert(rows[index].id)
            } else {
                selected.remove(rows[index].id)
            }
        }
    }

    private func openEditor(_ id: String) {
        drafts[id] = nil
        selected.remove(id)
        if let index = rows.firstIndex(where: { $0.id == id }) {
            let base = rows[index].base
            rows[index].artist = base.issue == nil ? base.proposed.artist : base.current.artist
            rows[index].title = base.issue == nil ? base.proposed.title : base.current.title
        }
        editing = store.track(id)
    }

    private var dialogTitle: String {
        switch dialog {
        case .apply(let proposals, _):
            String(format: L("Apply changes to %lld songs?"), proposals.count)
        case .adoptAll(_):
            L("Adopt all suggestions?")
        case nil:
            ""
        }
    }

    private func prepareApply() {
        let proposals = rows.filter { selected.contains($0.id) && $0.proposal.issue == nil }
            .map(\.proposal)
        guard !proposals.isEmpty else { return }
        dialog = .apply(proposals: proposals, overwrites: proposals.filter { $0.overwritesExisting }.count)
    }

    private func prepareAdoptAll() {
        var overwrites = 0
        for row in rows {
            guard let suggestion = row.base.suggestion, row.proposal.issue != nil else { continue }
            let proposal = row.base.applying(artist: suggestion.artist, title: suggestion.title)
            if proposal.issue == nil && proposal.overwritesExisting { overwrites += 1 }
        }
        dialog = .adoptAll(overwrites: overwrites)
    }

    private func apply(_ proposals: [TrackProposal]) async {
        await runBatch(proposals, notifySuccess: true)
    }

    private func saveRow(_ proposal: TrackProposal) async {
        guard !store.libraryBusy, savingRowID == nil else { return }
        savingRowID = proposal.id
        defer { savingRowID = nil }
        await runBatch([proposal], notifySuccess: false)
    }

    private func runBatch(_ proposals: [TrackProposal], notifySuccess: Bool) async {
        guard !proposals.isEmpty else { return }
        let total = proposals.count
        do {
            let result = try await store.performBatch(.apply(proposals))
            var lines = [L("Updated \(result.changed) · Skipped \(result.skipped) · Failed \(0)")]
            if result.skipped > 0 { lines.append(L("Some songs changed or were removed.")) }
            if result.protectedFields > 0 { lines.append(L("Kept \(result.protectedFields) later edits.")) }
            if notifySuccess || result.changed == 0 || result.skipped > 0 || result.protectedFields > 0 {
                report = lines.joined(separator: "\n")
            }
            for proposal in proposals {
                drafts[proposal.id] = nil
                selected.remove(proposal.id)
            }
        } catch {
            let reason: String
            switch error {
            case BatchError.requiresPro: reason = L("Edit folder tags and set album artwork with Pro.")
            case BatchError.missingArtwork: reason = L("Couldn’t load the selected image.")
            case BatchError.stale: reason = L("The library changed. Review the songs and try again.")
            default: reason = error.localizedDescription
            }
            report = L("Updated \(0) · Skipped \(0) · Failed \(total)") + "\n" + reason
        }
    }

    private func rebuild(_ key: LoadKey) async {
        guard key != loadedKey else { return }
        await store.waitForCatalogUpdate()
        guard !Task.isCancelled else { return }
        let pending = store.pendingOrganization
        let allIDs = (importedIDs ?? store.songs.map(\.id)).filter(pending.contains)
        let allTracks = allIDs.compactMap { store.track($0) }
        let newCounts = Counts(
            total: allTracks.count,
            missingArtist: allTracks.filter(\.missingArtist).count,
            missingTitle: allTracks.filter(\.missingTitle).count)
        let filtered = allTracks.filter { track in
            switch key.filter {
            case .all: return true
            case .artist: return track.missingArtist
            case .title: return track.missingTitle
            }
        }
        let sameOrder = loadedKey?.order == key.order
        let effectiveDrafts = sameOrder ? drafts : [:]
        let action = BatchAction.filenames(key.order)
        let built = await Task.detached(priority: .userInitiated) {
            filtered.map { track -> Row in
                let base = TrackProposal(track, action: action)
                if let draft = effectiveDrafts[track.id] {
                    return Row(base: base, artist: draft.artist, title: draft.title)
                }
                if base.issue == nil {
                    return Row(base: base, artist: base.proposed.artist, title: base.proposed.title)
                }
                return Row(base: base, artist: base.current.artist, title: base.current.title)
            }
        }.value
        guard !Task.isCancelled, key == input else { return }
        let oldIDs = Set(rows.map(\.id))
        rows = built
        counts = newCounts
        let live = Set(allIDs)
        drafts = effectiveDrafts.filter { live.contains($0.key) }
        let applicable = Set(built.filter { $0.proposal.issue == nil }.map(\.id))
        if !sameOrder {
            selected = applicable
        } else {
            selected.formIntersection(applicable)
            selected.formUnion(applicable.subtracting(oldIDs))
        }
        loadedKey = key
    }
}
