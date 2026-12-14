import Foundation
import Testing
@testable import CosmicDaybook

/// Today's teal block for the teacher's time with the other class (plan
/// "Merged classes add-on"): which lessons sit inside it, and the Schedule
/// row it stands for.
@MainActor
@Suite("Today: Merged classes block")
struct TodayMergedClassBlockTests {
    private let window = MergedClassWindow(start: 615, end: 660, title: "With the adolescents", fromTurn: false)
    private let baila = UUID().uuidString
    private let chaviva = UUID().uuidString
    private let dalia = UUID().uuidString

    private func lesson(_ children: [String], at minute: Int? = nil) -> TodayMergedClassBlock.Lesson {
        TodayMergedClassBlock.Lesson(id: UUID(), childIDs: children, startMinute: minute)
    }

    private func make(
        _ lessons: [TodayMergedClassBlock.Lesson], isOn: Bool = true, joiners: Set<String> = []
    ) -> [TodayMergedClassBlock] {
        TodayMergedClassBlock.make(
            isOn: isOn, windows: [window], lessons: lessons,
            otherClassIDs: [baila, chaviva], joinsSometimes: joiners
        )
    }

    @Test func blockGathersOtherClassLessons() throws {
        let group = lesson([baila, chaviva])
        let blocks = make([group])
        let block = try #require(blocks.first)
        #expect(block.heading == "With the adolescents 10:15–11:00")
        #expect(block.half == .morning)
        #expect(block.lessonIDs == [group.id])
    }

    @Test func joinerLessonInside() throws {
        let group = lesson([baila, dalia])
        let block = try #require(make([group], joiners: [dalia]).first)
        #expect(block.lessonIDs.contains(group.id))
    }

    @Test func mixedLessonWithoutJoinerOutside() throws {
        let mixed = lesson([baila, chaviva, dalia])
        let upperOnly = lesson([dalia])
        let block = try #require(make([mixed, upperOnly]).first)
        #expect(block.lessonIDs.isEmpty)
    }

    @Test func setTimeOutsideTheTimeStaysOutside() throws {
        let early = lesson([baila], at: 8 * 60 + 45)
        let inside = lesson([chaviva], at: 630)
        let block = try #require(make([early, inside]).first)
        #expect(block.lessonIDs == [inside.id])
    }

    @Test func offNoBlock() {
        #expect(make([lesson([baila])], isOn: false).isEmpty)
        #expect(TodayMergedClassBlock.make(
            isOn: true, windows: [], lessons: [lesson([baila])], otherClassIDs: [baila], joinsSometimes: []
        ).isEmpty)
    }

    @Test func emptyBlockStillShows() throws {
        let block = try #require(make([]).first)
        #expect(block.lessonIDs.isEmpty)
    }

    @Test func scheduleRowHiddenUnderBlock() throws {
        let room = TimetableLaneSnapshot(name: "Adolescent room", kind: .room)
        let ourClass = TimetableLaneSnapshot(name: "Our class", kind: .room)
        func row(_ lane: TimetableLaneSnapshot, _ minute: Int) -> TodayScheduleRows.Row {
            TodayScheduleRows.Row(
                id: UUID().uuidString, time: nil, title: "Block", detail: nil, lane: lane, mark: nil,
                startMinute: minute
            )
        }
        let turn = row(room, 615)
        let lunch = row(ourClass, 690)
        let laterInRoom = row(room, 780)
        let blocks = make([])
        let kept = TodayMergedClassBlock.hidingTurns(
            [turn, lunch, laterInRoom], blocks: blocks, turnRooms: [room.id]
        )
        #expect(kept.map(\.id) == [lunch.id, laterInRoom.id])
        #expect(TodayMergedClassBlock.hidingTurns([turn], blocks: [], turnRooms: [room.id]).count == 1)
    }
}
