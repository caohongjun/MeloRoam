import Foundation

/// Supported audio formats for Wi-Fi Transfer (consistent between iOS and the embedded web UI).
public enum WiFiTransferFormat {
    public static let supportedExtensions: [String] = [
        "mp3", "aac", "m4a", "alac", "flac", "wav", "aiff",
    ] + OggAudio.extensions

    public static let supportedExtensionsSet: Set<String> = Set(supportedExtensions)

    public static let displayList: String = "MP3 · AAC · M4A · ALAC · FLAC · WAV · AIFF · Ogg Vorbis / Opus"

    public static func normalizedExtension(of filename: String) -> String {
        let ext = (filename as NSString).pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ext
    }

    public static func isSupported(filename: String) -> Bool {
        let ext = normalizedExtension(of: filename)
        guard !ext.isEmpty else { return false }
        return supportedExtensionsSet.contains(ext)
    }
}

/// Default and fallback TCP ports for the temporary Wi-Fi Transfer HTTP server.
public enum WiFiTransferPorts {
    public static let candidates: [UInt16] = [1234, 1235, 1236]
}

extension FolderPlacement {
    /// Browser paths are relative to the selected root. These names only enter the library index.
    public init?(wiFiDirectory path: String) {
        guard path.utf8.count <= 4096, !path.contains("\\"),
            path.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let first = parts.first, !first.hasSuffix(":"), parts.count <= 128,
            parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { return nil }
        // Browsers omit absolute paths, so repeat uploads share a root by name.
        self.init(sourceID: "wifi:\(first)", rootName: String(first), directories: parts.dropFirst().map(String.init))
    }
}

/// Sanitizes untrusted upload filenames from HTTP requests to prevent path traversal or invalid paths.
public enum WiFiTransferFilename {
    public static func sanitize(_ raw: String, fallbackExtension: String = "bin") -> String {
        // Take only the last path component across both Unix and Windows separators.
        let replaced = raw.replacingOccurrences(of: "\\", with: "/")
        var name = replaced.split(separator: "/").last.map(String.init) ?? ""
        // Strip null bytes and ASCII control characters.
        name = String(
            name.unicodeScalars.filter { scalar in
                scalar.value >= 0x20 && scalar.value != 0x7F
            }
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        // Avoid hidden dotfiles or relative markers.
        while name.hasPrefix(".") {
            name.removeFirst()
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)

        if name.isEmpty {
            return "track.\(fallbackExtension)"
        }

        // Keep filename length within safe filesystem limits while preserving extension.
        let maxLength = 180
        if name.count > maxLength {
            let ext = (name as NSString).pathExtension
            let stem = (name as NSString).deletingPathExtension
            if !ext.isEmpty && ext.count < 16 {
                let allowedStem = max(1, maxLength - ext.count - 1)
                name = String(stem.prefix(allowedStem)) + "." + ext
            } else {
                name = String(name.prefix(maxLength))
            }
        }
        return name
    }
}

/// Parses a browser User-Agent string into a concise, human-readable computer label.
public enum WiFiTransferDeviceParser {
    public static func deviceLabel(fromUserAgent userAgent: String?) -> String {
        guard let ua = userAgent, !ua.isEmpty else { return "Computer" }
        let lower = ua.lowercased()

        let platform: String
        if lower.contains("macintosh") || lower.contains("mac os x") {
            platform = "Mac"
        } else if lower.contains("windows") {
            platform = "Windows PC"
        } else if lower.contains("cros") {
            platform = "Chromebook"
        } else if lower.contains("linux") && !lower.contains("android") {
            platform = "Linux PC"
        } else if lower.contains("ipad") {
            platform = "iPad"
        } else if lower.contains("iphone") {
            platform = "iPhone"
        } else if lower.contains("android") {
            platform = "Android"
        } else {
            platform = "Computer"
        }

        let browser: String?
        if lower.contains("edg/") || lower.contains("edge/") {
            browser = "Edge"
        } else if lower.contains("opr/") || lower.contains("opera") {
            browser = "Opera"
        } else if lower.contains("firefox/") {
            browser = "Firefox"
        } else if lower.contains("chrome/") || lower.contains("crios/") {
            browser = "Chrome"
        } else if lower.contains("safari/") {
            browser = "Safari"
        } else {
            browser = nil
        }

        if let browser {
            return "\(platform) · \(browser)"
        }
        return platform
    }
}

/// Lightweight HTTP/1.1 request head parser designed for streaming body reception.
public struct WiFiTransferHTTPRequestHeader: Equatable, Sendable {
    public static let maxHeaderBytes = 16 * 1024
    private static let headerTerminator = Data([0x0D, 0x0A, 0x0D, 0x0A])  // \r\n\r\n

    public let method: String
    public let rawTarget: String
    public let path: String
    public let queryItems: [String: String]
    public let headers: [String: String]  // lowercased keys
    public let contentLength: Int64
    public let bodyOffset: Int

    public enum ParseResult: Equatable, Sendable {
        case incomplete
        case parsed(WiFiTransferHTTPRequestHeader)
        case invalid
        case headerTooLarge
    }

    public static func parse(from buffer: Data) -> ParseResult {
        guard let range = buffer.range(of: headerTerminator) else {
            return buffer.count > maxHeaderBytes ? .headerTooLarge : .incomplete
        }
        let headerLength = range.lowerBound - buffer.startIndex
        if headerLength > maxHeaderBytes {
            return .headerTooLarge
        }
        let headerData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return .invalid
        }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .invalid
        }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .invalid
        }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])

        // Parse path and query parameters.
        var path = rawTarget
        var queryItems: [String: String] = [:]
        if let qIndex = rawTarget.firstIndex(of: "?") {
            path = String(rawTarget[..<qIndex])
            let queryString = String(rawTarget[rawTarget.index(after: qIndex)...])
            for pair in queryString.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if let rawKey = kv.first {
                    let key = String(rawKey).removingPercentEncoding ?? String(rawKey)
                    let value =
                        kv.count > 1
                        ? (String(kv[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding
                            ?? String(kv[1]))
                        : ""
                    queryItems[key] = value
                }
            }
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let contentLength: Int64
        if let rawLength = headers["content-length"] {
            guard let parsed = Int64(rawLength), parsed >= 0 else {
                return .invalid
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let bodyOffset = range.upperBound - buffer.startIndex
        return .parsed(
            WiFiTransferHTTPRequestHeader(
                method: method,
                rawTarget: rawTarget,
                path: path,
                queryItems: queryItems,
                headers: headers,
                contentLength: contentLength,
                bodyOffset: bodyOffset
            )
        )
    }
}

/// Session authorization state machine for a single Wi-Fi Transfer screen lifecycle.
public struct WiFiTransferSessionGate: Sendable {
    public enum Status: String, Equatable, Sendable {
        case pending
        case approved
        case declined
    }

    public struct Session: Equatable, Sendable {
        public let id: String
        public let token: String
        public let clientIP: String
        public let deviceName: String
        public var status: Status

        public init(id: String, token: String, clientIP: String, deviceName: String, status: Status) {
            self.id = id
            self.token = token
            self.clientIP = clientIP
            self.deviceName = deviceName
            self.status = status
        }
    }

    public private(set) var currentSession: Session?

    public init() {}

    /// Creates or returns an existing session for the given client IP.
    /// If another client is already approved, new requests are rejected until the session is reset.
    public mutating func requestSession(
        clientIP: String, deviceName: String, id: String = UUID().uuidString,
        token: String = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    ) -> Session {
        if let current = currentSession {
            if current.clientIP == clientIP, current.status == .approved || current.status == .pending {
                return current
            }
            if current.status == .approved && current.clientIP != clientIP {
                return Session(id: id, token: "", clientIP: clientIP, deviceName: deviceName, status: .declined)
            }
        }
        let session = Session(id: id, token: token, clientIP: clientIP, deviceName: deviceName, status: .pending)
        currentSession = session
        return session
    }

    public mutating func approve(sessionID: String) -> Session? {
        guard var current = currentSession, current.id == sessionID else { return nil }
        current.status = .approved
        currentSession = current
        return current
    }

    public mutating func decline(sessionID: String) {
        guard var current = currentSession, current.id == sessionID else { return }
        current.status = .declined
        currentSession = current
    }

    public func session(for id: String) -> Session? {
        guard let current = currentSession, current.id == id else { return nil }
        return current
    }

    /// Validates that an upload or batch API request carries the approved session token from the approved client IP.
    public func isAuthorized(token: String?, clientIP: String) -> Bool {
        guard let token, !token.isEmpty, let current = currentSession else { return false }
        return current.status == .approved && current.token == token && current.clientIP == clientIP
    }

    public mutating func reset() {
        currentSession = nil
    }
}

/// Computes overall batch progress and summary statistics for Wi-Fi Transfer items.
public enum WiFiTransferProgressMath {
    public struct ItemSnapshot: Sendable {
        public let totalBytes: Int64
        public let receivedBytes: Int64
        public let isTerminal: Bool
        public let isImported: Bool

        public init(totalBytes: Int64, receivedBytes: Int64, isTerminal: Bool, isImported: Bool) {
            self.totalBytes = max(0, totalBytes)
            self.receivedBytes = max(0, min(receivedBytes, max(0, totalBytes)))
            self.isTerminal = isTerminal
            self.isImported = isImported
        }
    }

    /// Returns a progress value in `0...1`.
    public static func overallProgress(for items: [ItemSnapshot]) -> Double {
        guard !items.isEmpty else { return 0 }
        let totalBytes = items.reduce(Int64(0)) { $0 + $1.totalBytes }
        if totalBytes > 0 {
            let doneBytes = items.reduce(Int64(0)) { partial, item in
                partial + (item.isTerminal ? item.totalBytes : item.receivedBytes)
            }
            return min(1, max(0, Double(doneBytes) / Double(totalBytes)))
        }
        let finished = items.filter(\.isTerminal).count
        return Double(finished) / Double(items.count)
    }
}
