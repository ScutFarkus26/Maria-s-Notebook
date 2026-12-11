import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next running list", step 3: what Start does with who is here.
@Suite("Up next: Start")
@MainActor
struct UpNextStartAnswersTests {

    private let maya = UUID()
    private let theo = UUID()

    private func children(absent: Set<UUID> = []) -> [UpNextRecordChild] {
        [(maya, "Maya S"), (theo, "Theo R")].map { id, name in
            UpNextRecordChild(id: id.uuidString, name: name, checkFirst: nil, isAbsent: absent.contains(id))
        }
    }

    @Test("Everyone here starts the lesson for everyone")
    func everyoneHere() {
        let answers = UpNextStartAnswers(children: children())
        #expect(answers.outcome(children()) == .start(without: []))
    }

    @Test("A child marked absent starts unticked, and the lesson is given without her by default")
    func absentChild() {
        let kids = children(absent: [maya])
        let answers = UpNextStartAnswers(children: kids)
        #expect(answers.here == [theo.uuidString])
        #expect(answers.outcome(kids) == .start(without: [maya]))
        #expect(UpNextStartAnswers.withoutTitle(answers.away(kids)) == "Give it without Maya S")
        #expect(UpNextStartAnswers.awayTitle(answers.away(kids)) == "Maya S isn't here")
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
        #expect(UpNextStartAnswers.awayTitle(answers.away(kids)) == "Maya S and Theo R aren't here")
    }
}
