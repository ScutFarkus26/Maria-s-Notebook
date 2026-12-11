import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// The printed work list's line (plan "Work page", schema 29): practice whose
// lesson has a nickname and a practice line reads "<nickname>: <line>";
// anything else reads as the work's own title.
@Suite("Work print line")
@MainActor
struct WorkPrintLineTests {

    private func work(_ kind: WorkKind, title: String, in context: NSManagedObjectContext) -> CDWorkModel {
        let work = CDWorkModel(context: context)
        work.kind = kind
        work.title = title
        return work
    }

    @Test("Practice uses the lesson's nickname and practice line when it has both")
    func practiceUsesNickname() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Racks and Tubes Exercise 3C", area: "Math")
        lesson.nickname = "Racks and tubes"
        lesson.practiceLine = "do a problem and write down what you used."
        let line = WorkPrintLine.line(for: work(.practiceLesson, title: "Practice: Racks", in: context), lesson: lesson)
        #expect(line.bold == "Racks and tubes")
        #expect(line.rest == "do a problem and write down what you used.")
    }

    @Test("A follow-up, or a lesson missing either word, prints the work's title")
    func fallsBackToTitle() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Racks and Tubes", area: "Math")
        lesson.nickname = "Racks and tubes"
        lesson.practiceLine = "do a problem."
        let note = work(.followUpAssignment, title: "Write it up", in: context)
        let followUp = WorkPrintLine.line(for: note, lesson: lesson)
        #expect(followUp.bold == "Write it up")
        #expect(followUp.rest == nil)

        lesson.practiceLine = nil
        let division = work(.practiceLesson, title: "Long division", in: context)
        let practice = WorkPrintLine.line(for: division, lesson: lesson)
        #expect(practice.bold == "Long division")
        #expect(practice.rest == nil)
    }
}
