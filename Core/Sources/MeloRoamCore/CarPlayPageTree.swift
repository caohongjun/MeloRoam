/// Splits a long list into a tree whose every screen fits the vehicle's item limit.
public struct CarPlayPageTree: Sendable {
    let count: Int
    let leafSize: Int
    let branching: Int
    private let levelCounts: [Int]

    public init(count: Int, leafSize: Int, branching: Int) {
        let leaf = max(1, leafSize)
        let branch = max(2, branching)
        let total = max(0, count)
        self.count = total
        self.leafSize = leaf
        self.branching = branch
        var counts: [Int] = []
        var nodes = total == 0 ? 1 : 1 + (total - 1) / leaf
        while nodes > branch {
            counts.append(nodes)
            nodes = 1 + (nodes - 1) / branch
        }
        counts.append(nodes)
        levelCounts = counts
    }

    public var topLevel: Int { levelCounts.count - 1 }
    public var topCount: Int { levelCounts[topLevel] }
    public func nodeCount(level: Int) -> Int { levelCounts.indices.contains(level) ? levelCounts[level] : 0 }

    private func span(level: Int) -> Int {
        var span = leafSize
        for _ in 0..<level {
            guard span <= Int.max / branching else { return max(1, count) }
            span *= branching
        }
        return min(span, max(1, count))
    }

    public func itemRange(level: Int, index: Int) -> Range<Int> {
        let size = span(level: level)
        let start = min(count, index * size)
        let end = min(count, start + size)
        return start..<end
    }

    public func childRange(level: Int, index: Int) -> Range<Int> {
        guard level > 0 else { return 0..<0 }
        let total = nodeCount(level: level - 1)
        let start = min(total, index * branching)
        let end = min(total, start + branching)
        return start..<end
    }

    /// Keep a logical page address instead of retaining the original rows or array bounds.
    public struct Node: Equatable, Sendable {
        public let level: Int
        public let index: Int

        public init(level: Int, index: Int) {
            self.level = level
            self.index = index
        }
    }

    public enum Page: Equatable, Sendable {
        case items(Range<Int>)
        case groups(level: Int, indices: Range<Int>)
    }

    /// Shrinking a list may remove the last page or even a whole level of the tree.
    public func page(at node: Node?, actionCount: Int = 0) -> Page {
        if let node {
            let level = min(max(0, node.level), topLevel)
            let index = min(max(0, node.index), nodeCount(level: level) - 1)
            if level == 0 { return .items(itemRange(level: level, index: index)) }
            return .groups(level: level - 1, indices: childRange(level: level, index: index))
        }
        if count + actionCount <= leafSize { return .items(0..<count) }
        return .groups(level: topLevel, indices: 0..<topCount)
    }
}
