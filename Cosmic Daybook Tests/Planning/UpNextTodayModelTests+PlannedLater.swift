import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// MARK: - A lesson moved further out than the line reads (bug hunt 2026-12-15)

extension UpNextTodayModelTests {

    @Test("A lesson moved weeks out isn't planned again: her strand waits for it")
    func plannedLaterIsNotPlannedAgain() throws {
        let fixture = try seed()
        let ava = fixture.children[0]
        let avaID = try #require(ava.id)
        let later = try #require(AppCalendar.shared.date(byAdding: .day, value: 21, to: fixture.today))
        let moved = PresentationFactory.makeDraft(lesson: fixture.fractions[1], students: [ava], context: fixture.context)
        moved.schedule(onDay: later)
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)

        let onToday = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter {
            !$0.isDeleted && !$0.isPresented
                && $0.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true
        }
        #expect(!onToday.isEmpty, "the others still get theirs")
        #expect(!onToday.contains { $0.resolvedStudentIDs.contains(avaID) })
    }
}
