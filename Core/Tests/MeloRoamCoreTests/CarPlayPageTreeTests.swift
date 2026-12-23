import XCTest
@testable import MeloRoamCore

final class CarPlayPageTreeTests: XCTestCase {
    func testOpenPageTracksGrowthAndFallsBackWhenLastPageIsDeleted() {
        let page = CarPlayPageTree.Node(level: 0, index: 2)
        func contents(_ count: Int) -> CarPlayPageTree.Page {
            CarPlayPageTree(count: count, leafSize: 10, branching: 8).page(at: page)
        }
        XCTAssertEqual(contents(23), .items(20..<23))
        XCTAssertEqual(contents(29), .items(20..<29))
        XCTAssertEqual(contents(15), .items(10..<15))
        XCTAssertEqual(contents(1), .items(0..<1))
        XCTAssertEqual(contents(0), .items(0..<0))
    }

    func testOpenIndexRemainsValidAfterShrinkingMultipleLevels() {
        let page = CarPlayPageTree.Node(level: 3, index: 1)
        let reduced = CarPlayPageTree(count: 9, leafSize: 4, branching: 2)
        XCTAssertEqual(reduced.page(at: page), .groups(level: 0, indices: 2..<3))
        XCTAssertEqual(CarPlayPageTree(count: 3, leafSize: 4, branching: 2).page(at: page), .items(0..<3))
    }

    func testActionsReserveRootSlotsAndAllItemsAreReachableExactlyOnce() {
        for count in [0, 1, 2, 3, 4, 5, 8, 9, 127, 10_000] {
            let tree = CarPlayPageTree(count: count, leafSize: 4, branching: 2)
            var reached: [Int] = []
            func visit(_ node: CarPlayPageTree.Node?) {
                switch tree.page(at: node, actionCount: 2) {
                case .items(let range):
                    XCTAssertLessThanOrEqual(range.count, node == nil ? 2 : 4)
                    reached.append(contentsOf: range)
                case .groups(let level, let indices):
                    XCTAssertTrue((1...2).contains(indices.count))
                    for index in indices {
                        let before = reached.count
                        visit(.init(level: level, index: index))
                        XCTAssertEqual(tree.itemRange(level: level, index: index), before..<reached.count)
                    }
                }
            }
            visit(nil)
            XCTAssertEqual(reached, Array(0..<count))
        }
    }
}
