import Foundation

public enum URLImportValidationResult: Equatable, Sendable {
    case valid(URL)
    case empty
    case httpsRequired
    case invalidURL
}

public enum URLImportHelper {
    /// Validates that the user-supplied string is a direct HTTPS URL with a valid host.
    public static func validate(_ rawInput: String) -> URLImportValidationResult {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        guard let components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased()
        else {
            return .invalidURL
        }

        if scheme == "http" {
            return .httpsRequired
        }
        guard scheme == "https" else {
            return .invalidURL
        }
        guard let host = components.host, !host.isEmpty, let url = components.url else {
            return .invalidURL
        }
        return .valid(url)
    }

    /// Returns true when the server's Content-Type clearly indicates a web page or non-audio document
    /// rather than an audio file or generic binary stream.
    public static func isObviouslyNonAudio(contentType: String?) -> Bool {
        guard let mime = normalizedMIMEType(contentType) else { return false }
        if mime.hasPrefix("audio/") { return false }
        if mime == "application/octet-stream" || mime == "binary/octet-stream" || mime == "application/ogg" {
            return false
        }
        if mime.hasPrefix("text/") || mime.hasPrefix("image/") {
            return true
        }
        switch mime {
        case "application/xhtml+xml",
            "application/json",
            "application/xml",
            "application/pdf",
            "application/zip",
            "application/x-zip-compressed",
            "application/javascript",
            "application/x-javascript":
            return true
        default:
            return false
        }
    }

    /// Maps common audio MIME types to file extensions recognized by AVFoundation.
    public static func audioExtension(forContentType contentType: String?) -> String? {
        guard let mime = normalizedMIMEType(contentType) else { return nil }
        switch mime {
        case "audio/mpeg", "audio/mp3", "audio/x-mpeg":
            return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a":
            return "m4a"
        case "audio/aac", "audio/aacp", "audio/x-aac":
            return "aac"
        case "audio/flac", "audio/x-flac":
            return "flac"
        case "audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave":
            return "wav"
        case "audio/aiff", "audio/x-aiff":
            return "aiff"
        case "audio/ogg", "application/ogg":
            return "ogg"
        case "audio/opus":
            return "opus"
        case "audio/x-caf":
            return "caf"
        default:
            return nil
        }
    }

    /// Extracts a filename from an HTTP Content-Disposition header, supporting both RFC 5987
    /// (`filename*=UTF-8''...`) and standard (`filename="..."` / `filename=...`) forms.
    public static func parseContentDispositionFilename(_ header: String?) -> String? {
        guard let header, !header.isEmpty else { return nil }
        let parts = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        // Prefer RFC 5987 extended parameter `filename*=`
        for part in parts {
            let lower = part.lowercased()
            if lower.hasPrefix("filename*=") {
                let rawValue = String(part.dropFirst("filename*=".count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                // Format: charset'language'percent-encoded-value
                if let firstQuote = rawValue.firstIndex(of: "'"),
                    let secondQuote = rawValue[rawValue.index(after: firstQuote)...].firstIndex(of: "'")
                {
                    let encoded = String(rawValue[rawValue.index(after: secondQuote)...])
                    let decoded = encoded.removingPercentEncoding ?? encoded
                    if !decoded.isEmpty { return decoded }
                } else if !rawValue.isEmpty {
                    return rawValue.removingPercentEncoding ?? rawValue
                }
            }
        }

        // Fall back to `filename=`
        for part in parts {
            let lower = part.lowercased()
            if lower.hasPrefix("filename=") {
                let rawValue = String(part.dropFirst("filename=".count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                if !rawValue.isEmpty {
                    return rawValue.removingPercentEncoding ?? rawValue
                }
            }
        }
        return nil
    }

    /// Resolves a safe display filename and file extension for a downloaded audio URL.
    public static func resolveFilename(
        url: URL,
        suggestedFilename: String?,
        contentDisposition: String?,
        contentType: String?
    ) -> (displayFilename: String, fileExtension: String) {
        let mimeExt = audioExtension(forContentType: contentType)

        let rawCandidate: String? = {
            if let cd = parseContentDispositionFilename(contentDisposition), !cd.isEmpty {
                return cd
            }
            if let suggested = suggestedFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
                !suggested.isEmpty,
                suggested.lowercased() != "unknown",
                suggested.lowercased() != "unknown.bin"
            {
                return suggested
            }
            let last = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !last.isEmpty && last != "/" {
                return last.removingPercentEncoding ?? last
            }
            return nil
        }()

        let fallbackExt = mimeExt ?? "mp3"
        let sanitized = WiFiTransferFilename.sanitize(rawCandidate ?? "", fallbackExtension: fallbackExt)
        let currentExt = (sanitized as NSString).pathExtension.lowercased()

        if MusicFolderScan.audioExtensions.contains(currentExt) {
            return (sanitized, currentExt)
        }

        if let mimeExt {
            let stem = (sanitized as NSString).deletingPathExtension
            let base = stem.isEmpty ? "track" : stem
            return ("\(base).\(mimeExt)", mimeExt)
        }

        return (sanitized, currentExt)
    }

    private static func normalizedMIMEType(_ contentType: String?) -> String? {
        guard let contentType else { return nil }
        let main = contentType.split(separator: ";", maxSplits: 1).first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard let main, !main.isEmpty else { return nil }
        return main
    }
}
