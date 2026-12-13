import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plans "Up next running list", step 3, and "Giving a lesson", step 2: what
/// Start does with who is here, and when it asks at all.
@Suite("Up next: Start")
@MainActor
struct UpNextStartAnswersTests {

    private let maya = UUID()
    private let theo = UUID()
    private let context: NSManagedObjectContext

    init() throws {
        context = try CoreDataTestHelpers.makeContext()
    }

    /// An object id to stand for a plan or a work row.
    private func objectID() -> NSManagedObjectID { CDWorkModel(context: context).objectID }

    private func children(absent: Set<UUID> = [], practice: Bool = false) -> [UpNextRecordChild] {
        [(maya, "Maya S"), (theo, "Theo R")].map { id, name in
            var child = UpNextRecordChild(
                id: id.uuidString, name: name, checkFirst: nil, isAbsent: absent.contains(id)
            )
            if practice, id == maya {
                child.earlierPractice = [UpNextEarlierPractice(workObjectID: objectID(), title: "Bead frame")]
            }
            return child
        }
    }

    private func given(_ kids: [UpNextRecordChild]) -> UpNextGiven {
        UpNextGiven(
            planObjectID: objectID(), lessonID: UUID().uuidString, lessonName: "Long Division",
            header: nil, children: kids, card: nil, day: Date(), otherDay: nil
        )
    }

    @Test("Everyone here starts the lesson for everyone")
    func everyoneHere() {
        let answers = UpNextStartAnswers(children: children())
        #expect(answers.outcome(children()) == .start(without: [], laterToday: false))
    }

    @Test("With nothing to ask, Start is one tap; an absence, earlier practice or a ready check opens the sheet")
    func asks() {
        #expect(!UpNextStartAnswers.asks(given(children()), readyChecks: []))
        #expect(UpNextStartAnswers.asks(given(children(absent: [maya])), readyChecks: []))
        #expect(UpNextStartAnswers.asks(given(children(practice: true)), readyChecks: []))
        #expect(UpNextStartAnswers.asks(given(children()), readyChecks: ["Check Maya S is ready"]))
    }

    @Test("A child marked away starts unticked, and by default she gets it later today")
    func absentChild() {
        let kids = children(absent: [maya])
        var answers = UpNextStartAnswers(children: kids)
        #expect(answers.here == [theo.uuidString])
        #expect(answers.outcome(kids) == .start(without: [maya], laterToday: true))
        answers.choice = .nextSchoolDay
        #expect(answers.outcome(kids) == .start(without: [maya], laterToday: false))
        #expect(UpNextStartAnswers.awayTitle(answers.away(kids)) == "Maya S isn't available")
        #expect(UpNextStartAnswers.title(.laterToday, away: answers.away(kids))
            == "Give it without her, and give it to her later today")
    }

    @Test("Move the group sends the whole lesson on")
    func moveGroup() {
        let kids = children(absent: [maya])
        var answers = UpNextStartAnswers(children: kids)
        answers.choice = .moveGroup
        #expect(answers.outcome(kids) == .moveGroup)
    }

    @Test("Nobody here moves the lesson, whatever the choice")
    func nobodyHere() {
        let kids = children(absent: [maya, theo])
        let answers = UpNextStartAnswers(children: kids)
        #expect(answers.outcome(kids) == .moveGroup)
        #expect(UpNextStartAnswers.awayTitle(answers.away(kids)) == "Maya S and Theo R aren't available")
    }

    @Test("Give it now? names the day it was planned for")
    func giveNowMessage() {
        let calendar = AppCalendar.shared
        let today = calendar.startOfDay(for: Date())
        let later = calendar.date(byAdding: .day, value: 3, to: today) ?? today
        let name = later.formatted(.dateTime.weekday(.wide))
        #expect(LessonFlowStarts.giveNowMessage(planned: later, today: today)
            == "It's planned for \(name). This moves it into today and starts it. Up next fills \(name)'s place.")
        #expect(LessonFlowStarts.giveNowMessage(planned: nil, today: today)
            == "It isn't on a day yet. This puts it on today and starts it.")
    }
}
