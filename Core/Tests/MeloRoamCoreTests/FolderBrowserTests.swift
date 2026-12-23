import XCTest
@testable import MeloRoamCore

final class FolderBrowserTests: XCTestCase {
    private func track(_ id: String, _ title: String, folderID: String? = nil, path: String? = nil) -> LocalTrack {
        LocalTrack(
            id: id, filename: path ?? "\(id).flac", title: title, artist: nil, album: nil, folderID: folderID)
    }

    private func placement(_ source: String, _ root: String, _ path: String) -> FolderPlacement {
        FolderPlacement(sourceID: source, rootName: root, relativePath: path)
    }

    func testPlacementBuildsTreeWithoutDuplicatesAndKeepsSameNamedSourcesApart() {
        var index = LocalLibraryIndex(tracks: [track("a", "A"), track("b", "B"), track("c", "C")])
        let first = placement("import:/A/Music", "Music", "Rock/Live/a.flac")
        XCTAssertTrue(index.place(trackID: "a", in: first))
        XCTAssertFalse(index.place(trackID: "a", in: first))
        XCTAssertTrue(index.place(trackID: "b", in: placement("import:/A/Music", "Music", "b.flac")))
        XCTAssertTrue(index.place(trackID: "c", in: placement("import:/A/Music", "Music", "Rock/Live/c.flac")))
        XCTAssertEqual(index.libraryFolders.filter { $0.parentID == nil }.count, 1)
        XCTAssertEqual(index.rootLibraryFolders.first?.name, "Music")

        // Another source with the same folder name gets its own root, not a merged one.
        XCTAssertTrue(index.place(trackID: "c", in: placement("import:/B/Music", "Music", "Jazz/c.flac")))
        XCTAssertEqual(index.rootLibraryFolders.count, 2)
        XCTAssertTrue(index.rootLibraryFolders.allSatisfy { $0.name == "Music" })
        XCTAssertEqual(Set(index.rootLibraryFolders.map(\.id)).count, 2)
        let rootA = index.rootLibraryFolders.first { $0.sourceID == "import:/A/Music" }!.id
        let rootB = index.rootLibraryFolders.first { $0.sourceID == "import:/B/Music" }!.id
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: rootA), 3)
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: rootB), 1)
        XCTAssertEqual(index.orderedTracks(inSubtree: rootB).map(\.id), ["c"])
    }

    func testOrderedTracksAreFoldersFirstByNameThenSongsByTitleWithUniqueIDs() {
        let tracks = [
            track("rootSong", "Zebra"), track("alpha", "Alpha"), track("beta", "Beta"),
            track("gamma", "Gamma"), track("delta", "Delta"),
        ]
        var index = LocalLibraryIndex(tracks: tracks)
        let source = "import:/Music"
        index.place(trackID: "rootSong", in: placement(source, "Music", "Zebra.flac"))
        index.place(trackID: "beta", in: placement(source, "Music", "Singles/Beta.flac"))
        index.place(trackID: "gamma", in: placement(source, "Music", "Singles/Gamma.flac"))
        index.place(trackID: "alpha", in: placement(source, "Music", "Album/Alpha.flac"))
        index.place(trackID: "delta", in: placement(source, "Music", "Album/Delta.flac"))
        // Same song placed in three directories counts once and follows its first occurrence.
        index.place(trackID: "beta", in: placement(source, "Music", "Album/Beta.flac"))
        index.place(trackID: "beta", in: placement(source, "Music", "Beta.flac"))

        let root = index.rootLibraryFolders[0].id
        XCTAssertEqual(index.orderedTracks(inSubtree: root).map(\.id), ["alpha", "beta", "delta", "gamma", "rootSong"])
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: root), 5)
        let album = index.childLibraryFolders(of: root).first { $0.name == "Album" }!
        XCTAssertEqual(index.directTracks(in: album.id).map(\.id), ["alpha", "beta", "delta"])
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: album.id), 3)
    }

    func testFolderCatalogMatchesRecursiveOrderAndCountsOnlyExistingUniqueSongs() throws {
        var index = LocalLibraryIndex(tracks: [track("b", "B"), track("a", "A"), track("z", "Z"), track("u", "U")])
        for (id, path) in [("b", "b.flac"), ("a", "Left/a.flac"), ("a", "Right/a.flac"),
                           ("z", "Left/Sub/z.flac"), ("missing", "Right/gone.flac")] {
            index.place(trackID: id, in: placement("source", "Music", path))
        }
        index.folderMemberships.append(index.folderMemberships[0])
        let folders = LibraryCatalog(index: index, songOrder: .artist, reversed: true).folders
        XCTAssertEqual(folders.roots, index.rootLibraryFolders)
        for folder in index.libraryFolders {
            XCTAssertEqual(folders.children(of: folder.id), index.childLibraryFolders(of: folder.id))
            XCTAssertEqual(folders.count(in: folder.id), index.uniqueTrackCount(inSubtree: folder.id))
            XCTAssertEqual(folders.directSongs(in: folder.id), index.directTracks(in: folder.id).map(\.song))
            XCTAssertEqual(folders.subtreeSongs(in: folder.id), index.orderedTracks(inSubtree: folder.id).map(\.song))
        }
        XCTAssertEqual(folders.directSongs(in: LibraryFolder.unsortedID).map(\.id), ["u"])
        XCTAssertNil(folders.playbackSongs(for: .directFolder("missing")))
    }

    func testFolderQueueRetainsScopeAfterRestoreAndRefresh() throws {
        var index = LocalLibraryIndex(tracks: [track("a", "A"), track("b", "B"), track("c", "C")])
        index.place(trackID: "a", in: placement("source", "Music", "a.flac"))
        index.place(trackID: "b", in: placement("source", "Music", "Sub/b.flac"))
        let root = try XCTUnwrap(index.rootLibraryFolders.first?.id)
        let initial = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        index.place(trackID: "c", in: placement("source", "Music", "c.flac"))
        let updated = LibraryCatalog(index: index, songOrder: .title, reversed: false)
        for source in [PlaybackSource.directFolder(root), .folder(root)] {
            var queue = PlaybackQueue()
            queue.replace(try XCTUnwrap(initial.folders.playbackSongs(for: source)), source: source)
            let data = try JSONEncoder().encode(queue.snapshot)
            let saved = try JSONDecoder().decode(PlaybackQueue.Snapshot.self, from: data)
            var restored = try XCTUnwrap(saved.resolve(in: updated.songsByID))
            let restoredSource = try XCTUnwrap(restored.source)
            XCTAssertEqual(restoredSource, source)
            restored.sync(with: try XCTUnwrap(updated.folders.playbackSongs(for: restoredSource)))
            XCTAssertEqual(restored.songs.map(\.id), source == .directFolder(root) ? ["a", "c"] : ["b", "a", "c"])
        }
    }

    func testRemovingSongsCleansMembershipsAndPrunesEmptyFolders() {
        var index = LocalLibraryIndex(tracks: [track("d", "D"), track("k", "K")])
        let source = "import:/Music"
        index.place(trackID: "d", in: placement(source, "Music", "Empty Branch/Live/D.flac"))
        index.place(trackID: "k", in: placement(source, "Music", "Keep/K.flac"))
        let root = index.rootLibraryFolders[0].id
        let branch = index.childLibraryFolders(of: root).first { $0.name == "Empty Branch" }!
        let live = index.childLibraryFolders(of: branch.id).first { $0.name == "Live" }!
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: root), 2)

        index.remove("d")
        XCTAssertTrue(index.directTracks(in: live.id).isEmpty)
        XCTAssertTrue(index.libraryFolders.allSatisfy { $0.name != "Empty Branch" && $0.name != "Live" })
        XCTAssertEqual(index.rootLibraryFolders.map(\.name), ["Music"])
        XCTAssertEqual(index.orderedTracks(inSubtree: root).map(\.id), ["k"])
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: root), 1)
        XCTAssertTrue(index.unsortedTracks.isEmpty)

        index.remove("k")
        XCTAssertTrue(index.libraryFolders.isEmpty)
        XCTAssertTrue(index.folderMemberships.isEmpty)
    }

    func testUnsortedContainsOnlySongsWithoutAnyDirectoryAssociation() {
        let index = LocalLibraryIndex(
            tracks: [track("a", "Alpha"), track("b", "Beta"), track("c", "Gamma")],
            libraryFolders: [LibraryFolder(id: "root", name: "Music", sourceID: "import:/Music")],
            folderMemberships: [
                FolderMembership(folderID: "root", trackID: "c"), FolderMembership(folderID: "root", trackID: "a"),
            ])
        XCTAssertTrue(index.hasUnsortedTracks)
        XCTAssertEqual(index.unsortedTracks.map(\.id), ["b"])
        XCTAssertEqual(index.directTracks(in: "root").map(\.id), ["a", "c"])
    }

    func testLinkedFolderSongsMigrateFromTheirOriginalRelativePaths() throws {
        let linked = LinkedFolder(id: "f", name: "iCloud Music", bookmark: Data())
        var index = LocalLibraryIndex(
            tracks: [
                track("linked", "Song", folderID: "f", path: "Rock/Live/song.flac"),
                track("own", "Unsorted Song"),
            ],
            folders: [linked])
        XCTAssertTrue(index.migrateLinkedFolderAssociations())
        XCTAssertFalse(index.migrateLinkedFolderAssociations())
        XCTAssertEqual(index.rootLibraryFolders.map(\.name), ["iCloud Music"])
        let root = index.rootLibraryFolders[0]
        let rock = index.childLibraryFolders(of: root.id).first { $0.name == "Rock" }!
        let live = index.childLibraryFolders(of: rock.id).first { $0.name == "Live" }!
        XCTAssertEqual(index.directTracks(in: live.id).map(\.id), ["linked"])
        XCTAssertEqual(index.unsortedTracks.map(\.id), ["own"])

        // Moving or renaming the file updates its directory without adding a duplicate.
        let moved = placement(LibraryFolder.linkedSourceID("f"), "iCloud Music", "Jazz/renamed.flac")
        let source = LibraryFolder.linkedSourceID("f")
        XCTAssertTrue(index.moveTrackAssociation(trackID: "linked", sourceID: source, to: moved))
        XCTAssertTrue(index.libraryFolders.allSatisfy { $0.name != "Rock" && $0.name != "Live" })
        let jazz = index.childLibraryFolders(of: root.id).first { $0.name == "Jazz" }!
        XCTAssertEqual(index.directTracks(in: jazz.id).map(\.id), ["linked"])

        // Hiding/removing the linked song clears its folder, while the root is removed on unlink.
        index.hide("linked")
        XCTAssertTrue(index.libraryFolders.isEmpty)
        XCTAssertEqual(index.unsortedTracks.map(\.id), ["own"])
    }

    func testUnlinkingRemovesTheLinkedTreeAndKeepsOtherSources() {
        var index = LocalLibraryIndex(
            tracks: [
                track("a", "A"), track("l", "Linked", folderID: "f", path: "Rock/l.flac"), track("b", "B"),
            ],
            folders: [LinkedFolder(id: "f", name: "Drive", bookmark: Data())])
        index.migrateLinkedFolderAssociations()
        index.place(trackID: "a", in: placement("import:/Import", "Import", "Copy/a.flac"))
        XCTAssertEqual(index.rootLibraryFolders.count, 2)

        let removed = index.removeFolder("f")
        XCTAssertEqual(removed.map(\.id), ["l"])
        XCTAssertEqual(index.rootLibraryFolders.map(\.name), ["Import"])
        XCTAssertTrue(index.folderMemberships.allSatisfy { $0.trackID == "a" })
        XCTAssertEqual(index.orderedTracks(inSubtree: index.rootLibraryFolders[0].id).map(\.id), ["a"])
        XCTAssertEqual(index.unsortedTracks.map(\.id), ["b"])
    }

    func testUnlinkingClearsAssociationsOfRemovedSongsInOtherTrees() {
        var index = LocalLibraryIndex(
            tracks: [track("a", "A", folderID: "f", path: "Rock/a.flac")],
            folders: [LinkedFolder(id: "f", name: "Drive", bookmark: Data())])
        index.migrateLinkedFolderAssociations()
        index.place(trackID: "a", in: placement("import:/Import", "Import", "Copy/a.flac"))
        XCTAssertEqual(index.rootLibraryFolders.count, 2)

        let removed = index.removeFolder("f")
        XCTAssertEqual(removed.map(\.id), ["a"])
        XCTAssertTrue(index.folderMemberships.isEmpty)
        XCTAssertTrue(index.libraryFolders.isEmpty)
        XCTAssertTrue(index.unsortedTracks.isEmpty)
    }

    func testUniqueTrackCountIgnoresMembershipsOfMissingSongs() {
        let index = LocalLibraryIndex(
            tracks: [track("a", "A")],
            libraryFolders: [LibraryFolder(id: "root", name: "Music", sourceID: "import:/Music")],
            folderMemberships: [
                FolderMembership(folderID: "root", trackID: "a"), FolderMembership(folderID: "root", trackID: "gone"),
            ])
        XCTAssertEqual(index.uniqueTrackCount(inSubtree: "root"), 1)
        XCTAssertEqual(index.directTracks(in: "root").map(\.id), ["a"])
    }

    func testFolderIndexRoundTripsAndOldLibrariesLoad() throws {
        var index = LocalLibraryIndex(tracks: [track("a", "A")])
        index.place(trackID: "a", in: placement("import:/Music", "Music", "Rock/a.flac"))
        let restored = try JSONDecoder().decode(LocalLibraryIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(restored.libraryFolders, index.libraryFolders)
        XCTAssertEqual(restored.folderMemberships, index.folderMemberships)
        XCTAssertEqual(restored.rootLibraryFolders.map(\.name), ["Music"])

        let old = #"{"tracks":[{"song":{"id":"a","title":"A"},"filename":"a.mp3","added":0}]}"#
        let legacy = try JSONDecoder().decode(LocalLibraryIndex.self, from: Data(old.utf8))
        XCTAssertTrue(legacy.libraryFolders.isEmpty)
        XCTAssertTrue(legacy.folderMemberships.isEmpty)
        XCTAssertEqual(legacy.unsortedTracks.map(\.id), ["a"])
    }
}
