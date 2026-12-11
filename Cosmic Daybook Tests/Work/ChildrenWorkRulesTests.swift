import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// The Work page's rules (2026-12-10): what each button logs, which open work
// is old, the chips and groups, and the new longer-work kinds and stages.
// Plan: docs/Plans/Plan - Work page.md
@Suite("Children Work Rules")
@MainActor
struct ChildrenWorkRulesTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    // MARK: - Buttons

    @Test("The three buttons log Finished, Keep Practicing and Incomplete")
    func buttonsMapToStatuses() {
        #expect(ChildrenWorkRules.Action.done.status == .done)
        #expect(ChildrenWorkRules.Action.keepPracticing.status == .keepPracticing)
        #expect(ChildrenWorkRules.Action.setAside.status == .incomplete)
        #expect(ChildrenWorkRules.Action.allCases.map(\.title) == ["Done", "Keep practicing", "Set aside"])
        // Each one closes the work, so it leaves the page and the banner.
        #expect(ChildrenWorkRules.Action.allCases.allSatisfy { $0.status.isClosed })
    }

    @Test("A button logged on a row closes it, and Undo reopens it")
    func loggingAButtonClosesAndUndoReopens() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Golden Beads", area: "Math")
        let work = CDWorkModel(context: context)
        work.studentID = UUID().uuidString
        work.lessonID = try #require(lesson.id).uuidString
        work.kind = .practiceLesson
        #expect(CoreDataTestHelpers.save(context))

        let receipt = try WorkLogService.log(
            [.init(work: work, status: ChildrenWorkRules.Action.setAside.status)], context: context
        )
        #expect(work.status == .incomplete)
        try WorkLogService.undo(receipt.token, context: context)
        #expect(work.status == .active)
    }

    // MARK: - Old work

    @Test("The cutoff is November 1 of the school year in progress")
    func cutoffIsNovemberFirstOfTheSchoolYear() throws {
        let december = ChildrenWorkRules.oldCutoff(now: try day(2026, 12, 10), calendar: calendar)
        let parts = calendar.dateComponents([.year, .month, .day], from: december)
        #expect(parts == DateComponents(year: 2026, month: 11, day: 1))
        let march = ChildrenWorkRules.oldCutoff(now: try day(2027, 3, 2), calendar: calendar)
        #expect(calendar.component(.year, from: march) == 2026)
        // Before this school year's November 1, nothing is old: work given
        // this week must never be set aside with the old.
        let september = ChildrenWorkRules.oldCutoff(now: try day(2026, 9, 2), calendar: calendar)
        #expect(!ChildrenWorkRules.isOld(givenOn: try day(2026, 9, 1), cutoff: september))
        #expect(september == .distantPast)
    }

    @Test("Old goes by the day the work was given, never its due date")
    func oldGoesByGivenDay() throws {
        let cutoff = ChildrenWorkRules.oldCutoff(now: try day(2026, 12, 10), calendar: calendar)
        let october = try day(2026, 10, 20)
        let november = try day(2026, 11, 3)

        #expect(ChildrenWorkRules.givenOn(assignedAt: october, createdAt: november) == october)
        #expect(ChildrenWorkRules.givenOn(assignedAt: nil, createdAt: november) == november)
        #expect(ChildrenWorkRules.isOld(givenOn: october, cutoff: cutoff))
        #expect(!ChildrenWorkRules.isOld(givenOn: november, cutoff: cutoff))
        #expect(!ChildrenWorkRules.isOld(givenOn: nil, cutoff: cutoff))
    }

    @Test("The banner names September and October, else before November")
    func bannerWords() throws {
        let sep = try day(2026, 9, 14)
        let oct = try day(2026, 10, 2)
        let aug = try day(2026, 8, 28)
        #expect(ChildrenWorkRules.bannerText(givenOn: [sep, oct], calendar: calendar)
            == "2 items from September and October are still open")
        #expect(ChildrenWorkRules.bannerText(givenOn: [oct], calendar: calendar)
            == "1 item from September and October is still open")
        #expect(ChildrenWorkRules.bannerText(givenOn: [aug, oct], calendar: calendar)
            == "2 items from before November are still open")
        #expect(ChildrenWorkRules.startedLine(givenOn: oct, calendar: calendar) == "Started in October")
    }

    // MARK: - Chips and groups

    @Test("Chips and groups sort every kind, and untagged work is Practice")
    func chipsAndGroups() {
        #expect(ChildrenWorkRules.Filter.allCases.map(\.title)
            == ["All", "Practice", "Follow-up", "Reports", "Projects", "Book club"])
        #expect(ChildrenWorkRules.Filter.practice.matches(nil))
        #expect(ChildrenWorkRules.Filter.projects.matches(.research))
        #expect(ChildrenWorkRules.Filter.bookClub.matches(.bookClub))
        #expect(!ChildrenWorkRules.Filter.reports.matches(.bookClub))
        #expect(ChildrenWorkRules.Group(kind: .followUpAssignment) == .afterLessons)
        #expect(ChildrenWorkRules.Group(kind: nil) == .afterLessons)
        for kind in [WorkKind.report, .research, .bookClub] {
            #expect(ChildrenWorkRules.Group(kind: kind) == .longerWork)
        }
        #expect(ChildrenWorkRules.tag(for: .research) == "Project")
    }

    // MARK: - Book club and stages

    @Test("Book club is a kind of its own that older builds read as nothing")
    func bookClubKind() {
        #expect(WorkKind(rawValue: "bookClub") == .bookClub)
        #expect(WorkKind.bookClub.displayName == "Book Club")
        #expect(WorkKind(rawValue: "somethingNewer") == nil)
    }

    @Test("Each kind of longer work has its own stages")
    func stagesByKind() {
        #expect(ReportStages.stageTitles(for: .report) == ["Topic", "Research", "Writing", "Ready", "Presented"])
        #expect(ReportStages.stageTitles(for: .research) == ["Plan", "Working", "Ready", "Shared"])
        #expect(ReportStages.stageTitles(for: .bookClub) == ["Read to the page", "Written response", "Met"])
        #expect(ReportStages.stageTitles(for: .practiceLesson) == nil)
        #expect(!ReportStages.hasStages(.followUpAssignment))
    }

    @Test("A new book club makes a linked copy for each child, at its first stage, meeting on its date")
    func startLongerWorkLinksCopies() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let meets = try day(2026, 12, 15)
        let children = [UUID(), UUID(), UUID()]
        let copies = ReportStages.startLongerWork(
            kind: .bookClub, title: "  Charlotte's Web ", studentIDs: children, dueAt: meets, context: context
        )
        #expect(CoreDataTestHelpers.save(context))

        #expect(copies.count == 3)
        #expect(Set(copies.compactMap(\.assignmentID)).count == 1)
        for copy in copies {
            #expect(copy.kind == .bookClub)
            #expect(copy.title == "Charlotte's Web")
            #expect(copy.lessonID.isEmpty)
            #expect(copy.dueAt == AppCalendar.startOfDay(meets))
            #expect(ReportStages.titles(of: copy) == ReportStages.bookClubTitles)
            #expect(ReportStages.stageName(of: copy) == "Read to the page")
        }
        #expect(WorkGrouping.group(containing: copies[0], in: context).members.count == 3)
    }

    @Test("A project's last stage closes every copy as Finished")
    func projectLastStageCloses() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let copies = ReportStages.startLongerWork(
            kind: .research, title: "Volcanoes", studentIDs: [UUID(), UUID()], dueAt: nil, context: context
        )
        #expect(CoreDataTestHelpers.save(context))

        #expect(ReportStages.setStage(3, of: copies[0], context: context))
        #expect(copies.allSatisfy { $0.status == .done })
        #expect(ReportStages.stageName(of: copies[1]) == "Shared")
    }

    @Test("Practice work isn't started as longer work")
    func practiceIsNotLongerWork() throws {
        let context = try CoreDataTestHelpers.makeContext()
        #expect(ReportStages.startLongerWork(
            kind: .practiceLesson, title: "Beads", studentIDs: [UUID()], dueAt: nil, context: context
        ).isEmpty)
    }
}
