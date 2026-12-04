import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// A small notebook laid out like the Sample Class, with a pair of duplicate
/// lessons — Long division filed twice in Math — and every kind of record
/// the library census counts pointing at the twin to retire, some at both:
/// presentations, plans (given, scheduled, an Inbox draft), a work with a
/// second child and two check-ins, notes for a child and for the class,
/// year-plan entries, recall checks, a planning suggestion, a Going Out
/// trip, a sample work, a lesson file (starred), a parsha tie, other
/// lessons' links (one from the kept twin itself), a story, a resource, a
/// project template and week, an old track step, and Up next's marks. Never
/// the real notebook.
@MainActor
struct LibraryCleanUpFixture {
    static let maya = "0A0A0A0A-0000-4000-8000-0000000000A1"
    static let ben = "0B0B0B0B-0000-4000-8000-0000000000B2"
    static let cleo = "0C0C0C0C-0000-4000-8000-0000000000C3"
    static let day = "2026-11-30"

    let context: NSManagedObjectContext
    let ledger: UpNextLedger
    let retired: CDLesson
    let kept: CDLesson
    let other: CDLesson
    let technique: CDLesson

    var retiredID: String { retired.id?.uuidString ?? "" }
    var keptID: String { kept.id?.uuidString ?? "" }
    var pair: LibraryCleanUp.Pair { LibraryCleanUp.Pair(retired: retiredID, kept: keptID) }

    static func make(in context: NSManagedObjectContext? = nil) throws -> LibraryCleanUpFixture {
        let context = try context ?? CoreDataTestHelpers.makeContext()
        for (id, first, last) in [(maya, "Maya", "Stone"), (ben, "Ben", "Avery"), (cleo, "Cleo", "Park")] {
            let student = CoreDataTestHelpers.seedStudent(in: context, firstName: first, lastName: last)
            student.id = UUID(uuidString: id)
        }
        let retired = lesson("Long division", "Math", "Division", in: context)
        let kept = lesson("Long division", "Math", "Operations", in: context)
        let other = lesson("Checking division", "Math", "Operations", in: context)
        let technique = lesson("Flood picture", "Art", "Painting", in: context)
        var fixture = LibraryCleanUpFixture(
            context: context, ledger: .inMemory(), retired: retired, kept: kept, other: other, technique: technique
        )
        try fixture.addChildrenRecords()
        try fixture.addLessonParts()
        fixture.addLinks()
        fixture.addLedgerMarks()
        #expect(CoreDataTestHelpers.save(context))
        return fixture
    }

    private static func lesson(_ name: String, _ area: String, _ sequence: String,
                               in context: NSManagedObjectContext) -> CDLesson {
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: name, area: area, sequence: sequence)
        lesson.id = UUID()
        StrandService.assign(lesson)
        return lesson
    }

    @discardableResult
    func insert(_ entity: String, _ values: [String: Any]) -> NSManagedObject {
        let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
        row.setValue(UUID(), forKey: "id")
        for (key, value) in values { row.setValue(value, forKey: key) }
        return row
    }

    static func date(_ iso: String) throws -> Date { try CoreDataTestHelpers.day(iso) }

    // MARK: - Records

    private mutating func addChildrenRecords() throws {
        let r = retiredID, k = keptID
        let given = try Self.date("2026-10-01")
        insert("LessonPresentation", ["lessonID": r, "studentID": Self.maya, "stateRaw": "presented",
                                      "presentedAt": given])
        insert("LessonPresentation", ["lessonID": k, "studentID": Self.maya, "stateRaw": "mastered",
                                      "presentedAt": try Self.date("2026-09-01")])
        insert("LessonPresentation", ["lessonID": r.lowercased(), "studentID": Self.ben, "stateRaw": "presented",
                                      "presentedAt": given])

        let givenPlan = insert("LessonAssignment", ["lessonID": r, "stateRaw": "presented", "presentedAt": given])
        (givenPlan as? CDLessonAssignment)?.studentIDs = [Self.maya, Self.ben]
        let scheduled = insert("LessonAssignment", ["lessonID": k, "stateRaw": "scheduled",
                                                    "scheduledFor": try Self.date("2026-12-07")])
        (scheduled as? CDLessonAssignment)?.studentIDs = [Self.cleo]
        // Dated as the app dates them, so a backup's copy carries the same dates.
        let made = try Self.date("2026-11-20")
        let draft = insert("LessonAssignment", ["lessonID": r, "stateRaw": "draft", "createdAt": made])
        (draft as? CDLessonAssignment)?.studentIDs = [Self.cleo]

        let work = insert("WorkModel", ["lessonID": r, "studentID": Self.maya, "statusRaw": "active",
                                        "assignedAt": given])
        insert("WorkParticipantEntity", ["studentID": Self.ben, "work": work])
        for (offset, status) in ["Completed", "Scheduled"].enumerated() {
            insert("WorkCheckIn", ["work": work, "workID": (work.value(forKey: "id") as? UUID)?.uuidString ?? "",
                                   "statusRaw": status, "date": try Self.date("2026-10-0\(offset + 2)")])
        }

        let note = insert("Note", ["lessonID": r, "body": "Carried the remainder alone.", "createdAt": made])
            as? CDNote
        note?.scope = .student(try #require(UUID(uuidString: Self.maya)))
        let classNote = insert("Note", ["lessonID": r, "body": "Whole class watched.", "createdAt": made])
            as? CDNote
        classNote?.scope = .all

        insert("YearPlanEntry", ["lessonID": r, "studentID": Self.maya, "statusRaw": "planned",
                                 "plannedDate": try Self.date("2026-12-14")])
        insert("YearPlanEntry", ["lessonID": k, "studentID": Self.ben, "statusRaw": "planned",
                                 "plannedDate": try Self.date("2026-12-14")])
        insert("YearPlanEntry", ["lessonID": k, "studentID": Self.cleo, "statusRaw": "planned",
                                 "plannedDate": try Self.date("2026-12-14")])

        insert("LessonRecallCheck", ["lessonID": r, "studentID": Self.maya, "outcomeRaw": "retained",
                                     "checkedAt": try Self.date("2026-11-02"),
                                     "coveredByLessonID": other.id?.uuidString ?? ""])
        insert("LessonRecallCheck", ["lessonID": other.id?.uuidString ?? "", "studentID": Self.ben,
                                     "outcomeRaw": "forgotten", "checkedAt": try Self.date("2026-11-03"),
                                     "coveredByLessonID": r])

        let suggestion = insert("PlanningRecommendation", [
            "lessonID": r, "decisionRaw": "accepted", "planningSessionID": UUID().uuidString,
            "depthLevel": PlanningDepth.quick.rawValue, "createdAt": made
        ])
        (suggestion as? CDPlanningRecommendation)?.studentIDs = [Self.ben, Self.cleo]

        let links = "\(r),\(other.id?.uuidString ?? "")"
        let trip = insert("GoingOut", ["title": "Bank visit", "curriculumLinkIDs": links, "statusRaw": "proposed"])
            as? CDGoingOut
        trip?.studentIDsArray = [Self.maya]
    }

    private mutating func addLessonParts() throws {
        insert("SampleWork", ["title": "Division problems", "lesson": retired])
        let file = insert("LessonAttachment", ["fileName": "Division.pdf", "lesson": retired])
        retired.primaryAttachmentID = (file.value(forKey: "id") as? UUID)?.uuidString
        retired.parshaKey = "noach"
        insert("ParshaConnection", ["key": "noach", "kind": "parsha", "lesson": retired])
        retired.albumID = "math-album"
        retired.albumPageIndex = 12
        if context.persistentStoreCoordinator?.managedObjectModel.entitiesByName["TrackStep"] != nil {
            insert("TrackStep", ["lessonTemplateID": try #require(retired.id)])
        }
    }

    private mutating func addLinks() {
        let r = retiredID, k = keptID, o = other.id?.uuidString ?? ""
        other.prerequisiteLessonIDs = r
        kept.prerequisiteLessonIDs = "\(o),\(r)"
        other.relatedLessonIDs = "\(k),\(r)"
        other.parentStoryID = r
        technique.derivedFromLessonID = r
        insert("Resource", ["title": "Division board guide", "linkedLessonIDs": "\(r),\(o)"])
        insert("Story", ["title": "The fair share", "relatedLessonIDsRaw": "\(r),\(k)",
                         "relatedLessonReasonsJSON": "{\"\(r)\":\"sharing equally\"}"])
        insert("ProjectAssignmentTemplate", ["title": "Division report", "defaultLinkedLessonID": r])
        insert("ProjectTemplateWeek", ["linkedLessonIDsJSON": "[\"\(r)\",\"\(o)\"]"])
    }

    private mutating func addLedgerMarks() {
        let r = retiredID, k = keptID
        ledger.write(UpNextLedger.notReadyKey(Self.maya), ["\(r)|\(Self.day)", "\(k)|\(Self.day)"])
        ledger.write(UpNextLedger.notReadyKey(Self.cleo), ["\(r)|2026-11-24"])
        ledger.write(UpNextLedger.heldKey, ["\(Self.day)#\(Self.ben)|\(r)"])
        ledger.write(UpNextLedger.postponedKey, ["\(Self.day)#\(r)|\(Self.ben),\(Self.cleo)"])
        let operations = StrandService.stableID(area: "Math", name: "Operations")?.uuidString ?? ""
        StrandPickStore.set(strandIDs: [operations], subject: .math, studentID: Self.maya, in: context)
    }

    // MARK: - Reading

    func census() -> LibraryCensus { LibraryCleanUp.census(in: context, ledger: ledger) }

    func lesson(_ id: String) -> CDLesson? { UUID(uuidString: id).flatMap { context.object(CDLesson.self, id: $0) } }
}
