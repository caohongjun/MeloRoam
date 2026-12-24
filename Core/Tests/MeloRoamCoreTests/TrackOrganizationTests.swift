import XCTest
@testable import MeloRoamCore

final class TrackOrganizationTests: XCTestCase {
    func testFilenameOrderAndAmbiguity() throws {
        let order = FilenameOrder.artistFirst
        let parsed = try XCTUnwrap(order.parse("AC-DC - Live.mp3"))
        XCTAssertEqual(parsed.artist, "AC-DC")
        XCTAssertEqual(parsed.title, "Live")
        let reverse = try XCTUnwrap(FilenameOrder.titleFirst.parse("  夢.一 (Live Remix)  -  가수  .flac"))
        XCTAssertEqual(reverse.artist, "가수")
        XCTAssertEqual(reverse.title, "夢.一 (Live Remix)")
        for name in [nil, "", "A-B.mp3", "A - B - C.mp3", "A - - B.mp3", " - B.mp3", "A - .mp3"] {
            XCTAssertNil(order.parse(name))
        }
    }

    func testOnlyMissingFieldsAndOnlyOriginalName() {
        var track = LocalTrack(filename: "X - Y.mp3", title: "Legacy", artist: nil, album: nil, metadata: .init())
        XCTAssertTrue(track.needsOrganization)
        let action = BatchAction.filenames(.artistFirst)
        XCTAssertEqual(TrackProposal(track, action: action).issue, .ambiguous)
        track = LocalTrack(
            filename: "x", title: "Song", artist: "Other", album: nil,
            metadata: .init(tags: ["ARTIST": ["Other"]]), originalFilename: "Band - Song.mp3")
        XCTAssertEqual(TrackProposal(track, action: action).issue, .conflict)
        let cleared = track.editing(.init(title: "", artist: ""))
        XCTAssertFalse(cleared.needsOrganization)
        let tagged = LocalTrack(
            filename: "x", title: "Song", artist: nil, album: nil, albumArtist: "Band",
            metadata: .init(tags: ["TITLE": ["Song"], "ALBUMARTIST": ["Band"]]))
        XCTAssertFalse(tagged.needsOrganization)
    }
}

extension TrackOrganizationTests {
    private func song(
        _ id: Int, name: String = "庄心妍 - 再见只是陌生人.mp3",
        tags: [String: [String]] = [:], cover: String? = nil
    ) -> LocalTrack {
        let metadata = TrackMetadata(tags: tags)
        return LocalTrack(
            id: String(id), filename: "\(id).mp3",
            title: metadata.title ?? (name as NSString).deletingPathExtension,
            artist: metadata.artist, album: metadata.album, artworkFilename: cover, metadata: metadata,
            originalFilename: name)
    }

    func testHundredSongsAndRestart() throws {
        let missing = (0..<60).map { song($0) }
        let tagged = (60..<80).map { song($0, tags: ["TITLE": ["Song"], "ARTIST": ["Band"]]) }
        let ambiguous = (80..<90).map { song($0, name: "A - B - C.mp3") }
        let protected = (90..<100).map {
            song($0, tags: ["TITLE": ["Song"], "ARTIST": ["Band"]]).editing(.init(title: "", artist: "Manual"))
        }
        let originals = missing + tagged + ambiguous + protected
        var index = LocalLibraryIndex(tracks: originals)
        let catalog = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        XCTAssertEqual(catalog.pendingOrganization.count, 70)
        var queue = PlaybackQueue()
        queue.replace(catalog.songs, startingAt: 27, source: .allSongs)
        let previews = originals.map { TrackProposal($0, action: .filenames(.artistFirst)) }
        let selected = previews.filter { $0.issue == nil }
        XCTAssertEqual(selected.count, 60)
        XCTAssertNil(index.lastBatch)
        let result = try index.applyBatch(selected, cover: nil)
        XCTAssertEqual(result.changed, 60)
        XCTAssertEqual(index.tracks.filter { $0.needsOrganization }.count, 10)
        let updated = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        XCTAssertEqual(updated.search("庄心妍").song?.count, 60)
        XCTAssertEqual(updated.artists.first { $0.name == "庄心妍" }?.album?.first?.songs.count, 60)
        queue.refreshMetadata(updated.songs)
        XCTAssertEqual(queue.songs.map(\.id), catalog.songs.map(\.id))
        XCTAssertEqual(queue.index, 27)
        XCTAssertEqual(index.tracks.dropFirst(60).map(\.fields), originals.dropFirst(60).map(\.fields))
        index = try JSONDecoder().decode(LocalLibraryIndex.self, from: JSONEncoder().encode(index))
        let undo = try index.undoBatch(XCTUnwrap(index.lastBatch?.id), artwork: .temporaryDirectory)
        XCTAssertEqual(undo.changed, 60)
        XCTAssertEqual(index.tracks.map(\.fields), originals.map(\.fields))
        XCTAssertEqual(index.tracks.map(\.edits), originals.map(\.edits))
        XCTAssertNil(index.lastBatch)
    }

    func testDeliberateClearAndReturnToSameValueStayProtected() throws {
        let original = song(1)
        var index = LocalLibraryIndex(tracks: [original])
        _ = try index.applyBatch([TrackProposal(original, action: .filenames(.artistFirst))], cover: nil)
        let organized = index.tracks[0]
        var fields = organized.fields
        fields.artist = ""
        let cleared = organized.editing(fields)
        XCTAssertFalse(cleared.needsOrganization)
        XCTAssertEqual(cleared.edits?.artist, "")
        XCTAssertNil(cleared.editing(cleared.tagFields, restoringTags: true).edits)
        index.replace(cleared)
        index.replace(cleared.editing(organized.fields))
        let result = try index.undoBatch(XCTUnwrap(index.lastBatch?.id), artwork: .temporaryDirectory)
        XCTAssertEqual(result.protectedFields, 1)
        XCTAssertEqual(index.tracks[0].fields.artist, organized.fields.artist)
        XCTAssertEqual(index.tracks[0].fields.title, original.fields.title)
    }

    func testAlbumArtworkPrefersSharedCoverAndProtectsSingleOverrides() throws {
        let first = song(1, cover: "single.artwork")
        let custom = first.editing(first.fields, customArtwork: true)
        var index = LocalLibraryIndex(tracks: [custom, song(2)])
        let action = BatchAction.artwork(overwriteCustom: false)
        let result = try index.applyBatch(
            index.tracks.map { TrackProposal($0, action: action) },
            cover: "batch-test.artwork")
        XCTAssertEqual(result.changed, 1)
        XCTAssertEqual(index.albums.first?.coverArt, "2")
        XCTAssertEqual(index.tracks[0].artworkFilename, first.artworkFilename)
        XCTAssertNil(TrackProposal(index.tracks[1], action: action).issue)
    }

    func testRemovedStaleAndLaterEdits() throws {
        let tracks = (1...3).map { song($0) }
        let previews = tracks.map { TrackProposal($0, action: .filenames(.artistFirst)) }
        var index = LocalLibraryIndex(tracks: tracks)
        index.remove("1")
        index.replace(tracks[1].editing(.init(title: "Manual")))
        var selected = previews
        selected[2] = previews[2].revised(artist: "Corrected", title: nil)
        let result = try index.applyBatch(selected, cover: nil)
        XCTAssertEqual(result.changed, 1)
        XCTAssertEqual(result.skipped, 2)
        let track = try XCTUnwrap(index.tracks.last)
        XCTAssertEqual(track.song.artist, "Corrected")
        var fields = track.fields
        fields.title = "Later"
        fields.year = 2025
        index.replace(track.editing(fields))
        let undo = try index.undoBatch(XCTUnwrap(index.lastBatch?.id), artwork: .temporaryDirectory)
        XCTAssertEqual(undo.protectedFields, 1)
        XCTAssertEqual(index.tracks.last?.fields, .init(title: "Later", year: 2025))
    }

    func testTagPolicyAndRefresh() throws {
        let track = song(1, tags: ["ARTIST": ["Band"], "DATE": ["1999"]])
        var tags = FolderTags()
        tags.album = " New "
        tags.artist = "Other"
        tags.year = 2026
        let preview = TrackProposal(track, action: .tags(tags))
        XCTAssertEqual(preview.proposed.album, "New")
        XCTAssertEqual(preview.proposed.year, 1999)
        XCTAssertEqual(preview.proposed.artist, "Band")
        tags.overwriteYear = true
        let chosen = TrackProposal(track, action: .tags(tags))
        XCTAssertEqual(chosen.proposed.year, 2026)
        var index = LocalLibraryIndex(tracks: [track])
        _ = try index.applyBatch([chosen], cover: nil)
        let refreshed = LocalTrack(
            id: track.id, filename: track.filename, title: "From refresh", artist: "Band",
            album: "Embedded", added: track.added,
            metadata: .init(tags: ["TITLE": ["From refresh"], "ARTIST": ["Band"], "ALBUM": ["Embedded"]]),
            originalFilename: track.originalFilename, edits: index.tracks[0].edits)
        index.replace(refreshed)
        XCTAssertEqual(refreshed.fields.album, "New")
        _ = try index.undoBatch(XCTUnwrap(index.lastBatch?.id), artwork: .temporaryDirectory)
        XCTAssertEqual(index.tracks[0].song.album, "Embedded")
        XCTAssertNil(index.tracks[0].year)
    }
}

extension TrackOrganizationTests {
    func testArtworkTransactionProAndCleanup() throws {
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let manifest = dir.appendingPathComponent("Library.json")
        let old = dir.appendingPathComponent("1.artwork")
        try Data([1]).write(to: old)
        let first = song(1, cover: old.lastPathComponent)
        let custom = first.editing(first.fields, customArtwork: true)
        let index = LocalLibraryIndex(tracks: [custom, song(2), song(3)])
        try JSONEncoder().encode(index).write(to: manifest)
        let defaults = index.tracks.map { TrackProposal($0, action: .artwork(overwriteCustom: false)) }
        XCTAssertEqual(defaults.first?.issue, .customArtwork)
        let all = index.tracks.map { TrackProposal($0, action: .artwork(overwriteCustom: true)) }
        let operation = BatchOperation.apply(all, artwork: Data([2]))
        func prepare(_ status: ProEntitlementStatus) throws -> PreparedBatch {
            try PreparedBatch(operation, index: index, manifest: manifest, artwork: dir, status: status)
        }
        for status: ProEntitlementStatus in [.checking, .unknown, .free] {
            XCTAssertThrowsError(try prepare(status))
        }
        XCTAssertThrowsError(try prepare(.pro).commit(isCurrent: false, status: .pro))
        XCTAssertThrowsError(try prepare(.pro).commit(isCurrent: true, status: .free))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
        let changes = try prepare(.pro)
        try changes.commit(isCurrent: true, status: .pro)
        var reloaded = try JSONDecoder().decode(LocalLibraryIndex.self, from: Data(contentsOf: manifest))
        let shared = try XCTUnwrap(reloaded.tracks[0].artworkFilename)
        XCTAssertEqual(Set(reloaded.tracks.compactMap(\.artworkFilename)), [shared])
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(shared)), Data([2]))
        reloaded.remove("2")
        reloaded.cleanBatchFiles(manifest: manifest, artwork: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(shared).path))
        let batch = try XCTUnwrap(reloaded.lastBatch)
        let undo = try PreparedBatch(.undo(batch.id), index: reloaded, manifest: manifest, artwork: dir, status: .free)
        try undo.commit(isCurrent: true, status: .free)
        XCTAssertEqual(undo.result.skipped, 1)
        XCTAssertEqual(undo.index.tracks.first?.artworkFilename, first.artworkFilename)
        XCTAssertEqual(undo.index.tracks.first?.edits?.customArtwork, true)
        XCTAssertNil(undo.index.tracks.last?.artworkFilename)
        XCTAssertEqual(try Data(contentsOf: old), Data([1]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(shared).path))
    }

    func testFailedSaveLeavesPreviousManifestAndCover() throws {
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let track = song(1)
        let index = LocalLibraryIndex(tracks: [track])
        let plan = TrackProposal(track, action: .artwork(overwriteCustom: true))
        let prepared = try PreparedBatch(
            .apply([plan], artwork: Data([2])), index: index,
            manifest: dir, artwork: dir, status: .pro)
        XCTAssertThrowsError(try prepared.commit(isCurrent: true, status: .pro))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
        let tags = TrackProposal(track, action: .tags(.init()))
        XCTAssertThrowsError(
            try PreparedBatch(.apply([tags]), index: index, manifest: dir, artwork: dir, status: .free))
    }
}

extension TrackOrganizationTests {
    func testOnlyLatestSuccessfulBatchReplacesUndoAndLegacyTracksRoundTrip() throws {
        let track = LocalTrack(
            id: "old", filename: "internal.mp3", title: "A - B", artist: nil,
            album: nil, originalFilename: "A - B.mp3")
        var index = LocalLibraryIndex(tracks: [track])
        let first = TrackProposal(track, action: .filenames(.artistFirst))
        _ = try index.applyBatch([first], cover: nil)
        let firstID = try XCTUnwrap(index.lastBatch?.id)
        XCTAssertEqual(index.tracks[0].song.artist, "A")
        XCTAssertEqual(index.tracks[0].song.title, "B")
        XCTAssertEqual(try index.applyBatch([first], cover: nil).changed, 0)
        XCTAssertEqual(index.lastBatch?.id, firstID)
        var tags = FolderTags()
        tags.album = "Record"
        _ = try index.applyBatch([TrackProposal(index.tracks[0], action: .tags(tags))], cover: nil)
        XCTAssertThrowsError(try index.undoBatch(firstID, artwork: .temporaryDirectory))
        index = try JSONDecoder().decode(LocalLibraryIndex.self, from: JSONEncoder().encode(index))
        _ = try index.undoBatch(XCTUnwrap(index.lastBatch?.id), artwork: .temporaryDirectory)
        XCTAssertEqual(index.tracks[0].fields, TrackFields(title: "B", artist: "A"))
        XCTAssertNil(index.lastBatch)
    }

    func testProtectedArtistDoesNotPreventFillingTitle() throws {
        let track = song(1, tags: ["ARTIST": ["庄心妍"]])
        let preview = TrackProposal(track, action: .filenames(.artistFirst))
        XCTAssertNil(preview.issue)
        XCTAssertEqual(preview.proposed.title, "再见只是陌生人")
        XCTAssertEqual(preview.revised(artist: "Override", title: "Live").proposed.artist, "庄心妍")
        let cleared = track.editing(.init(title: track.fields.title, artist: ""))
        var index = LocalLibraryIndex(tracks: [cleared])
        let result = try index.applyBatch([TrackProposal(cleared, action: .filenames(.artistFirst))], cover: nil)
        XCTAssertEqual(result.changed, 1)
        XCTAssertEqual(index.tracks[0].edits?.artist, "")
        XCTAssertFalse(index.tracks[0].needsOrganization)
    }

    func testMissingTitleConfirmsFilenameStemWhenArtistIsKnown() throws {
        let track = song(1, name: "有何不可.mp3", tags: ["ARTIST": ["许嵩"]])
        XCTAssertTrue(track.missingTitle)
        XCTAssertFalse(track.missingArtist)
        let preview = TrackProposal(track, action: .filenames(.artistFirst))
        XCTAssertNil(preview.issue)
        XCTAssertEqual(preview.proposed.title, "有何不可")
        XCTAssertEqual(preview.proposed.artist, "许嵩")
        XCTAssertFalse(preview.overwritesExisting)
        var index = LocalLibraryIndex(tracks: [track])
        let result = try index.applyBatch([preview], cover: nil)
        XCTAssertEqual(result.changed, 1)
        XCTAssertEqual(index.tracks[0].edits?.title, "有何不可")
        XCTAssertFalse(index.tracks[0].needsOrganization)
        XCTAssertEqual(index.tracks[0].fields.title, "有何不可")
        let undo = try index.undoBatch(XCTUnwrap(index.lastBatch?.id), artwork: .temporaryDirectory)
        XCTAssertEqual(undo.changed, 1)
        XCTAssertTrue(index.tracks[0].missingTitle)
        XCTAssertNil(index.tracks[0].edits)

        // Without an artist, an unsplittable filename still needs manual input.
        XCTAssertEqual(
            TrackProposal(song(2, name: "有何不可.mp3"), action: .filenames(.artistFirst)).issue, .ambiguous)
        // Without an original filename there is no stem to confirm.
        let untracked = LocalTrack(
            filename: "a.mp3", title: "Song", artist: "许嵩", album: nil,
            metadata: .init(tags: ["ARTIST": ["许嵩"]]))
        XCTAssertEqual(TrackProposal(untracked, action: .filenames(.artistFirst)).issue, .ambiguous)
    }

    func testConflictAdoptionAndManualValuesOverwriteExistingTags() {
        let conflict = song(1, name: "Band - Song.mp3", tags: ["TITLE": ["Band - Song"]])
        let preview = TrackProposal(conflict, action: .filenames(.artistFirst))
        XCTAssertEqual(preview.suggestion, FilenameSuggestion(artist: "Band", title: "Song"))
        XCTAssertNotNil(preview.issue)
        XCTAssertFalse(preview.overwritesExisting)
        let unchanged = preview.applying(artist: preview.current.artist, title: preview.current.title)
        XCTAssertNotNil(unchanged.issue)
        let adopted = preview.applying(artist: "Band", title: "Song")
        XCTAssertNil(adopted.issue)
        XCTAssertEqual(adopted.proposed.artist, "Band")
        XCTAssertEqual(adopted.proposed.title, "Song")
        XCTAssertTrue(adopted.overwritesExisting)
        let manual = preview.applying(artist: "Band", title: preview.current.title)
        XCTAssertNil(manual.issue)
        XCTAssertFalse(manual.overwritesExisting)

        let missing = song(2, name: "NoSeparator.mp3", tags: [:])
        let ambiguous = TrackProposal(missing, action: .filenames(.artistFirst))
        XCTAssertNil(ambiguous.suggestion)
        XCTAssertNotNil(ambiguous.issue)
        let typed = ambiguous.applying(artist: "A", title: "T")
        XCTAssertNil(typed.issue)
        XCTAssertFalse(typed.overwritesExisting)
        XCTAssertNotNil(ambiguous.applying(artist: "", title: "").issue)

        let safe = TrackProposal(
            song(3, name: "Band - Right.mp3", tags: ["TITLE": ["Right"]]), action: .filenames(.artistFirst))
        XCTAssertNil(safe.issue)
        XCTAssertFalse(safe.overwritesExisting)
        let edited = safe.applying(artist: "Band", title: "Changed")
        XCTAssertNil(edited.issue)
        XCTAssertTrue(edited.overwritesExisting)
    }
}
