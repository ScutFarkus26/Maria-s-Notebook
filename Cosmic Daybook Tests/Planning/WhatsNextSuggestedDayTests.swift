// WhatsNextSuggestedDayTests.swift
// What comes next proposes Up next's day for a lesson not on a day yet,
// keeping the group together (`LessonWhatsNext.groupDay`).

import Foundation
import Testing
@testable import CosmicDaybook

@Suite("What comes next: Up next's proposed day")
@MainActor
struct WhatsNextSuggestedDayTests {

    private let monday = AppCalendar.startOfDay(Date(timeIntervalSince1970: 1_797_638_400))
    private func day(_ offset: Int) -> Date {
        AppCalendar.shared.date(byAdding: .day, value: offset, to: monday) ?? monday
    }

    @Test("The day holding most of the group wins")
    func mostOfTheGroup() throws {
        let kids = (0..<4).map { _ in UUID() }
        let days: [UUID: (day: Date, half: UpNextHalf)] = [
            kids[0]: (day(1), .morning), kids[1]: (day(2), .afternoon),
            kids[2]: (day(2), .afternoon), kids[3]: (day(2), .morning)
        ]
        let choice = try #require(LessonWhatsNext.groupDay(children: kids, days: days))
        #expect(choice.day == day(2))
        #expect(choice.half == .afternoon)
    }

    @Test("A tie goes to the earlier day; nobody placed means no suggestion")
    func tieAndNone() throws {
        let kids = [UUID(), UUID()]
        let days: [UUID: (day: Date, half: UpNextHalf)] = [kids[0]: (day(3), .morning), kids[1]: (day(1), .morning)]
        #expect(try #require(LessonWhatsNext.groupDay(children: kids, days: days)).day == day(1))
        #expect(LessonWhatsNext.groupDay(children: kids, days: [:]) == nil)
    }

    @Test("A suggestion shows as the day and sets the due day line")
    func shownDay() {
        var line = WhatsNextChild(id: UUID(), name: "Ava")
        #expect(line.shownDay == nil && !line.isSuggested)
        line.suggestedDay = day(2)
        #expect(line.shownDay == day(2) && line.isSuggested)
        line.day = day(3)
        #expect(line.shownDay == day(3) && !line.isSuggested)
    }
}
