import Foundation

/// Only a successful read or explicit recovery can unlock a damaged playlist file.
@MainActor
public final class PlaylistLibrary {
    private let file: URL
    private var backup: URL { file.appendingPathExtension("bak") }
    public private(set) var collection = PlaylistCollection()
    public private(set) var loadError: Error?
    public var hasBackup: Bool { FileManager.default.fileExists(atPath: backup.path) }

    public init(file: URL) {
        self.file = file
        do {
            try reload()
        } catch CocoaError.fileReadNoSuchFile where !hasBackup {
            // First launch. Permission and decoding failures must never take this path.
            loadError = nil
        } catch {
            // reload recorded the failure for the recovery UI.
        }
    }

    public func reload() throws {
        do {
            let data = try Data(contentsOf: file)
            collection = try JSONDecoder().decode(PlaylistCollection.self, from: data)
            loadError = nil
            if !hasBackup { try? data.write(to: backup, options: .atomic) }
        } catch {
            loadError = error
            throw error
        }
    }

    public func restoreBackup() throws {
        guard loadError != nil else { return }
        let data = try Data(contentsOf: backup)
        let recovered = try JSONDecoder().decode(PlaylistCollection.self, from: data)
        do {
            let archive = file.appendingPathExtension(UUID().uuidString + ".damaged")
            try FileManager.default.copyItem(at: file, to: archive)
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
            // The original went missing but the backup survived.
        }
        try data.write(to: file, options: .atomic)
        collection = recovered
        loadError = nil
    }

    @discardableResult
    public func update<Result>(_ change: (inout PlaylistCollection) -> Result) throws -> Result {
        if let loadError { throw loadError }
        var updated = collection
        let result = change(&updated)
        let data = try JSONEncoder().encode(updated)
        try data.write(to: file, options: .atomic)
        collection = updated
        // Keep the last successful save available even after a later launch fails to decode.
        try? data.write(to: backup, options: .atomic)
        return result
    }
}
