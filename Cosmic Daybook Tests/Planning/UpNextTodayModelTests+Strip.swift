import CoreData
import Foundation
import SwiftUI
import Testing
@testable import CosmicDaybook

/// The Up next strip on Today's one lesson list: the day check reads Today's
/// lessons. ("Given or not?" became the end-of-day sweep, `LessonSweepTests`.)
extension UpNextTodayModelTests {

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

    @Test("Pictures: the strip's day check, at iPhone and Mac widths")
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

        // The day check's lines as Today's Needs you card draws them (plan
        // "Today in two halves": the strip folded into the card).
        var input = TodayNeedsYou.Input()
        input.dayCheckLines = fixture.model.dayCheckLines
        let strip = VStack(alignment: .leading, spacing: 14) {
            ForEach(TodayNeedsYou.rows(input)) { row in
                TodayNeedsYouRow(row: row) { _ in }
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
