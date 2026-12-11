import Foundation
import CoreData

@objc(CDLesson)
nonisolated public class CDLesson: NSManagedObject {
    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    @NSManaged public var name: String
    @NSManaged public var area: String
    @NSManaged public var sequence: String
    @NSManaged public var orderInSequence: Int64
    @NSManaged public var sortIndex: Int64
    @NSManaged public var section: String
    @NSManaged public var writeUp: String
    @NSManaged public var suggestedFollowUpWork: String
    @NSManaged public var materials: String
    @NSManaged public var purpose: String
    @NSManaged public var ageRange: String
    @NSManaged public var teacherNotes: String
    @NSManaged public var prerequisiteLessonIDs: String
    @NSManaged public var relatedLessonIDs: String
    @NSManaged public var greatLessonRaw: String?
    @NSManaged public var sourceRaw: String
    @NSManaged public var personalKindRaw: String?
    @NSManaged public var lessonFormatRaw: String
    @NSManaged public var parentStoryID: String?
    @NSManaged public var defaultWorkKindRaw: String?
    /// The old single pages file, retired (plan "Library essentials", Step 4):
    /// read only by the launch pass that moves it into the lesson's files
    /// (`PagesSlotMove`), the duplicate fold that carries it to the kept copy
    /// first, and the checks that keep a file it names out of the Trash. Kept
    /// in the model and the backup (CloudKit is additive-only).
    @NSManaged public var pagesFileBookmark: Data?
    @NSManaged public var pagesFileRelativePath: String?
    @NSManaged public var primaryAttachmentID: String?
    @NSManaged public var requiresPracticeOverride: String
    @NSManaged public var requiresConfirmationOverride: String
    @NSManaged public var parshaKey: String?
    @NSManaged public var derivedFromLessonID: String?
    /// Filename of the album PDF this lesson is written up in, if it has
    /// been linked. See `LessonAlbumLinks`.
    @NSManaged public var albumID: String?
    /// Zero-based page within that album.
    @NSManaged public var albumPageIndex: Int32
    /// The album's own outline title at that page, kept so the link can be
    /// re-resolved by name when the guide drops in a revised PDF whose
    /// pagination has shifted.
    @NSManaged public var albumLessonTitle: String?
    /// How sure the retired album matcher was of a link it suggested (0…1).
    /// Nothing reads it since plan "Library essentials", Step 4; it stays in
    /// the model and the backup, and removing a link still zeroes it.
    @NSManaged public var albumLinkConfidence: Double
    /// A milestone the Three-Year View shows by default. Not every lesson in
    /// the catalog is one; without this the per-child grid drowns in
    /// sub-steps. See `ClassGridEngine.isKeyLesson`, which also counts the
    /// first step of every sequence whether or not it is hand-marked.
    @NSManaged public var isKeyLesson: Bool
    /// The `CDStrand` this lesson is filed under (schema 26), by id; nil for a
    /// lesson filed under no sub-area (the "Ungrouped" band). Kept in step
    /// with `area` and `sequence`, which every reader still reads, by
    /// `StrandService.assign(_:)` on every write that files a lesson.
    @NSManaged public var strandID: String?
    /// "A note for you, not a lesson" (schema 26): an introduction or teacher
    /// note the guide reads but never gives. Up next, the Class Grid,
    /// progress counts, records and the record pickers leave it out
    /// (`CDLesson.isGivable`).
    @NSManaged public var isTeacherNote: Bool
    /// What the guide calls the lesson with the children (schema 29, plan
    /// "Work page"): "Racks and tubes". The printed work list puts it in bold;
    /// nil prints the work's own title.
    @NSManaged public var nickname: String?
    /// A short instruction to the child for practicing this lesson, written
    /// once (schema 29): "do a problem and write down what you used." It
    /// follows the nickname and a colon on the printed work list.
    @NSManaged public var practiceLine: String?

    // MARK: - Relationships
    @NSManaged public var attachments: NSSet?
    @NSManaged public var sampleWorks: NSSet?
    /// The parshas and chagim this lesson connects to (schema 26,
    /// `CDParshaConnection`); none on screen yet.
    @NSManaged public var parshaConnections: NSSet?

    // MARK: - Convenience Initializer
    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "Lesson", in: context)!
        self.init(entity: entity, insertInto: context)
        self.id = UUID()
        self.name = ""
        self.area = ""
        self.sequence = ""
        self.orderInSequence = 0
        self.sortIndex = 0
        self.section = ""
        self.writeUp = ""
        self.suggestedFollowUpWork = ""
        self.materials = ""
        self.purpose = ""
        self.ageRange = ""
        self.teacherNotes = ""
        self.prerequisiteLessonIDs = ""
        self.relatedLessonIDs = ""
        self.greatLessonRaw = nil
        self.sourceRaw = "album"
        self.personalKindRaw = nil
        self.lessonFormatRaw = "standard"
        self.parentStoryID = nil
        self.defaultWorkKindRaw = nil
        self.primaryAttachmentID = nil
        self.requiresPracticeOverride = "inherit"
        self.requiresConfirmationOverride = "inherit"
        self.parshaKey = nil
        self.derivedFromLessonID = nil
        self.albumID = nil
        self.albumPageIndex = 0
        self.albumLessonTitle = nil
        self.albumLinkConfidence = 0
        self.isKeyLesson = false
        self.strandID = nil
        self.isTeacherNote = false
    }
}

// MARK: - Sort Descriptors

nonisolated extension CDLesson {
    /// Curriculum order: area, then sequence, then position within the sequence.
    nonisolated(unsafe) static let sortByCurriculumOrder: [NSSortDescriptor] = [
        NSSortDescriptor(key: "area", ascending: true),
        NSSortDescriptor(key: "sequence", ascending: true),
        NSSortDescriptor(key: "orderInSequence", ascending: true)
    ]
}

// MARK: - Computed Properties

nonisolated extension CDLesson {
    /// Whether the lesson can be given to a child: false for a note for the
    /// guide (`isTeacherNote`) and for a lesson merged into another
    /// (`isRetired`), which no record, plan or picker offers.
    var isGivable: Bool { !isTeacherNote && !isRetired }

    /// Lessons that can be given (`isGivable`), for a fetch request.
    static var givablePredicate: NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "isTeacherNote == NO"), LessonRetirement.notRetiredPredicate
        ])
    }

    var source: LessonSource {
        get { LessonSource(rawValue: sourceRaw) ?? .album }
        set { sourceRaw = newValue.rawValue }
    }

    var personalKind: PersonalLessonKind? {
        get {
            let isPersonal: Bool = source == LessonSource.personal
            guard isPersonal else { return nil }
            guard let raw: String = personalKindRaw else { return PersonalLessonKind.personal }
            let kind: PersonalLessonKind? = PersonalLessonKind(rawValue: raw)
            return kind ?? PersonalLessonKind.personal
        }
        set {
            if source != .personal { personalKindRaw = nil; return }
            personalKindRaw = (newValue ?? .personal).rawValue
        }
    }

    /// The preferred work kind for this lesson.
    var defaultWorkKind: WorkKind? {
        get { defaultWorkKindRaw.flatMap { WorkKind(rawValue: $0) } }
        set { defaultWorkKindRaw = newValue?.rawValue }
    }

    /// Computed Great CDLesson enum value
    var greatLesson: GreatLesson? {
        get { greatLessonRaw.flatMap { GreatLesson(rawValue: $0) } }
        set { greatLessonRaw = newValue?.rawValue }
    }

    var lessonFormat: LessonFormat {
        get { LessonFormat(rawValue: lessonFormatRaw) ?? .standard }
        set { lessonFormatRaw = newValue.rawValue }
    }

    var parentStoryUUID: UUID? {
        get { parentStoryID.flatMap(UUID.init(uuidString:)) }
        set { parentStoryID = newValue?.uuidString }
    }

    /// Whether this lesson is a story (root or child).
    var isStory: Bool { lessonFormat == .story }

    /// Where in the teaching albums this lesson is written up, if linked.
    /// `albumPageIndex` alone is meaningless — always gate on this.
    var albumLink: AlbumLink? {
        get {
            guard let albumID, !albumID.isEmpty else { return nil }
            return AlbumLink(albumID: albumID, pageIndex: Int(albumPageIndex),
                             lessonTitle: albumLessonTitle)
        }
        set {
            albumID = newValue?.albumID
            albumPageIndex = Int32(newValue?.pageIndex ?? 0)
            albumLessonTitle = newValue?.lessonTitle
            if newValue == nil { albumLinkConfidence = 0 }
        }
    }

    /// Fetches every lesson linked into the given album, in page order; a
    /// lesson merged into another (`isRetired`) is left out.
    static func lessonsInAlbum(_ albumID: String,
                               context: NSManagedObjectContext) -> [CDLesson] {
        let req = CDFetchRequest(CDLesson.self)
        req.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "albumID == %@", albumID), LessonRetirement.notRetiredPredicate
        ])
        req.sortDescriptors = [NSSortDescriptor(keyPath: \CDLesson.albumPageIndex, ascending: true)]
        return context.safeFetch(req)
    }

    var primaryAttachmentIDUUID: UUID? {
        get { primaryAttachmentID.flatMap(UUID.init(uuidString:)) }
        set { primaryAttachmentID = newValue?.uuidString }
    }

    /// The Lessons screen's "Has File": an attachment of its own. The old
    /// single Pages file no longer counts: it is retired, and the launch pass
    /// `PagesSlotMove` made it one of the lesson's attachments.
    var hasAnyFile: Bool {
        ((attachments?.allObjects as? [CDLessonAttachment]) ?? []).contains { !$0.isDeleted }
    }

    /// Helper to access suggested follow-up work as an array of individual items
    var suggestedFollowUpWorkItems: [String] {
        suggestedFollowUpWork
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Helper to access materials as an array of individual items
    var materialsItems: [String] {
        materials
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Parsed prerequisite lesson UUIDs
    var prerequisiteLessonUUIDs: [UUID] {
        get {
            prerequisiteLessonIDs
                .components(separatedBy: ",")
                .compactMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) }
        }
        set {
            prerequisiteLessonIDs = newValue.map(\.uuidString).joined(separator: ",")
        }
    }

    /// Parsed related lesson UUIDs
    var relatedLessonUUIDs: [UUID] {
        get {
            relatedLessonIDs
                .components(separatedBy: ",")
                .compactMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) }
        }
        set {
            relatedLessonIDs = newValue.map(\.uuidString).joined(separator: ",")
        }
    }

    /// Cross-store inverse: fetches LessonAssignments whose lessonID matches this lesson.
    var lessonAssignments: [CDLessonAssignment] {
        guard let id, let ctx = managedObjectContext else { return [] }
        let req = CDFetchRequest(CDLessonAssignment.self)
        req.predicate = NSPredicate(format: "lessonID == %@", id.uuidString)
        return (try? ctx.fetch(req)) ?? []
    }

    /// Progression rule override for requiring practice.
    var practiceOverride: ProgressionOverride {
        get { ProgressionOverride(rawValue: requiresPracticeOverride) ?? .inherit }
        set { requiresPracticeOverride = newValue.rawValue }
    }

    /// Progression rule override for requiring teacher confirmation.
    var confirmationOverride: ProgressionOverride {
        get { ProgressionOverride(rawValue: requiresConfirmationOverride) ?? .inherit }
        set { requiresConfirmationOverride = newValue.rawValue }
    }

    /// Sample works sorted by orderIndex
    var orderedSampleWorks: [CDSampleWork] {
        ((sampleWorks?.allObjects as? [CDSampleWork]) ?? []).sorted { $0.orderIndex < $1.orderIndex }
    }

    /// The art (or other) lesson this parsha lesson draws its technique from, if any.
    var derivedFromLesson: CDLesson? {
        guard let id = derivedFromLessonID, !id.isEmpty,
              let ctx = managedObjectContext else { return nil }
        guard let uuid = UUID(uuidString: id) else { return nil }
        return ctx.object(CDLesson.self, id: uuid)
    }

    /// Fetches all lessons tagged to the given parsha key, sorted by name; a
    /// lesson merged into another (`isRetired`) is left out.
    static func lessonsForParsha(_ key: String, context: NSManagedObjectContext) -> [CDLesson] {
        let req = CDFetchRequest(CDLesson.self)
        req.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "parshaKey == %@", key), LessonRetirement.notRetiredPredicate
        ])
        req.sortDescriptors = [NSSortDescriptor(keyPath: \CDLesson.name, ascending: true)]
        return context.safeFetch(req)
    }

    /// Returns lesson counts grouped by parshaKey across all lessons that are tagged.
    static func parshaLessonCounts(context: NSManagedObjectContext) -> [String: Int] {
        let req = CDFetchRequest(CDLesson.self)
        req.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "parshaKey != nil AND parshaKey != %@", ""), LessonRetirement.notRetiredPredicate
        ])
        let tagged: [CDLesson] = context.safeFetch(req)
        var counts: [String: Int] = [:]
        for lesson in tagged {
            if let key = lesson.parshaKey, !key.isEmpty {
                counts[key, default: 0] += 1
            }
        }
        return counts
    }
}

// MARK: - Generated Accessors for To-Many Relationships

nonisolated extension CDLesson {
    @objc(addAttachmentsObject:)
    @NSManaged public func addToAttachments(_ value: CDLessonAttachment)

    @objc(removeAttachmentsObject:)
    @NSManaged public func removeFromAttachments(_ value: CDLessonAttachment)

    @objc(addAttachments:)
    @NSManaged public func addToAttachments(_ values: NSSet)

    @objc(removeAttachments:)
    @NSManaged public func removeFromAttachments(_ values: NSSet)

    @objc(addSampleWorksObject:)
    @NSManaged public func addToSampleWorks(_ value: CDSampleWork)

    @objc(removeSampleWorksObject:)
    @NSManaged public func removeFromSampleWorks(_ value: CDSampleWork)

    @objc(addSampleWorks:)
    @NSManaged public func addToSampleWorks(_ values: NSSet)

    @objc(removeSampleWorks:)
    @NSManaged public func removeFromSampleWorks(_ values: NSSet)
}
