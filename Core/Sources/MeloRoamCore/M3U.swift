import Foundation

/// Playlists are references only. Never open arbitrary files or remote URLs in a playlist.
public enum M3U {
    public struct Match: Sendable {
        public let ids: [String]
        public let missing: [String]
    }

    public static func export(_ tracks: [LocalTrack]) -> String {
        var lines = ["#EXTM3U"]
        for track in tracks {
            let path = track.filename.replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            let title = track.song.title.components(separatedBy: .newlines).joined(separator: " ")
            lines.append("#EXTINF:\(track.song.duration ?? -1),\(title)")
            // Linked folders can have identical relative paths. Preserve the local occurrence
            // as a comment so other players still see an ordinary extended M3U playlist.
            if track.folderID != nil {
                lines.append("#MELO-ID:" + Data(track.id.utf8).base64EncodedString())
            }
            lines.append("./" + path)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func match(_ text: String, tracks: [LocalTrack]) -> Match {
        func key(_ path: String) -> String {
            path.replacingOccurrences(of: "\\", with: "/")
                .precomposedStringWithCanonicalMapping.lowercased()
                .split(separator: "/").filter { $0 != "." }.joined(separator: "/")
        }
        var paths: [String: Set<String>] = [:]
        var names: [String: Set<String>] = [:]
        for track in tracks {
            let path = key(track.filename)
            paths[path, default: []].insert(track.id)
            for name in [track.filename, track.originalFilename].compactMap({ $0 }) {
                if let base = key(name).split(separator: "/").last {
                    names[String(base), default: []].insert(track.id)
                }
            }
        }
        var seen = Set<String>()
        var ids: [String] = []
        var missing: [String] = []
        var hint: String?
        for line in text.split(whereSeparator: \.isNewline) {
            let raw = line.trimmingCharacters(
                in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{feff}")))
            if raw.hasPrefix("#MELO-ID:"), raw.utf8.count < 512 {
                hint = Data(base64Encoded: String(raw.dropFirst(9))).flatMap { String(data: $0, encoding: .utf8) }
                continue
            }
            guard !raw.isEmpty, !raw.hasPrefix("#") else { continue }
            defer { hint = nil }
            if raw.contains("://"), !raw.lowercased().hasPrefix("file://") {
                missing.append(raw)
                continue
            }
            guard raw.utf8.count <= 4096 else { missing.append(raw); continue }
            var parts = key(raw).split(separator: "/").suffix(128)
            var candidates: Set<String>?
            // Prefer the longest matching local path. Ambiguous names remain unresolved.
            while parts.count > 1 && candidates == nil {
                let path = parts.joined(separator: "/")
                candidates = paths[path] ?? path.removingPercentEncoding.flatMap { paths[key($0)] }
                parts = parts.dropFirst()
            }
            if candidates == nil, let base = parts.last.map(String.init) {
                candidates = names[base] ?? base.removingPercentEncoding.flatMap { names[key($0)] }
            }
            // A removed linked folder must not silently resolve to another folder's copy.
            if let hint { candidates = candidates?.intersection([hint]) }
            guard let matches = candidates, matches.count == 1, let id = matches.first else {
                missing.append(raw)
                continue
            }
            if seen.insert(id).inserted { ids.append(id) }
        }
        return Match(ids: ids, missing: missing)
    }
}
