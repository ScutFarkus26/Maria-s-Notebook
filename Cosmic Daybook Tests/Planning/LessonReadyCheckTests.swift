// LessonReadyCheckTests.swift
// The ready check's rules (plan "Giving a lesson", step 3): Ready / Almost /
// Not yet, the summary and reasons, the fold from nine children, the allowed
// exceptions, and the loader reading a strand from the notebook.

import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

@MainActor
struct LessonReadyCheckTests {

    private func work(open: Bool = true, neededFirst: Bool = false, followUp: Bool = false) -> ReadyCheckWork {
        ReadyCheckWork(
            id: UUID(), title: "Bead frame", isFollowUp: followUp, isOpen: open, isNeededFirst: neededFirst
        )
    }

    private func child(
        _ name: String, had: Bool = true, shaky: Bool = false, work: [ReadyCheckWork] = []
    ) -> ReadyCheckChild {
        var child = ReadyCheckChild(id: UUID().uuidString, name: name)
        child.previousLesson = "Addition"
        child.previousGivenOn = had ? Date() : nil
        child.shaky = shaky
        child.work = work
        return child
    }

    // MARK: - Rules

    @Test func readyWithNothingOpen() {
        #expect(child("Noa", work: [work(open: false)]).readiness(exempt: false) == .ready)
    }

    @Test func startOfStrandIsReady() {
        let first = ReadyCheckChild(id: "A", name: "Noa")
        #expect(first.hadPrevious)
        #expect(first.readiness(exempt: false) == .ready)
    }

    @Test func shakyIsAlmost() {
        let noa = child("Noa", shaky: true)
        #expect(noa.readiness(exempt: false) == .almost)
        #expect(noa.reason(exempt: false) == "Noa was shaky on Addition.")
    }

    @Test func openWorkNotNeededFirstIsAlmost() {
        let noa = child("Noa", work: [work(followUp: true)])
        #expect(noa.readiness(exempt: false) == .almost)
        #expect(noa.reason(exempt: false) == "Noa still has follow-up open.")
    }

    @Test func openNeededFirstIsNotYet() {
        let noa = child("Noa", work: [work(neededFirst: true)])
        #expect(noa.readiness(exempt: false) == .notYet)
        #expect(noa.reason(exempt: false) == "Noa's practice is needed first.")
    }

    @Test func missedLessonBeforeIsNotYet() {
        let noa = child("Noa", had: false)
        #expect(noa.readiness(exempt: false) == .notYet)
        #expect(noa.reason(exempt: false) == "Noa missed Addition (the lesson before).")
    }

    @Test func exemptIsAlwaysReady() {
        let noa = child("Noa", had: false, work: [work(neededFirst: true)])
        #expect(noa.readiness(exempt: true) == .ready)
        #expect(noa.reason(exempt: true) == nil)
    }

    // MARK: - The whole check

    @Test func summaryReasonsAndNotYet() {
        let check = LessonReadyCheck(children: [
            child("Avital", work: [work()]),
            child("Noa", work: [work(neededFirst: true)]),
            child("Leah"),
            child("Tova")
        ], exempt: false)
        #expect(check.summary == "2 of 4 ready")
        #expect(check.reasons == "Noa's practice is needed first. Avital still has practice open.")
        #expect(check.notYet.map(\.name) == ["Noa"])
        #expect(check.exceptions.map(\.name) == ["Noa", "Avital"])
        #expect(!check.folds)
    }

    @Test func reasonsGroupChildrenOnePerSentence() {
        let none = LessonReadyCheck(children: [
            child("Noa A", had: false), child("Etty K", had: false), child("Leshem P", had: false)
        ], exempt: false)
        #expect(none.reasons == "None have had Addition (the lesson before).")
        #expect(none.everyoneMissedPrevious)

        let some = LessonReadyCheck(children: [
            child("Noa A", had: false), child("Etty K", had: false),
            child("Leshem P", work: [work(neededFirst: true)]), child("Zahava W", work: [work(neededFirst: true)]),
            child("Tova")
        ], exempt: false)
        #expect(some.reasons == "Noa A and Etty K missed Addition (the lesson before). "
            + "Leshem P and Zahava W have practice that's needed first.")
        #expect(!some.everyoneMissedPrevious)
    }

    @Test func foldsFromNineChildren() {
        let eight = LessonReadyCheck(children: (1...8).map { child("C\($0)") }, exempt: false)
        let nine = LessonReadyCheck(children: (1...9).map { child("C\($0)") }, exempt: false)
        #expect(!eight.folds)
        #expect(nine.folds)
    }

    // MARK: - Reading the notebook

    @Test func loadReadsTheStrand() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Addition", area: "Math", sequence: "Beads")
        first.orderInSequence = 0
        let second = CoreDataTestHelpers.seedLesson(in: context, name: "Subtraction", area: "Math", sequence: "Beads")
        second.orderInSequence = 1
        let noa = CoreDataTestHelpers.seedStudent(in: context, firstName: "Noa", level: .upper)
        let avital = CoreDataTestHelpers.seedStudent(in: context, firstName: "Avital", level: .upper)
        let leah = CoreDataTestHelpers.seedStudent(in: context, firstName: "Leah", level: .upper)
        let firstID = try #require(first.id)
        let noaID = try #require(noa.id)
        let avitalID = try #require(avital.id)
        let leahID = try #require(leah.id)

        // Noa and Avital had Addition; Leah didn't.
        _ = PresentationFactory.makePresented(
            lesson: first, students: [noa, avital], presentedAt: try CoreDataTestHelpers.day("2026-12-01"),
            context: context
        )
        // Avital's practice on it is open and needed first.
        let practice = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "Bead frame", studentID: avitalID, lessonID: firstID
        )
        practice.kind = .practiceLesson
        practice.status = .active
        practice.isNeededFirst = true
        try context.save()

        // Noa was shaky on it.
        UpNextLedger.synced.withRecords(in: context)
            .setUnderstanding(.shaky, childID: noaID.uuidString, lessonID: firstID.uuidString, on: Date())

        let names = [noaID: "Noa", avitalID: "Avital", leahID: "Leah"]
        let check = LessonReadyCheck.load(
            lesson: second, childIDs: [noaID, avitalID, leahID], names: { names[$0] ?? "" },
            lessons: [first, second], context: context
        )

        let byName = Dictionary(uniqueKeysWithValues: check.children.map { ($0.name, $0) })
        #expect(!check.exempt)
        #expect(byName["Noa"]?.readiness(exempt: false) == .almost)
        #expect(byName["Avital"]?.readiness(exempt: false) == .notYet)
        #expect(byName["Avital"]?.work.first?.title == "Bead frame")
        #expect(byName["Leah"]?.readiness(exempt: false) == .notYet)
        #expect(byName["Leah"]?.previousLesson == "Addition")
        #expect(check.summary == "0 of 3 ready")
    }

    @Test func oneChildIsExempt() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Addition", area: "Math", sequence: "Beads")
        first.orderInSequence = 0
        let second = CoreDataTestHelpers.seedLesson(in: context, name: "Subtraction", area: "Math", sequence: "Beads")
        second.orderInSequence = 1
        let noa = CoreDataTestHelpers.seedStudent(in: context, firstName: "Noa", level: .upper)
        try context.save()
        let check = LessonReadyCheck.load(
            lesson: second, childIDs: [try #require(noa.id)], names: { _ in "Noa" },
            lessons: [first, second], context: context
        )
        #expect(check.exempt)
        #expect(check.summary == "1 of 1 ready")
    }

    /// A group of the other class in one of its subjects skips the warnings
    /// only while the Merged classes add-on is on.
    @Test func otherClassGroupExemptOnlyWhenOn() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Ratios", area: "Math", sequence: "Algebra")
        first.orderInSequence = 0
        let second = CoreDataTestHelpers.seedLesson(in: context, name: "Rates", area: "Math", sequence: "Algebra")
        second.orderInSequence = 1
        let story = CoreDataTestHelpers.seedLesson(in: context, name: "Nouns", area: "Language", sequence: "Grammar")
        story.orderInSequence = 1
        let one = CoreDataTestHelpers.seedStudent(in: context, firstName: "Rina", level: .adolescent)
        let two = CoreDataTestHelpers.seedStudent(in: context, firstName: "Shira", level: .adolescent)
        let upper = CoreDataTestHelpers.seedStudent(in: context, firstName: "Noa", level: .upper)
        try context.save()
        let pair = [try #require(one.id), try #require(two.id)]
        let upperID = try #require(upper.id)
        let turnedOn = MergedClassesResolved(isOn: true, settings: .standard)

        func exempt(_ lesson: CDLesson, _ ids: [UUID], _ addOn: MergedClassesResolved) -> Bool {
            LessonReadyCheck.load(
                lesson: lesson, childIDs: ids, names: { _ in "" }, lessons: [first, second, story],
                context: context, mergedClasses: addOn
            ).exempt
        }
        #expect(exempt(second, pair, turnedOn), "on, Math, adolescents only")
        #expect(!exempt(second, pair, .off), "off: the usual warnings")
        #expect(!exempt(story, pair, turnedOn), "Language isn't one of their subjects")
        #expect(!exempt(second, pair + [upperID], turnedOn), "an upper child in the group")
    }
}
