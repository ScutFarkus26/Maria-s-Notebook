import Testing
@testable import CosmicDaybook

@Suite("Up next calendar groups lane")
struct UpNextCalendarGroupsTests {

    private let names = ["A": "Toba K", "B": "Maya S", "C": "Maya R", "D": "Etty L", "E": "Lucy P"]

    @Test("The same group listed per child becomes one block naming everyone")
    func mergesOneGroup() {
        let groups = UpNextCalendarGroups.layout([
            UpNextBusy(start: 810, end: 840, title: "Kodesh", children: ["A"]),
            UpNextBusy(start: 810, end: 840, title: "Kodesh", children: ["D"])
        ])
        #expect(groups.count == 1)
        #expect(groups.first?.names(names) == ["Etty", "Toba"])
    }

    @Test("Two children with one first name keep their initials")
    func sameFirstName() {
        let group = UpNextCalendarGroup(title: "Book Club", start: 600, end: 645, children: ["B", "C", "E"])
        #expect(group.names(names) == ["Lucy", "Maya R", "Maya S"])
    }

    @Test("A child with no name known still counts, as \"A child\"")
    func unknownName() {
        let group = UpNextCalendarGroup(title: "Kodesh group", start: 810, end: 840, children: ["A", "Z"])
        #expect(group.names(names) == ["A child", "Toba"])
    }

    @Test("Groups at the same time stay apart: each later box goes just below the one before")
    func stacked() {
        let groups = UpNextCalendarGroups.layout([
            UpNextBusy(start: 820, end: 860, title: "Book Club", children: ["B"]),
            UpNextBusy(start: 810, end: 840, title: "Kodesh", children: ["A"])
        ])
        #expect(groups.map(\.title) == ["Kodesh", "Book Club"])
        // Kodesh at 0, 60 tall; Book Club's time is 15 but it waits below.
        #expect(UpNextCalendarGroups.stackedTops(times: [0, 15], heights: [60, 40]) == [0, 62])
        // A later group past the first keeps its own time.
        #expect(UpNextCalendarGroups.stackedTops(times: [0, 90], heights: [60, 40]) == [0, 90])
    }

    @Test("Groups are drawn inside the school day; a not-available half isn't a group")
    func clampedToTheDay() {
        let groups = UpNextCalendarGroups.layout([
            UpNextBusy(start: 0, end: 720, title: "not available", children: ["A"]),
            UpNextBusy(start: 600, end: 640, title: "Kodesh", children: ["B"]),
            UpNextBusy(start: 810, end: 1440, title: "leaving early", children: ["C"])
        ], within: 525...915)
        #expect(groups.map(\.title) == ["Kodesh", "leaving early"])
        #expect(groups.last?.end == 915)
        #expect(groups.first?.start == 600)
    }
}
