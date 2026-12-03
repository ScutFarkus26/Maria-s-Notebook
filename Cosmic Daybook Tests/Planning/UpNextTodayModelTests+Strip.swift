import CoreData
import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// The Up next strip on Today's one lesson list: "Given or not?" records an
/// earlier day's plan only when Danny taps Given, on its planned day, and
/// touches no other plan; the day check reads Today's lessons.
extension UpNextTodayModelTests {

    @Test("Given or not? › Given records the plan on its planned day and changes no other plan")
    func answerGivenRecordsOnPlannedDay() throws {
        let fixture = try seed()
        let ava = fixture.children[0]
        let bea = fixture.children[1]
        let oldDay = try CoreDataTestHelpers.day("2026-11-25")
        let old = PresentationFactory.makeDraft(lesson: fixture.fractions[1], students: [ava], context: fixture.context)
        old.schedule(onDay: oldDay)
        let other = PresentationFactory.makeDraft(
            lesson: fixture.fractions[1], students: [bea], context: fixture.context
        )
        other.schedule(onDay: try CoreDataTestHelpers.day("2026-11-26"))
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)
        #expect(fixture.model.unrecordedItems.count == 2)
        let item = try #require(fixture.model.unrecordedItems.first { $0.objectID == old.objectID })

        try fixture.model.answerGiven(item, context: fixture.context, saveCoordinator: SaveCoordinator())

        #expect(old.isPresented)
        #expect(old.presentedAt.map { AppCalendar.shared.isDate($0, inSameDayAs: oldDay) } == true)
        #expect(old.resolvedStudentIDs == [try #require(ava.id)])
        // The other unrecorded plan is still waiting for its answer, untouched.
        #expect(!other.isPresented)
        #expect(other.state == .scheduled)
        #expect(other.resolvedStudentIDs == [try #require(bea.id)])
        #expect(!fixture.model.unrecordedItems.contains { $0.id == item.id })
        #expect(fixture.model.unrecordedItems.count == 1)
        #expect(fixture.model.message == "Fractions 2 recorded for \(UpNextWords.weekday(oldDay)).")
    }

    @Test("Nothing in Given or not? is answered by a refresh")
    func refreshAnswersNothing() throws {
        let fixture = try seed()
        let old = PresentationFactory.makeDraft(
            lesson: fixture.fractions[1], students: [fixture.children[0]], context: fixture.context
        )
        old.schedule(onDay: try CoreDataTestHelpers.day("2026-11-25"))
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)
        fixture.model.refresh(context: fixture.context, now: fixture.today)

        #expect(!old.isPresented)
        #expect(old.state == .scheduled)
        #expect(fixture.model.unrecordedItems.contains { $0.objectID == old.objectID })
    }

    @Test("The day check counts every lesson on Today's list against the limit")
    func dayCheckOverLimit() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let lessons = (0..<7).map { _ in
            let plan = PresentationFactory.makeDraft(
                lesson: fixture.fractions[2], students: [fixture.children[2]], context: fixture.context
            )
            plan.schedule(onDay: fixture.today)
            return plan
        }

        fixture.model.updateDayCheck(lessons: lessons, lessonName: { _ in "Fractions 3" }, name: { _ in "Cai U" })

        #expect(fixture.model.dayCheckLines.first == "7 lessons today, your limit is 6.")
    }

    @Test("The day check is empty while Up next is off")
    func dayCheckOff() {
        let model = UpNextTodayModel()
        model.updateDayCheck(lessons: [], lessonName: { _ in "" }, name: { _ in nil })
        #expect(model.dayCheckLines.isEmpty)
        #expect(model.unplacedLine == nil)
    }

    @Test("Pictures: the strip's Given or not? list and day check, at iPhone and Mac widths")
    func stripPictures() throws {
        let fixture = try seed()
        for (index, day) in ["2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27"].enumerated() {
            let old = PresentationFactory.makeDraft(
                lesson: fixture.fractions[1], students: [fixture.children[index % 3]], context: fixture.context
            )
            old.schedule(onDay: try CoreDataTestHelpers.day(day))
        }
        #expect(CoreDataTestHelpers.save(fixture.context))
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let morning = (0..<2).map { _ in
            let plan = PresentationFactory.makeDraft(
                lesson: fixture.fractions[2], students: [fixture.children[2]], context: fixture.context
            )
            plan.schedule(onDay: fixture.today)
            plan.setTime(hour: 9, minute: 30)
            return plan
        }
        fixture.model.updateDayCheck(
            lessons: morning, lessonName: { $0 === morning[0] ? "Fractions 3" : "Style" }, name: { _ in "Cai U" }
        )
        #expect(!fixture.model.dayCheckLines.isEmpty)

        let strip = VStack(alignment: .leading, spacing: 14) {
            UpNextGivenOrNot(model: fixture.model)
            ForEach(fixture.model.dayCheckLines, id: \.self) { line in
                UpNextBanner(text: line, tint: .red, button: nil) {}
            }
        }
        .padding(20)
        .environment(\.managedObjectContext, fixture.context)
        for scheme in [ColorScheme.light, .dark] {
            for (name, width) in [("one-list-strip-iphone", CGFloat(375)), ("one-list-strip-mac", 640)] {
                let png = try LessonTimePictures.save(strip, named: name, scheme: scheme, width: width)
                #expect((png?.count ?? 0) > 1_000)
            }
        }
    }
}
