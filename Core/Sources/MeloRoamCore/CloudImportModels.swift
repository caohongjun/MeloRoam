import CryptoKit
import Foundation

public enum CloudProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case googleDrive
    case dropbox

    public var id: String { rawValue }
}

public struct CloudAuthToken: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public var accountEmail: String?
    public var accountName: String?

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        accountEmail: String? = nil,
        accountName: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.accountEmail = accountEmail
        self.accountName = accountName
    }

    public var isExpiredOrExpiringSoon: Bool {
        guard let expiresAt else { return false }
        return Date().addingTimeInterval(60) >= expiresAt
    }

    public var displayAccountLabel: String? {
        if let email = accountEmail, !email.isEmpty { return email }
        if let name = accountName, !name.isEmpty { return name }
        return nil
    }
}

public struct CloudEntry: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let isFolder: Bool
    public let path: String?
    public let sizeBytes: Int64?
    public let mimeType: String?

    public init(
        id: String,
        name: String,
        isFolder: Bool,
        path: String? = nil,
        sizeBytes: Int64? = nil,
        mimeType: String? = nil
    ) {
        self.id = id
        self.name = name
        self.isFolder = isFolder
        self.path = path
        self.sizeBytes = sizeBytes
        self.mimeType = mimeType
    }

    public var fileExtension: String {
        (name as NSString).pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var isSupportedAudio: Bool {
        guard !isFolder else { return false }
        if MusicFolderScan.audioExtensions.contains(fileExtension) {
            return true
        }
        if let mime = mimeType?.lowercased(), mime.hasPrefix("audio/") {
            return true
        }
        return false
    }
}

public struct CloudFolderPage: Equatable, Sendable {
    public let entries: [CloudEntry]
    public let nextPageToken: String?

    public init(entries: [CloudEntry], nextPageToken: String? = nil) {
        self.entries = entries
        self.nextPageToken = nextPageToken
    }
}

public enum CloudOAuthCallbackError: Error, Equatable, Sendable {
    case accessDenied
    case stateMismatch
    case missingCode
    case providerError(String)
}

public enum CloudOAuthPKCE {
    public static func generateCodeVerifier(byteCount: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: max(32, byteCount))
        var rng = SystemRandomNumberGenerator()
        for i in bytes.indices {
            bytes[i] = UInt8.random(in: 0...255, using: &rng)
        }
        return base64URLEncode(Data(bytes))
    }

    public static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func extractAuthorizationCode(
        from callbackURL: URL,
        expectedState: String
    ) -> Result<String, CloudOAuthCallbackError> {
        guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            return .failure(.missingCode)
        }
        let query = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )
        if let error = query["error"], !error.isEmpty {
            if error == "access_denied" {
                return .failure(.accessDenied)
            }
            return .failure(.providerError(query["error_description"] ?? error))
        }
        if let returnedState = query["state"], returnedState != expectedState {
            return .failure(.stateMismatch)
        }
        guard let code = query["code"], !code.isEmpty else {
            return .failure(.missingCode)
        }
        return .success(code)
    }

    /// Reverses a Google iOS OAuth client ID into its custom URL scheme.
    /// Example: `123-abc.apps.googleusercontent.com` -> `com.googleusercontent.apps.123-abc`
    public static func googleReversedClientIDScheme(clientID: String) -> String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains(".") else { return nil }
        return trimmed.split(separator: ".").reversed().joined(separator: ".")
    }
}

public enum CloudAPIParser {
    private struct GoogleDriveFileDTO: Decodable {
        let id: String
        let name: String
        let mimeType: String?
        let size: String?
    }

    private struct GoogleDriveListResponse: Decodable {
        let files: [GoogleDriveFileDTO]
        let nextPageToken: String?
    }

    public static func parseGoogleDriveFiles(_ data: Data) throws -> CloudFolderPage {
        let decoded = try JSONDecoder().decode(GoogleDriveListResponse.self, from: data)
        let folderMime = "application/vnd.google-apps.folder"
        let mapped: [CloudEntry] = decoded.files.compactMap { file in
            let isFolder = file.mimeType == folderMime
            let entry = CloudEntry(
                id: file.id,
                name: file.name,
                isFolder: isFolder,
                path: nil,
                sizeBytes: file.size.flatMap(Int64.init),
                mimeType: file.mimeType
            )
            return (entry.isFolder || entry.isSupportedAudio) ? entry : nil
        }
        return CloudFolderPage(entries: sortEntries(mapped), nextPageToken: decoded.nextPageToken)
    }

    private struct DropboxEntryDTO: Decodable {
        let tag: String
        let id: String?
        let name: String
        let pathLower: String?
        let pathDisplay: String?
        let size: Int64?

        enum CodingKeys: String, CodingKey {
            case tag = ".tag"
            case id
            case name
            case pathLower = "path_lower"
            case pathDisplay = "path_display"
            case size
        }
    }

    private struct DropboxListResponse: Decodable {
        let entries: [DropboxEntryDTO]
        let cursor: String?
        let hasMore: Bool

        enum CodingKeys: String, CodingKey {
            case entries
            case cursor
            case hasMore = "has_more"
        }
    }

    public static func parseDropboxListFolder(_ data: Data) throws -> CloudFolderPage {
        let decoded = try JSONDecoder().decode(DropboxListResponse.self, from: data)
        let mapped: [CloudEntry] = decoded.entries.compactMap { item in
            let isFolder = item.tag == "folder"
            guard isFolder || item.tag == "file" else { return nil }
            let path = item.pathLower ?? item.pathDisplay
            let entry = CloudEntry(
                id: item.id ?? path ?? item.name,
                name: item.name,
                isFolder: isFolder,
                path: path,
                sizeBytes: item.size,
                mimeType: nil
            )
            return (entry.isFolder || entry.isSupportedAudio) ? entry : nil
        }
        let nextToken = decoded.hasMore ? decoded.cursor : nil
        return CloudFolderPage(entries: sortEntries(mapped), nextPageToken: nextToken)
    }

    /// Encodes a Dropbox `Dropbox-API-Arg` header value as ASCII-safe JSON (escaping non-ASCII
    /// characters with `\uXXXX` as required by the Dropbox Content API).
    public static func dropboxAPIArgHeader(path: String) -> String {
        let escaped = escapeJSONStringASCII(path)
        return "{\"path\":\"\(escaped)\"}"
    }

    private static func escapeJSONStringASCII(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.utf8.count)
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: result += "\\\""
            case 0x5C: result += "\\\\"
            case 0x08: result += "\\b"
            case 0x0C: result += "\\f"
            case 0x0A: result += "\\n"
            case 0x0D: result += "\\r"
            case 0x09: result += "\\t"
            case 0x20...0x7E:
                result.unicodeScalars.append(scalar)
            default:
                if scalar.value <= 0xFFFF {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    // Encode UTF-16 surrogate pair for characters outside BMP.
                    let adjusted = scalar.value - 0x10000
                    let high = 0xD800 + (adjusted >> 10)
                    let low = 0xDC00 + (adjusted & 0x3FF)
                    result += String(format: "\\u%04x\\u%04x", high, low)
                }
            }
        }
        return result
    }

    private static func sortEntries(_ entries: [CloudEntry]) -> [CloudEntry] {
        entries.sorted { lhs, rhs in
            if lhs.isFolder != rhs.isFolder {
                return lhs.isFolder
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
