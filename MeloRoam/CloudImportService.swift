import AuthenticationServices
import Foundation
import Security
import UIKit
import MeloRoamCore

enum CloudImportError: LocalizedError {
    case missingConfiguration(CloudProvider)
    case notAuthenticated
    case sessionExpired
    case userCancelled
    case authFailed(String)
    case requestFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration(let provider):
            switch provider {
            case .googleDrive:
                L("Google Drive sign-in isn’t configured yet. Add GoogleDriveOAuthClientID in Info.plist.")
            case .dropbox:
                L("Dropbox sign-in isn’t configured yet. Add DropboxOAuthClientID in Info.plist.")
            }
        case .notAuthenticated:
            L("Please connect your account first.")
        case .sessionExpired:
            L("Your session expired. Please reconnect your account.")
        case .userCancelled:
            L("Sign-in cancelled.")
        case .authFailed(let message):
            message
        case .requestFailed(let message):
            message
        }
    }
}

/// Securely persists OAuth tokens per cloud provider in the iOS Keychain.
enum CloudKeychainStore {
    private static let service = "app.hojun.meloroam.cloud-oauth"

    static func load(for provider: CloudProvider) -> CloudAuthToken? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(CloudAuthToken.self, from: data)
    }

    static func save(_ token: CloudAuthToken, for provider: CloudProvider) {
        guard let data = try? JSONEncoder().encode(token) else { return }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func delete(for provider: CloudProvider) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private struct CloudOAuthConfig {
    let clientID: String
    let callbackScheme: String
    let redirectURI: String

    static func resolve(for provider: CloudProvider) -> CloudOAuthConfig? {
        let info = Bundle.main.infoDictionary ?? [:]
        switch provider {
        case .googleDrive:
            let clientID = (info["GoogleDriveOAuthClientID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let scheme = CloudOAuthPKCE.googleReversedClientIDScheme(clientID: clientID) else {
                return nil
            }
            return CloudOAuthConfig(
                clientID: clientID,
                callbackScheme: scheme,
                redirectURI: "\(scheme):/oauth2redirect/google"
            )
        case .dropbox:
            let clientID = (info["DropboxOAuthClientID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clientID.isEmpty else { return nil }
            let scheme = "db-\(clientID)"
            return CloudOAuthConfig(
                clientID: clientID,
                callbackScheme: scheme,
                redirectURI: "\(scheme)://oauth2redirect"
            )
        }
    }
}

@MainActor
private final class WebAuthPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                if let keyWindow = windowScene.windows.first(where: \.isKeyWindow) {
                    return keyWindow
                }
                if let first = windowScene.windows.first {
                    return first
                }
                return ASPresentationAnchor(windowScene: windowScene)
            }
        }
        fatalError("No active UIWindowScene available for OAuth presentation.")
    }
}

@MainActor
final class CloudImportService {
    static let shared = CloudImportService()

    private let presentationContext = WebAuthPresentationContext()
    private let apiSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    private init() {}

    func savedToken(for provider: CloudProvider) -> CloudAuthToken? {
        CloudKeychainStore.load(for: provider)
    }

    func isConnected(_ provider: CloudProvider) -> Bool {
        savedToken(for: provider) != nil
    }

    // MARK: - OAuth Authorization & Revocation

    func authorize(provider: CloudProvider) async throws -> CloudAuthToken {
        guard let config = CloudOAuthConfig.resolve(for: provider) else {
            throw CloudImportError.missingConfiguration(provider)
        }

        let verifier = CloudOAuthPKCE.generateCodeVerifier()
        let challenge = CloudOAuthPKCE.codeChallenge(for: verifier)
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")

        let authURL = try buildAuthorizationURL(
            provider: provider,
            config: config,
            codeChallenge: challenge,
            state: state
        )

        let callbackURL = try await runWebAuthSession(url: authURL, callbackScheme: config.callbackScheme)
        let code: String
        switch CloudOAuthPKCE.extractAuthorizationCode(from: callbackURL, expectedState: state) {
        case .success(let value):
            code = value
        case .failure(.accessDenied):
            throw CloudImportError.userCancelled
        case .failure(.stateMismatch):
            throw CloudImportError.authFailed(L("Authorization could not be verified. Please try again."))
        case .failure(.missingCode):
            throw CloudImportError.authFailed(L("Authorization did not return an access code."))
        case .failure(.providerError(let message)):
            throw CloudImportError.authFailed(message)
        }

        var token = try await exchangeCodeForToken(
            provider: provider,
            config: config,
            code: code,
            codeVerifier: verifier
        )

        if let account = try? await fetchAccountInfo(provider: provider, accessToken: token.accessToken) {
            token.accountEmail = account.email
            token.accountName = account.name
        }

        CloudKeychainStore.save(token, for: provider)
        return token
    }

    func disconnect(provider: CloudProvider) async {
        let existing = CloudKeychainStore.load(for: provider)
        CloudKeychainStore.delete(for: provider)
        guard let token = existing else { return }

        // Best-effort remote revocation; local credentials are already cleared.
        switch provider {
        case .googleDrive:
            guard var components = URLComponents(string: "https://oauth2.googleapis.com/revoke") else { return }
            let tokenToRevoke = token.refreshToken ?? token.accessToken
            components.queryItems = [URLQueryItem(name: "token", value: tokenToRevoke)]
            guard let url = components.url else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            _ = try? await apiSession.data(for: request)

        case .dropbox:
            guard let url = URL(string: "https://api.dropboxapi.com/2/auth/token/revoke") else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
            _ = try? await apiSession.data(for: request)
        }
    }

    // MARK: - Folder Browsing & Download Requests

    func listFolder(
        provider: CloudProvider,
        folderID: String?,
        pageToken: String? = nil
    ) async throws -> CloudFolderPage {
        let accessToken = try await validAccessToken(for: provider)
        do {
            return try await performListFolder(
                provider: provider,
                accessToken: accessToken,
                folderID: folderID,
                pageToken: pageToken
            )
        } catch CloudImportError.sessionExpired {
            // Try one forced refresh if we have a refresh token.
            let refreshed = try await validAccessToken(for: provider, forceRefresh: true)
            return try await performListFolder(
                provider: provider,
                accessToken: refreshed,
                folderID: folderID,
                pageToken: pageToken
            )
        }
    }

    func makeDownloadRequest(provider: CloudProvider, entry: CloudEntry) async throws -> URLRequest {
        let accessToken = try await validAccessToken(for: provider)
        switch provider {
        case .googleDrive:
            let encodedID = entry.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? entry.id
            guard let url = URL(string: "https://www.googleapis.com/drive/v3/files/\(encodedID)?alt=media") else {
                throw CloudImportError.requestFailed(L("Invalid file link."))
            }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return request

        case .dropbox:
            guard let url = URL(string: "https://content.dropboxapi.com/2/files/download") else {
                throw CloudImportError.requestFailed(L("Invalid file link."))
            }
            let targetPath = entry.path ?? entry.id
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(CloudAPIParser.dropboxAPIArgHeader(path: targetPath), forHTTPHeaderField: "Dropbox-API-Arg")
            return request
        }
    }

    // MARK: - Private OAuth Helpers

    private func buildAuthorizationURL(
        provider: CloudProvider,
        config: CloudOAuthConfig,
        codeChallenge: String,
        state: String
    ) throws -> URL {
        var components: URLComponents
        switch provider {
        case .googleDrive:
            components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: config.clientID),
                URLQueryItem(name: "redirect_uri", value: config.redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/drive.readonly"),
                URLQueryItem(name: "code_challenge", value: codeChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "state", value: state),
            ]
        case .dropbox:
            components = URLComponents(string: "https://www.dropbox.com/oauth2/authorize")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: config.clientID),
                URLQueryItem(name: "redirect_uri", value: config.redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "token_access_type", value: "offline"),
                URLQueryItem(name: "code_challenge", value: codeChallenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "scope", value: "files.metadata.read files.content.read account_info.read"),
                URLQueryItem(name: "state", value: state),
            ]
        }
        guard let url = components.url else {
            throw CloudImportError.authFailed(L("Couldn’t start sign-in."))
        }
        return url
    }

    private func runWebAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let error = error as? ASWebAuthenticationSessionError,
                    error.code == .canceledLogin
                {
                    continuation.resume(throwing: CloudImportError.userCancelled)
                    return
                }
                if let error {
                    continuation.resume(throwing: CloudImportError.authFailed(error.localizedDescription))
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: CloudImportError.authFailed(L("Sign-in did not complete.")))
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            session.presentationContextProvider = presentationContext
            session.prefersEphemeralWebBrowserSession = false
            if !session.start() {
                continuation.resume(throwing: CloudImportError.authFailed(L("Couldn’t open sign-in page.")))
            }
        }
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Double?
    }

    private func exchangeCodeForToken(
        provider: CloudProvider,
        config: CloudOAuthConfig,
        code: String,
        codeVerifier: String
    ) async throws -> CloudAuthToken {
        let endpoint: URL = switch provider {
        case .googleDrive: URL(string: "https://oauth2.googleapis.com/token")!
        case .dropbox: URL(string: "https://api.dropboxapi.com/oauth2/token")!
        }

        let params: [String: String] = [
            "client_id": config.clientID,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": config.redirectURI,
        ]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formURLEncoded(params)

        let (data, response) = try await apiSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudImportError.authFailed(L("Failed to complete sign-in. Please try again."))
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        let expiresAt = decoded.expires_in.map { Date().addingTimeInterval($0) }
        return CloudAuthToken(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token,
            expiresAt: expiresAt
        )
    }

    private func validAccessToken(for provider: CloudProvider, forceRefresh: Bool = false) async throws -> String {
        guard let stored = CloudKeychainStore.load(for: provider) else {
            throw CloudImportError.notAuthenticated
        }
        if !forceRefresh && !stored.isExpiredOrExpiringSoon {
            return stored.accessToken
        }
        guard let refreshToken = stored.refreshToken,
            let config = CloudOAuthConfig.resolve(for: provider)
        else {
            CloudKeychainStore.delete(for: provider)
            throw CloudImportError.sessionExpired
        }

        let endpoint: URL = switch provider {
        case .googleDrive: URL(string: "https://oauth2.googleapis.com/token")!
        case .dropbox: URL(string: "https://api.dropboxapi.com/oauth2/token")!
        }

        let params: [String: String] = [
            "client_id": config.clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formURLEncoded(params)

        let (data, response) = try await apiSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            if let http = response as? HTTPURLResponse, http.statusCode == 400 || http.statusCode == 401 {
                CloudKeychainStore.delete(for: provider)
                throw CloudImportError.sessionExpired
            }
            throw CloudImportError.requestFailed(L("Couldn’t refresh your session. Check your connection."))
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        let updated = CloudAuthToken(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? refreshToken,
            expiresAt: decoded.expires_in.map { Date().addingTimeInterval($0) },
            accountEmail: stored.accountEmail,
            accountName: stored.accountName
        )
        CloudKeychainStore.save(updated, for: provider)
        return updated.accessToken
    }

    private func fetchAccountInfo(
        provider: CloudProvider,
        accessToken: String
    ) async throws -> (name: String?, email: String?) {
        switch provider {
        case .googleDrive:
            let url = URL(string: "https://www.googleapis.com/drive/v3/about?fields=user(displayName,emailAddress)")!
            var request = URLRequest(url: url)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await apiSession.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return (nil, nil)
            }
            struct About: Decodable {
                struct User: Decodable {
                    let displayName: String?
                    let emailAddress: String?
                }
                let user: User?
            }
            let decoded = try JSONDecoder().decode(About.self, from: data)
            return (decoded.user?.displayName, decoded.user?.emailAddress)

        case .dropbox:
            let url = URL(string: "https://api.dropboxapi.com/2/users/get_current_account")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await apiSession.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return (nil, nil)
            }
            struct Account: Decodable {
                struct Name: Decodable {
                    let display_name: String?
                }
                let email: String?
                let name: Name?
            }
            let decoded = try JSONDecoder().decode(Account.self, from: data)
            return (decoded.name?.display_name, decoded.email)
        }
    }

    private func performListFolder(
        provider: CloudProvider,
        accessToken: String,
        folderID: String?,
        pageToken: String?
    ) async throws -> CloudFolderPage {
        switch provider {
        case .googleDrive:
            var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
            let parentID = folderID ?? "root"
            let escapedParent = parentID.replacingOccurrences(of: "'", with: "\\'")
            var queryItems = [
                URLQueryItem(name: "q", value: "'\(escapedParent)' in parents and trashed = false"),
                URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,mimeType,size)"),
                URLQueryItem(name: "orderBy", value: "folder,name"),
                URLQueryItem(name: "pageSize", value: "100"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
                URLQueryItem(name: "includeItemsFromAllDrives", value: "true"),
            ]
            if let pageToken {
                queryItems.append(URLQueryItem(name: "pageToken", value: pageToken))
            }
            components.queryItems = queryItems
            var request = URLRequest(url: components.url!)
            request.httpMethod = "GET"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await apiSession.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CloudImportError.requestFailed(L("Couldn’t load folder contents."))
            }
            if http.statusCode == 401 {
                throw CloudImportError.sessionExpired
            }
            guard (200..<300).contains(http.statusCode) else {
                throw CloudImportError.requestFailed(L("Server returned an error (HTTP \(http.statusCode))."))
            }
            return try CloudAPIParser.parseGoogleDriveFiles(data)

        case .dropbox:
            let endpoint: URL
            let body: [String: Any]
            if let cursor = pageToken {
                endpoint = URL(string: "https://api.dropboxapi.com/2/files/list_folder/continue")!
                body = ["cursor": cursor]
            } else {
                endpoint = URL(string: "https://api.dropboxapi.com/2/files/list_folder")!
                body = [
                    "path": folderID ?? "",
                    "recursive": false,
                    "include_deleted": false,
                ]
            }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await apiSession.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CloudImportError.requestFailed(L("Couldn’t load folder contents."))
            }
            if http.statusCode == 401 {
                throw CloudImportError.sessionExpired
            }
            guard (200..<300).contains(http.statusCode) else {
                throw CloudImportError.requestFailed(L("Server returned an error (HTTP \(http.statusCode))."))
            }
            return try CloudAPIParser.parseDropboxListFolder(data)
        }
    }

    private func formURLEncoded(_ params: [String: String]) -> Data? {
        var components = URLComponents()
        components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.percentEncodedQuery?.data(using: .utf8)
    }
}
