// ReportStages+Start.swift
// Starting a report from a meeting: one copy for each child writing it,
// linked to each other the way Quick New Work links them, at Topic.

import CoreData
import Foundation

extension ReportStages {

    /// The lessons a report can come from: those whose work is a report by
    /// default, and those named as reports ("Research Report", "Book
    /// Report: New"), by name.
    static func reportLessons(in context: NSManagedObjectContext) -> [CDLesson] {
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(
            format: "defaultWorkKindRaw == %@ OR name CONTAINS[cd] %@", WorkKind.report.rawValue, "report"
        )
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDLesson.name, ascending: true)]
        return context.safeFetch(request).filter { !$0.name.trimmed().isEmpty }
    }

    /// Makes the report for each child, the first one owning the first copy,
    /// with the five stages and linked to each other. Doesn't save; throws
    /// when a child has left the class.
    @discardableResult
    static func startReport(
        title: String, studentIDs: [UUID], lessonID: UUID, context: NSManagedObjectContext
    ) throws -> [CDWorkModel] {
        let repository = WorkRepository(context: context)
        var created: [CDWorkModel] = []
        for studentID in studentIDs {
            let work = try repository.createWork(
                studentID: studentID, lessonID: lessonID, title: title.trimmed(), kind: .report,
                saveImmediately: false
            )
            addStandardSteps(to: work, context: context)
            created.append(work)
        }
        // One assignment given to a group: the copies name each other and
        // share an assignment id, as work from New Work does.
        WorkAssignmentService.link(created, in: context)
        return created
    }

    /// Starts a report, project or book club from the Work page's "+ New"
    /// sheet (plan "Work page", 2026-12-10): one copy for each child, at the
    /// kind's first stage, due (or meeting) on `dueAt`, linked to each other
    /// when there are several. There is no lesson to come from, so the rows
    /// carry none (`lessonID` empty); they group by their shared
    /// `assignmentID`, never by lesson. Doesn't save.
    @discardableResult
    static func startLongerWork(
        kind: WorkKind, title: String, studentIDs: [UUID], dueAt: Date?, context: NSManagedObjectContext
    ) -> [CDWorkModel] {
        guard hasStages(kind) else { return [] }
        let trimmed = title.trimmed()
        let now = Date()
        var created: [CDWorkModel] = []
        var seen = Set<UUID>()
        for studentID in studentIDs where seen.insert(studentID).inserted {
            let work = CDWorkModel(context: context)
            work.title = trimmed
            work.kind = kind
            work.status = .active
            work.createdAt = now
            work.assignedAt = now
            work.dueAt = dueAt.map { AppCalendar.startOfDay($0) }
            work.studentID = studentID.uuidString
            work.lessonID = ""
            work.assignmentID = work.id?.uuidString
            work.isSharedRow = false
            let participant = CDWorkParticipantEntity(context: context)
            participant.id = UUID()
            participant.studentID = studentID.uuidString
            participant.work = work
            addStandardSteps(to: work, context: context)
            created.append(work)
        }
        WorkAssignmentService.link(created, in: context)
        return created
    }
}
