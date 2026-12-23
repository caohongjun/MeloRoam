import XCTest
@testable import MeloRoamCore

final class ShareImportQueueTests: XCTestCase {
    private var tempRoot: URL!
    private var queueDir: URL!
    private var sourceDir: URL!
    private var queue: ShareImportQueue!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShareImportQueueTests-\(UUID().uuidString)", isDirectory: true)
        queueDir = tempRoot.appendingPathComponent("PendingShareImports", isDirectory: true)
        sourceDir = tempRoot.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        queue = ShareImportQueue(directory: queueDir)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func makeSourceFile(name: String, contents: Data = Data("fake-audio-data".utf8)) throws -> URL {
        let url = sourceDir.appendingPathComponent(name)
        try contents.write(to: url)
        return url
    }

    func testSupportedFormatsAndUTTypeInference() {
        let supported = ["a.opus", "a.OGG", "a.mp3", "b.AAC", "c.m4a", "d.alac", "e.FLAC", "f.wav", "g.aiff", "h.aif"]
        for file in supported {
            XCTAssertTrue(ShareImportFormat.isSupported(filename: file), "\(file) should be supported")
        }

        let unsupported = ["a.ape", "b.mp4", "c.pdf", "d.jpg", "noext", "archive.zip"]
        for file in unsupported {
            XCTAssertFalse(ShareImportFormat.isSupported(filename: file), "\(file) should not be supported")
        }

        XCTAssertEqual(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "public.mp3"), "mp3")
        XCTAssertEqual(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "org.xiph.flac"), "flac")
        XCTAssertEqual(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "public.mpeg-4-audio"), "m4a")
        XCTAssertEqual(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "com.microsoft.waveform-audio"), "wav")
        XCTAssertEqual(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "public.aiff-audio"), "aiff")
        XCTAssertNil(ShareImportFormat.inferredExtension(fromUTTypeIdentifier: "public.pdf"))
    }

    func testStagePendingAndRemoveLifecycle() throws {
        let source = try makeSourceFile(name: "Blue Hour.flac", contents: Data(repeating: 0xAB, count: 4096))
        let outcome = try queue.stageFile(from: source)

        guard case .staged(let item) = outcome else {
            return XCTFail("Expected staged outcome, got \(outcome)")
        }

        XCTAssertEqual(item.originalFilename, "Blue Hour.flac")
        XCTAssertEqual(item.fileSize, 4096)
        XCTAssertTrue(item.stagedFilename.hasSuffix(".flac"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: queue.fileURL(for: item).path))

        let pending = queue.pendingItems()
        XCTAssertEqual(pending, [item])

        queue.removeItem(id: item.id)
        XCTAssertTrue(queue.pendingItems().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: queue.fileURL(for: item).path))
    }

    func testDuplicateFileInPendingQueueIsSkipped() throws {
        let payload = Data("same-audio-bytes-12345".utf8)
        let first = try makeSourceFile(name: "Dreamer.mp3", contents: payload)
        let second = try makeSourceFile(name: "Dreamer Copy.mp3", contents: payload)

        let firstOutcome = try queue.stageFile(from: first)
        guard case .staged = firstOutcome else {
            return XCTFail("Expected first file to stage")
        }

        let secondOutcome = try queue.stageFile(from: second)
        XCTAssertEqual(secondOutcome, .duplicateInQueue(existingFilename: "Dreamer.mp3"))
        XCTAssertEqual(queue.pendingItems().count, 1)
    }

    func testRejectsUnsupportedEmptyAndInsufficientStorage() throws {
        let pdf = try makeSourceFile(name: "Notes.pdf")
        XCTAssertThrowsError(try queue.stageFile(from: pdf)) { error in
            XCTAssertEqual(error as? ShareImportQueueError, .unsupportedFormat("Notes.pdf"))
        }

        let empty = try makeSourceFile(name: "Empty.wav", contents: Data())
        XCTAssertThrowsError(try queue.stageFile(from: empty)) { error in
            XCTAssertEqual(error as? ShareImportQueueError, .emptyFile("Empty.wav"))
        }

        let song = try makeSourceFile(name: "Big.flac", contents: Data(repeating: 0x01, count: 1024))
        XCTAssertThrowsError(try queue.stageFile(from: song, availableCapacityBytes: 1024)) { error in
            XCTAssertEqual(error as? ShareImportQueueError, .insufficientStorage)
        }
    }

    func testCleanupOrphansRemovesInterruptedPartFiles() throws {
        try queue.ensureDirectory()
        let orphan = queueDir.appendingPathComponent("interrupted.\(ShareImportConstants.partialFileExtension)")
        try Data("partial".utf8).write(to: orphan)

        queue.cleanupOrphans(orphanAgeSeconds: 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testCleanupOrphansKeepsRecentPartialFiles() throws {
        try queue.ensureDirectory()
        let recent = queueDir.appendingPathComponent("in-progress.\(ShareImportConstants.partialFileExtension)")
        try Data("partial".utf8).write(to: recent)

        queue.cleanupOrphans(orphanAgeSeconds: 300)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recent.path))
    }

    func testCleanupSkipsUnreadableManifestAndRecoversWhenReadable() throws {
        let file = try makeSourceFile(name: "waiting.mp3")
        guard case .staged(let item) = try queue.stageFile(from: file) else { return XCTFail() }
        let fm = FileManager.default
        let saved = tempRoot.appendingPathComponent("saved.json")
        try fm.moveItem(at: queue.manifestURL, to: saved)
        // A directory makes the read fail independently of user permissions.
        try fm.createDirectory(at: queue.manifestURL, withIntermediateDirectories: false)
        queue.cleanupOrphans(orphanAgeSeconds: 0)
        XCTAssertTrue(fm.fileExists(atPath: queue.fileURL(for: item).path))
        try fm.removeItem(at: queue.manifestURL)
        try fm.moveItem(at: saved, to: queue.manifestURL)
        XCTAssertEqual(queue.pendingItems(), [item])
    }

    func testCleanupRecoversCompletedFilesWithoutManifest() throws {
        let file = try makeSourceFile(name: "waiting.mp3")
        guard case .staged(let item) = try queue.stageFile(from: file) else { return XCTFail() }
        try FileManager.default.removeItem(at: queue.manifestURL)
        queue.cleanupOrphans(orphanAgeSeconds: 0)
        XCTAssertEqual(queue.pendingItems().map(\.stagedFilename), [item.stagedFilename])
    }

    func testCorruptManifestIsBackedUpAndRecoversStagedItems() throws {
        let first = try makeSourceFile(
            name: "First.mp3", contents: Data(repeating: 0x11, count: 4096))
        let staged = try queue.stageFile(from: first)
        guard case .staged(let firstItem) = staged else {
            return XCTFail("Expected first file to stage")
        }

        let corrupt = Data("{ this is not a manifest".utf8)
        try corrupt.write(to: queue.manifestURL)

        let recovered = queue.pendingItems()
        XCTAssertEqual(recovered.count, 1)
        XCTAssertEqual(recovered.first?.stagedFilename, firstItem.stagedFilename)
        XCTAssertEqual(recovered.first?.fileSize, 4096)

        let backups = try FileManager.default
            .contentsOfDirectory(at: queueDir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(ShareImportConstants.manifestBackupPrefix) }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: backups[0]), corrupt)

        let second = try makeSourceFile(
            name: "Second.flac", contents: Data(repeating: 0x22, count: 2048))
        let secondOutcome = try queue.stageFile(from: second)
        guard case .staged(let secondItem) = secondOutcome else {
            return XCTFail("Expected staging to work after recovery")
        }
        XCTAssertEqual(Set(queue.pendingItems().map(\.stagedFilename)), [firstItem.stagedFilename, secondItem.stagedFilename])

        queue.cleanupOrphans(orphanAgeSeconds: 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backups[0].path))
        XCTAssertEqual(queue.pendingItems().count, 2)
    }
}
