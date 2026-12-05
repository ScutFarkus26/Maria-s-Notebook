// ParshaConnectionService.swift
// The one writer of lessons' links to parshiyot and chagim (`CDParshaConnection`,
// schema 26; plan "Jewish school add-on", steps 3 and 7). The lesson page's
// "Through a Jewish lens" fold, the Sample Class and Claude's
// `set_parsha_connection` all go through here. Nothing here saves: the
// caller saves once, through its own path.

import CoreData
import Foundation

enum ParshaConnectionService {

    /// Why a link couldn't be made, in plain words.
    enum LinkError: Error, Equatable {
        case unknownKey(String)
        case notGivable(String)

        var message: String {
            switch self {
            case .unknownKey(let key):
                return "\"\(key)\" isn't a parsha or a chag the notebook knows."
            case .notGivable(let name):
                return "\(name) is a note or a merged lesson, so it can't be linked."
            }
        }
    }

    // MARK: - Reading

    /// The lesson's links, in the order of the year from Tishrei.
    static func connections(of lesson: CDLesson) -> [CDParshaConnection] {
        let all = (lesson.parshaConnections as? Set<CDParshaConnection>) ?? []
        return all.filter { !$0.isDeleted && !$0.key.isEmpty }.sorted(by: inYearOrder)
    }

    /// The lesson's link to `key`, if it has one.
    static func connection(of lesson: CDLesson, key: String) -> CDParshaConnection? {
        connections(of: lesson).first { $0.key == key }
    }

    /// Every link whose lesson can be given (not a note, not merged away).
    static func allConnections(in context: NSManagedObjectContext) -> [CDParshaConnection] {
        let request = CDFetchRequest(CDParshaConnection.self)
        request.predicate = NSPredicate(format: "lesson != nil AND key != %@", "")
        request.relationshipKeyPathsForPrefetching = ["lesson"]
        return context.safeFetch(request).filter { connection in
            guard let lesson = connection.lesson, !lesson.isDeleted else { return false }
            return lesson.isGivable
        }
    }

    /// The links that belong to a week read as `parshaKey` (its own key, both
    /// halves of a combined week, the combined week a half belongs to) and to
    /// `chagKeys`, among `connections`.
    static func connections(
        _ connections: [CDParshaConnection], forParsha parshaKey: String?, chagim chagKeys: Set<String>
    ) -> [CDParshaConnection] {
        connections.filter { connection in
            if let parshaKey, HebrewParshaService.tag(connection.key, matches: parshaKey) { return true }
            return chagKeys.contains(connection.key)
        }
    }

    /// Whether the notebook holds anything Jewish: a link, a lesson tagged
    /// with a parsha, or a child born after sunset. Decides whether the
    /// add-on starts on (`JudaicAddOnFlags.resolve`). Three counts, each
    /// stopping at the first match.
    static func notebookHasHebrewData(in context: NSManagedObjectContext) -> Bool {
        func any(_ entity: String, _ predicate: NSPredicate) -> Bool {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            request.predicate = predicate
            request.fetchLimit = 1
            return ((try? context.count(for: request)) ?? 0) > 0
        }
        return any("ParshaConnection", NSPredicate(format: "key != nil AND key != %@", ""))
            || any("Lesson", NSPredicate(format: "parshaKey != nil AND parshaKey != %@", ""))
            || any("Student", NSPredicate(format: "bornAfterSunset == YES"))
    }

    // MARK: - Writing

    /// Links `lesson` to `key` with `note`, or changes the note of the link
    /// it already has. Returns the link and whether it is new.
    @discardableResult
    static func link(
        _ lesson: CDLesson, to key: String, note: String?, in context: NSManagedObjectContext
    ) throws -> (connection: CDParshaConnection, isNew: Bool) {
        let key = key.trimmed().lowercased()
        guard let kind = ParshaLinkKey.kind(of: key) else { throw LinkError.unknownKey(key) }
        guard lesson.isGivable else { throw LinkError.notGivable(lesson.name) }
        let cleanNote = note.map { $0.trimmed() }.flatMap { $0.isEmpty ? nil : $0 }
        if let existing = connection(of: lesson, key: key) {
            if existing.note != cleanNote {
                existing.note = cleanNote
                existing.modifiedAt = Date()
            }
            return (existing, false)
        }
        let connection = CDParshaConnection(context: context)
        connection.key = key
        connection.kind = kind.rawValue
        connection.note = cleanNote
        connection.lesson = lesson
        return (connection, true)
    }

    /// Changes a link's how-to note.
    static func setNote(_ note: String?, on connection: CDParshaConnection) {
        let cleanNote = note.map { $0.trimmed() }.flatMap { $0.isEmpty ? nil : $0 }
        guard connection.note != cleanNote else { return }
        connection.note = cleanNote
        connection.modifiedAt = Date()
    }

    /// Takes the link away. A lesson outside the Parsha area whose old
    /// `parshaKey` names the same parsha loses that key too, or another
    /// device's first launch of the schema-26 pass (`StrandRecordsPass`) would
    /// make the link again.
    static func remove(_ connection: CDParshaConnection, in context: NSManagedObjectContext) {
        if let lesson = connection.lesson { clearOldKey(of: lesson, matching: connection.key) }
        context.delete(connection)
    }

    /// Takes `lesson`'s link to `key` away; false when it had none.
    @discardableResult
    static func unlink(_ lesson: CDLesson, from key: String, in context: NSManagedObjectContext) -> Bool {
        let key = key.trimmed().lowercased()
        let matches = connections(of: lesson).filter { $0.key == key }
        matches.forEach(context.delete)
        if !matches.isEmpty { clearOldKey(of: lesson, matching: key) }
        return !matches.isEmpty
    }

    /// Clears the lesson's old single parsha key when it names `key`, for a
    /// lesson the schema-26 pass would tie again; a Parsha-area lesson keeps
    /// its key, which is what files it under its parsha.
    private static func clearOldKey(of lesson: CDLesson, matching key: String) {
        guard let old = lesson.parshaKey?.trimmed(), old.caseInsensitiveCompare(key) == .orderedSame,
              !DaysSinceLastLesson.isParsha(area: lesson.area, sequence: lesson.sequence) else { return }
        lesson.parshaKey = nil
    }

    // MARK: - Order

    static func inYearOrder(_ lhs: CDParshaConnection, _ rhs: CDParshaConnection) -> Bool {
        let left = ParshaLinkKey.order(of: lhs.key)
        let right = ParshaLinkKey.order(of: rhs.key)
        if left != right { return left < right }
        return (lhs.createdAt ?? .distantPast) < (rhs.createdAt ?? .distantPast)
    }
}
