// ClassGridStrandPicks.swift
// The By strand view's link to Up next (plan "Library essentials", Step 7):
// each child's current strand, read exactly as Up next reads it (her pick,
// else the strand of her latest lesson this school year while it has
// lessons left: `UpNextLoader.currentStrands`), and picking one from a cell,
// through the same ledger write as Today's strand picker and `set_strand`.
//
// Up next plans the upper elementary line only, so only those children have
// a current strand here; Up next's subjects are Math, Geometry, Language,
// Biology and Geography, with History filling a Biology or Geography slot.

import CoreData
import Foundation

enum ClassGridStrandPicks {

    /// Who in the class is on Up next's line, and each one's current
    /// strands in `area`.
    struct Current {
        /// Child → her current strand names in the area; empty when she has
        /// none in its subject. Children off the line are absent.
        var strands: [UUID: [String]] = [:]
        /// Children whose current strand in the subject is in another area.
        var elsewhere: Set<UUID> = []
    }

    /// The subjects a strand filed under `area` can fill: its own, or
    /// Biology and Geography for History. Empty when Up next doesn't plan it.
    static func subjects(forArea area: String) -> [UpNextSubject] {
        if let subject = UpNextSubject.subject(forArea: area) { return [subject] }
        return UpNextSubject.isHistory(area) ? [.geography, .biology] : []
    }

    /// The children's current strands in `area`, read as Up next reads them.
    static func current(
        area: String, in context: NSManagedObjectContext, ledger: UpNextLedger = .synced, today: Date = Date()
    ) -> Current {
        let subjects = subjects(forArea: area)
        guard !subjects.isEmpty else { return Current() }
        let loader = UpNextLoader(context: context, ledger: ledger)
        let students = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
        let line = students.filter { $0.level == .upper }.compactMap { $0.id?.uuidString }
        let library = loader.lineLibrary()
        let index = PresentationRecordIndex(students: Set(line), in: context)
        var given: [String: [String: [Date]]] = [:]
        for child in line {
            for (lessonID, detail) in index.givenByStudent[child] ?? [:] where library.lessons[lessonID] != nil {
                given[child, default: [:]][lessonID] = detail.days.map { AppCalendar.startOfDay($0) }
            }
        }
        let picks = loader.currentStrands(
            children: line, library: library, given: given, today: AppCalendar.startOfDay(today)
        )
        var result = Current()
        for child in line {
            guard let id = UUID(uuidString: child) else { continue }
            let mine = subjects.flatMap { picks[child]?[$0] ?? [] }
            let here = mine.filter { LessonRepository.sameFiling($0.area, area) }.map(\.sequence)
            result.strands[id] = here
            if here.isEmpty, !mine.isEmpty { result.elsewhere.insert(id) }
        }
        return result
    }

    /// Makes `strand` (in `area`) the child's one current strand in its
    /// subject, as Today's strand picker and `set_strand` do: the ledger's
    /// pick (records and the key-value copy), one save, and today's top-up
    /// when today is already written. A History strand fills the subject it
    /// already fills for her, else Geography (`set_strand`'s default).
    /// Returns a plain sentence, or nil when Up next doesn't plan the area.
    @discardableResult
    static func pick(
        strand: String, area: String, for studentID: UUID, name: String,
        in context: NSManagedObjectContext, ledger: UpNextLedger = .synced
    ) -> String? {
        let subjects = subjects(forArea: area)
        guard !subjects.isEmpty else { return nil }
        let child = studentID.uuidString
        let records = ledger.withPickRecords(in: context)
        let existing = records.strandPicks(for: child)
        let subject = subjects.first { subject in
            (existing[subject] ?? []).contains { LessonRepository.sameFiling($0.area, area) }
        } ?? subjects[0]
        records.setStrands([UpNextStrand(area: area, sequence: strand)], subject: subject, for: child)
        guard context.safeSave() else { return "Couldn't change \(name)'s strand. Try again." }
        let today = AppCalendar.startOfDay(Date())
        // `records`, not `ledger`: in the Sample Class the top-up goes to its own
        // ledger, never My Class's.
        if records.written(on: today) != nil { records.requestTopUp(on: today) }
        return "\(name) now follows \(strand) in \(subject.title)."
    }
}
