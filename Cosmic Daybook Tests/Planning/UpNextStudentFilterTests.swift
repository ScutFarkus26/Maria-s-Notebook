import Foundation
import Testing
@testable import CosmicDaybook

/// Danny 2026-12-16: Up next filtered to one student; the whole list's
/// order is what a drag while filtered changes.
@Suite("Up next: filter by student")
@MainActor
struct UpNextStudentFilterTests {
    private static let ava = "6E1C4F0A-0000-4000-8000-000000000001"
    private static let ben = "6E1C4F0A-0000-4000-8000-000000000002"

    private static func row(_ lesson: String, _ children: [String]) -> UpNextRunningRow {
        let token = UpNextToken(planID: nil, lessonID: lesson, children: children)
        return UpNextRunningRow(
            token: token, lessonID: lesson, lessonName: lesson, children: token.children,
            childNames: "", planID: nil, isPinned: false, length: 30,
            timed: UpNextTimedItem(id: token.text, dayIndex: 0, start: 555, end: 585)
        )
    }

    /// A (Ava), B (Ben), C (both), D (Ben), E (Ava); today ends before D.
    private static var list: UpNextRunningList {
        var list = UpNextRunningList()
        list.rows = [
            row("A", [ava]), row("B", [ben]), row("C", [ava, ben]), row("D", [ben]), row("E", [ava]),
        ]
        list.firstDayEndsBefore = 3
        list.names = [ava: "Ava A", ben: "Ben B"]
        return list
    }

    @Test("Everyone shows the whole list")
    func everyone() {
        #expect(UpNextStudentFilter.list(Self.list, only: nil) == Self.list)
    }

    @Test("One child's lessons only, group lessons included, ends-here line kept in place")
    func oneChild() {
        let shown = UpNextStudentFilter.list(Self.list, only: Self.ava.lowercased())
        #expect(shown.rows.map(\.lessonName) == ["A", "C", "E"])
        #expect(shown.firstDayEndsBefore == 2)
        let ben = UpNextStudentFilter.list(Self.list, only: Self.ben)
        #expect(ben.rows.map(\.lessonName) == ["B", "C", "D"])
        #expect(ben.firstDayEndsBefore == 2)
    }

    @Test("The choices are the children on the list, by name")
    func choices() {
        #expect(UpNextStudentFilter.children(in: Self.list).map(\.name) == ["Ava A", "Ben B"])
    }

    @Test("A drag while filtered moves the same lesson on the whole list")
    func dragWhileFiltered() throws {
        let shown = UpNextStudentFilter.indexes(of: Self.ava, in: Self.list) // [0, 2, 4]
        // E dropped above A: above A on the whole list.
        let up = try #require(UpNextStudentFilter.wholeListMove(from: [2], to: 0, shown: shown))
        #expect(up.source == [4])
        #expect(up.destination == 0)
        // A dropped at the end: just below E.
        let down = try #require(UpNextStudentFilter.wholeListMove(from: [0], to: 3, shown: shown))
        #expect(down.source == [0])
        #expect(down.destination == 5)
        let tokens = Self.list.rows.map(\.token)
        let moved = UpNextListOrder.move(tokens, from: up.source, to: up.destination, pins: [])
        #expect(moved.map(\.lessonID) == ["E", "A", "B", "C", "D"])
    }
}
