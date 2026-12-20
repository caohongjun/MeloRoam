import Foundation
import Observation

/// One directory listing. Reloads supersede both initial requests and pending pagination.
@MainActor
@Observable
public final class CloudFolderContents {
    public private(set) var entries: [CloudEntry] = []
    public private(set) var nextPageToken: String?
    public private(set) var loadingFolder = false
    public private(set) var loadingMore = false
    @ObservationIgnored private var folderID: String?
    @ObservationIgnored private var request: Task<CloudFolderPage, Error>?

    public init() {}

    public func cancel() {
        request?.cancel()
        request = nil
        loadingFolder = false
        loadingMore = false
    }

    public func reset() {
        cancel()
        entries = []
        nextPageToken = nil
        folderID = nil
    }

    public func load(
        folderID: String?, more: Bool,
        fetch: @escaping @MainActor (String?, String?) async throws -> CloudFolderPage
    ) async throws {
        if more {
            guard self.folderID == folderID, nextPageToken != nil, request == nil else { return }
            loadingMore = true
        } else {
            reset()
            self.folderID = folderID
            loadingFolder = true
        }
        let start = nextPageToken
        let task = Task {
            var token = start
            var visited = Set<String>()
            var seen = Set(entries.map(\.id))
            while true {
                try Task.checkCancellation()
                if let token { visited.insert(token) }
                let page = try await fetch(folderID, token)
                try Task.checkCancellation()
                let fresh = page.entries.filter { seen.insert($0.id).inserted }
                let next = page.nextPageToken.flatMap { $0.isEmpty || visited.contains($0) ? nil : $0 }
                // A provider may return an entire page of filtered-out images.
                if !fresh.isEmpty || next == nil {
                    return CloudFolderPage(entries: fresh, nextPageToken: next)
                }
                token = next
            }
        }
        request = task
        let result = await task.result
        guard request == task, self.folderID == folderID, nextPageToken == start else { return }
        request = nil
        loadingFolder = false
        loadingMore = false
        let page = try result.get()
        entries.append(contentsOf: page.entries)
        nextPageToken = page.nextPageToken
    }
}
