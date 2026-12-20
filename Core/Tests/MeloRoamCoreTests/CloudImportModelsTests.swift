import Foundation
import Testing
@testable import MeloRoamCore

@Suite("CloudImportModels")
struct CloudImportModelsTests {
    @Test("Generates PKCE verifier and S256 challenge")
    func pkceChallenge() {
        let verifier = CloudOAuthPKCE.generateCodeVerifier()
        #expect(verifier.count >= 43)
        #expect(!verifier.contains("+"))
        #expect(!verifier.contains("/"))
        #expect(!verifier.contains("="))

        // RFC 7636 Appendix B test vector
        let rfcVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let expectedChallenge = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        #expect(CloudOAuthPKCE.codeChallenge(for: rfcVerifier) == expectedChallenge)
    }

    @Test("Extracts OAuth authorization code and validates state")
    func oauthCallbackParsing() {
        let okURL = URL(string: "db-test://oauth2redirect?code=abc123&state=xyz")!
        #expect(CloudOAuthPKCE.extractAuthorizationCode(from: okURL, expectedState: "xyz") == .success("abc123"))

        let badStateURL = URL(string: "db-test://oauth2redirect?code=abc123&state=wrong")!
        #expect(CloudOAuthPKCE.extractAuthorizationCode(from: badStateURL, expectedState: "xyz") == .failure(.stateMismatch))

        let deniedURL = URL(string: "db-test://oauth2redirect?error=access_denied")!
        #expect(CloudOAuthPKCE.extractAuthorizationCode(from: deniedURL, expectedState: "xyz") == .failure(.accessDenied))
    }

    @Test("Reverses Google iOS OAuth client ID into callback scheme")
    func googleReversedScheme() {
        #expect(
            CloudOAuthPKCE.googleReversedClientIDScheme(clientID: "12345-abc.apps.googleusercontent.com")
                == "com.googleusercontent.apps.12345-abc"
        )
        #expect(CloudOAuthPKCE.googleReversedClientIDScheme(clientID: "") == nil)
    }

    @Test("Parses Google Drive file listings and filters to folders + audio")
    func googleDriveParsing() throws {
        let json = """
        {
          "nextPageToken": "page2",
          "files": [
            {"id": "1", "name": "notes.txt", "mimeType": "text/plain", "size": "120"},
            {"id": "2", "name": "Track.flac", "mimeType": "audio/flac", "size": "42000000"},
            {"id": "3", "name": "Albums", "mimeType": "application/vnd.google-apps.folder"}
          ]
        }
        """
        let page = try CloudAPIParser.parseGoogleDriveFiles(Data(json.utf8))
        #expect(page.nextPageToken == "page2")
        #expect(page.entries.count == 2)
        #expect(page.entries[0].isFolder == true)
        #expect(page.entries[0].name == "Albums")
        #expect(page.entries[1].isFolder == false)
        #expect(page.entries[1].name == "Track.flac")
        #expect(page.entries[1].sizeBytes == 42_000_000)
    }

    @Test("Parses Dropbox list_folder response and escapes non-ASCII API args")
    func dropboxParsingAndHeader() throws {
        let json = """
        {
          "entries": [
            {".tag": "file", "id": "id:1", "name": "cover.jpg", "path_lower": "/cover.jpg", "size": 500},
            {".tag": "file", "id": "id:2", "name": "星月神话.mp3", "path_lower": "/星月神话.mp3", "size": 9100000},
            {".tag": "folder", "id": "id:3", "name": "Lossless", "path_lower": "/lossless"}
          ],
          "cursor": "cur_1",
          "has_more": true
        }
        """
        let page = try CloudAPIParser.parseDropboxListFolder(Data(json.utf8))
        #expect(page.nextPageToken == "cur_1")
        #expect(page.entries.count == 2)
        #expect(page.entries[0].isFolder == true)
        #expect(page.entries[1].name == "星月神话.mp3")

        let header = CloudAPIParser.dropboxAPIArgHeader(path: "/音乐/星月神话.mp3")
        #expect(header.allSatisfy { $0.isASCII })
        let decoded = try JSONSerialization.jsonObject(with: Data(header.utf8)) as? [String: String]
        #expect(decoded?["path"] == "/音乐/星月神话.mp3")
    }
}

extension CloudImportModelsTests {
    @MainActor
    @Test("Both providers skip consecutive filtered pages and stop on a repeated cursor")
    func filteredPages() async throws {
        for provider in CloudProvider.allCases {
            let contents = CloudFolderContents()
            var tokens: [String?] = []
            try await contents.load(folderID: "music", more: false) { folder, token in
                #expect(folder == "music")
                tokens.append(token)
                let name = token == "2" ? "music.mp3" : "cover.jpg"
                let next = String(tokens.count)
                switch provider {
                case .googleDrive:
                    let json = #"{"files":[{"id":"f","name":"\#(name)"}],"nextPageToken":"\#(next)"}"#
                    return try CloudAPIParser.parseGoogleDriveFiles(Data(json.utf8))
                case .dropbox:
                    let json = #"{"entries":[{".tag":"file","name":"\#(name)"}],"cursor":"\#(next)","has_more":true}"#
                    return try CloudAPIParser.parseDropboxListFolder(Data(json.utf8))
                }
            }
            #expect(tokens == [nil, "1", "2"])
            #expect(contents.entries.map(\.name) == ["music.mp3"])
            #expect(contents.nextPageToken == "3")
            try await contents.load(folderID: "music", more: true) { _, token in
                CloudFolderPage(entries: [], nextPageToken: token)
            }
            #expect(contents.nextPageToken == nil)
            #expect(contents.entries.count == 1)
        }
    }

    @MainActor
    @Test("Delayed child and paging responses cannot replace a newer directory")
    func stalePage() async throws {
        let contents = CloudFolderContents()
        let parent = CloudEntry(id: "dir", name: "Music", isFolder: true)
        let child = CloudEntry(id: "song", name: "a.mp3", isFolder: false)
        for paging in [false, true] {
            try await contents.load(folderID: "child", more: false) { _, _ in
                CloudFolderPage(entries: [child], nextPageToken: "old")
            }
            var response: CheckedContinuation<CloudFolderPage, Never>?
            let old = Task {
                try await contents.load(folderID: "child", more: paging) { _, _ in
                    await withCheckedContinuation { response = $0 }
                }
            }
            while response == nil { await Task.yield() }
            try await contents.load(folderID: nil, more: false) { _, _ in
                CloudFolderPage(entries: [parent], nextPageToken: "parent")
            }
            response?.resume(returning: CloudFolderPage(entries: [child], nextPageToken: "stale"))
            try await old.value
            #expect(contents.entries == [parent])
            #expect(contents.nextPageToken == "parent")
            #expect(!contents.loadingFolder && !contents.loadingMore)
            try await contents.load(folderID: "child", more: true) { _, _ in
                Issue.record("Wrong directory requested the parent cursor")
                return CloudFolderPage(entries: [])
            }
        }
    }
}
