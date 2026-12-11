import Foundation
import CoreData

/// Centralized service for common data queries with optional caching.
///
/// This consolidates common fetch patterns from across the codebase,
/// providing consistent error handling and optional caching for
/// frequently accessed data.
///
/// Usage:
/// ```swift
/// let service = DataQueryService(context: managedObjectContext)
/// let students = service.fetchAllStudents()
/// let lessons = service.fetchLessonsDictionary()
/// ```
final class DataQueryService {
    private let context: NSManagedObjectContext

    // MARK: - Caches

    private var studentsCache: [CDStudent]?
    private var lessonsCache: [UUID: CDLesson]?
    private var studentsByIDCache: [UUID: CDStudent]?

    // MARK: - Initialization

    init(context: NSManagedObjectContext) {
        self.context = context
    }

    // MARK: - Students

    /// Fetch all students, optionally leaving out withdrawn students.
    /// `excludeWithdrawn` defaults to `true` — the active roster is the usual caller intent.
    /// Pass `excludeWithdrawn: false` when you need to resolve historical references (e.g. work,
    /// notes, or meetings that reference a student who has since been withdrawn).
    ///
    /// `sortBy` asks the store for that order (`[]` is store order). A sorted read
    /// goes straight to the store — not through the cache and without its safety
    /// limit — so it returns exactly the rows a whole-table `CDFetchRequest` would;
    /// callers that only need membership leave it nil and share the cache.
    func fetchAllStudents(
        excludeWithdrawn: Bool = true, sortBy: [NSSortDescriptor]? = nil
    ) -> [CDStudent] {
        let students: [CDStudent]
        if let sortBy {
            let request = CDFetchRequest(CDStudent.self)
            request.sortDescriptors = sortBy
            students = context.safeFetch(request)
        } else if let cached = studentsCache {
            students = cached
        } else {
            // No row limit: a capped read dropped whoever came past it in
            // store order, with nothing to say so.
            let request = CDFetchRequest(CDStudent.self)
            students = context.safeFetch(request)
            studentsCache = students
        }

        return excludeWithdrawn ? students.filterEnrolled() : students
    }

    /// `day`'s attendance roll (`AttendanceRoster`): the children enrolled that
    /// day by their dates, plus anyone with a record that day.
    func fetchAttendanceRoll(on day: Date) -> [CDStudent] {
        let everyone = fetchAllStudents(excludeWithdrawn: false)
        let ids = AttendanceRoster.recordStudentIDs(on: day, in: context)
        return AttendanceRoster.students(on: day, from: everyone, recordStudentIDs: ids)
    }

    /// Fetch students by ID set.
    func fetchStudents(ids: Set<UUID>) -> [CDStudent] {
        guard !ids.isEmpty else { return [] }

        // Try to use cache if available
        if let cache = studentsByIDCache {
            return ids.compactMap { cache[$0] }
        }

        // Just these students, by id (a UUID attribute, so UUID arguments).
        let request = CDFetchRequest(CDStudent.self)
        request.predicate = NSPredicate(format: "id IN %@", Array(ids))
        return context.safeFetch(request)
    }

    /// Get students as a dictionary keyed by ID.
    func fetchStudentsDictionary() -> [UUID: CDStudent] {
        if let cached = studentsByIDCache {
            return cached
        }

        // DEDUPLICATION: CloudKit sync can create duplicate records with the same ID.
        // Use uniqueByID to prevent crash on "Duplicate values for key"
        // Include withdrawn — this cache backs fetchStudent(id:) which must resolve historical references.
        let allStudents = fetchAllStudents(excludeWithdrawn: false)
        var seen = Set<UUID>()
        let students = allStudents.filter { s in
            guard let id = s.id else { return false }
            return seen.insert(id).inserted
        }
        let dict = Dictionary(
            students.compactMap { s -> (UUID, CDStudent)? in
                guard let id = s.id else { return nil }
                return (id, s)
            },
            uniquingKeysWith: { first, _ in first }
        )
        studentsByIDCache = dict
        return dict
    }

    // MARK: - Lessons

    /// Fetch all lessons.
    ///
    /// `sortBy` asks the store for that order (`[]` is store order) and `batchSize`
    /// is passed through as the request's `fetchBatchSize`. A sorted read goes
    /// straight to the store, not through the cache; callers that only need
    /// membership leave it nil and share the cache. Neither path has a row
    /// limit: the cache used to stop at 2,000 lessons, and a library past that
    /// lost lessons from every reader of it without a word.
    func fetchAllLessons(sortBy: [NSSortDescriptor]? = nil, batchSize: Int = 0) -> [CDLesson] {
        if let sortBy {
            let request = CDFetchRequest(CDLesson.self)
            request.sortDescriptors = sortBy
            request.fetchBatchSize = batchSize
            return context.safeFetch(request)
        }
        if let cached = lessonsCache {
            return Array(cached.values)
        }

        let request = CDFetchRequest(CDLesson.self)
        let lessons = context.safeFetch(request)
        // Use uniquingKeysWith to handle CloudKit sync duplicates
        lessonsCache = Dictionary(
            lessons.compactMap { l -> (UUID, CDLesson)? in
                guard let id = l.id else { return nil }
                return (id, l)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return lessons
    }

    /// The distinct non-empty lesson areas, sorted: exactly
    /// `Set(fetchAllLessons().map(\.area)).filter { !$0.isEmpty }.sorted()`,
    /// read as the one `area` column of the same rows instead
    /// of whole lesson rows and their long text. A dictionary fetch reads the
    /// store, not the context, so while this context holds unsaved lesson
    /// changes — or once the lesson cache is loaded, which `fetchAllLessons`
    /// would answer from — it takes that managed-object read instead.
    func fetchLessonAreas() -> [String] {
        if lessonsCache != nil || hasUnsavedLessonChanges {
            return Set(fetchAllLessons().map(\.area)).filter { !$0.isEmpty }.sorted()
        }
        let request = NSFetchRequest<NSDictionary>(entityName: CDFetchRequest(CDLesson.self).entityName ?? "Lesson")
        request.resultType = .dictionaryResultType
        request.propertiesToFetch = ["area"]
        let rows: [NSDictionary]
        do {
            rows = try context.fetch(request)
        } catch {
            return Set(fetchAllLessons().map(\.area)).filter { !$0.isEmpty }.sorted()
        }
        return Set(rows.compactMap { $0["area"] as? String }).filter { !$0.isEmpty }.sorted()
    }

    private var hasUnsavedLessonChanges: Bool {
        guard context.hasChanges else { return false }
        return context.insertedObjects.contains { $0 is CDLesson }
            || context.updatedObjects.contains { $0 is CDLesson }
            || context.deletedObjects.contains { $0 is CDLesson }
    }

    /// Just these lessons, by id, keyed by id (the first row wins on CloudKit
    /// duplicates). One fetch; nothing when `ids` is empty.
    func fetchLessons(ids: Set<UUID>) -> [UUID: CDLesson] {
        guard !ids.isEmpty else { return [:] }
        if let cached = lessonsCache {
            return cached.filter { ids.contains($0.key) }
        }
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "id IN %@", Array(ids))
        return Dictionary(
            context.safeFetch(request).compactMap { lesson in lesson.id.map { ($0, lesson) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Get lessons as a dictionary keyed by ID.
    func fetchLessonsDictionary() -> [UUID: CDLesson] {
        if let cached = lessonsCache {
            return cached
        }

        let lessons = context.safeFetch(CDFetchRequest(CDLesson.self))
        // Use uniquingKeysWith to handle CloudKit sync duplicates
        let dict = Dictionary(
            lessons.compactMap { l -> (UUID, CDLesson)? in
                guard let id = l.id else { return nil }
                return (id, l)
            },
            uniquingKeysWith: { first, _ in first }
        )
        lessonsCache = dict
        return dict
    }

    // MARK: - WorkModels

    /// Fetch active or review work models.
    func fetchOpenWorkModels() -> [CDWorkModel] {
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(
            format: "statusRaw == %@ OR statusRaw == %@",
            WorkStatus.active.rawValue, WorkStatus.review.rawValue
        )
        return context.safeFetch(request)
    }
}
