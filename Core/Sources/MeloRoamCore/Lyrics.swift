import Foundation

public struct LyricLine: Codable, Hashable, Sendable {
    public let start: Double?
    public let value: String
    public init(start: Double? = nil, value: String) {
        self.start = start
        self.value = value
    }
}

public struct StructuredLyrics: Codable, Hashable, Sendable {
    public let synced: Bool
    public let offset: Double?
    public let line: [LyricLine]

    public init(synced: Bool = false, offset: Double? = nil, line: [LyricLine]) {
        self.synced = synced
        self.offset = offset
        self.line = line
    }

    public var hasContent: Bool { line.contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    public func activeLineIndex(at seconds: Double) -> Int? {
        guard synced, seconds.isFinite else { return nil }
        // A positive LRC offset shows lines earlier, so it's added to playback time.
        let milliseconds = seconds * 1000 + (offset ?? 0)
        return line.lastIndex { ($0.start ?? .infinity) <= milliseconds }
    }

    public func seekTime(for index: Int) -> Double? {
        guard synced, line.indices.contains(index), let start = line[index].start else { return nil }
        return max(0, (start - (offset ?? 0)) / 1000)
    }
}

extension StructuredLyrics {
    /// Keep the original lines intact for editing. Equal-time LRC lines form one seek target.
    public func groupedForDisplay() -> StructuredLyrics {
        guard synced else { return self }
        var rows: [LyricLine] = []
        var fragments: [String] = []
        var start: Double?
        func flush() {
            if !fragments.isEmpty { rows.append(LyricLine(start: start, value: fragments.joined(separator: "\n"))) }
            fragments.removeAll(keepingCapacity: true)
        }
        for item in line {
            if item.start != start || item.start == nil { flush() }
            start = item.start
            let text = item.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty, fragments.last != text { fragments.append(text) }
        }
        flush()
        return StructuredLyrics(synced: true, offset: offset, line: rows)
    }

    public static func preferredIndex(in versions: [StructuredLyrics], saved: Int?) -> Int? {
        if let saved, versions.indices.contains(saved) { return saved }
        return versions.firstIndex(where: \.synced) ?? versions.indices.first
    }

    public func preview(at index: Int?) -> (primary: String, secondary: String?)? {
        let start = index.flatMap { line.indices.contains($0) ? $0 : nil } ?? 0
        var result: [String] = []
        for item in line.dropFirst(start) {
            for part in item.value.split(separator: "\n") {
                let text = part.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                result.append(text)
                if result.count == 2 { return (result[0], result[1]) }
            }
        }
        return result.first.map { ($0, nil) }
    }
}
