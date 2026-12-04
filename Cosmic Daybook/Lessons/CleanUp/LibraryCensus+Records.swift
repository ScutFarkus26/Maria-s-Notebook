//
//  LibraryCensus+Records.swift
//  Cosmic Daybook
//
//  Where `LibraryCensus` reads each kind of record from. A record's ids are
//  upper-cased; a record with no id is named by its object id, which is
//  stable for a saved record.
//

import CoreData
import Foundation

nonisolated extension LibraryCensus {

    struct Builder {
        let context: NSManagedObjectContext
        private(set) var rows: Set<Row> = []
        private(set) var lessonNames: [String: String] = [:]
        private(set) var childNames: [String: String] = [LibraryCensus.wholeClass: "the whole class"]

        init(context: NSManagedObjectContext) {
            self.context = context
            for student in all(CDStudent.self) {
                guard let id = student.id?.uuidString.uppercased() else { continue }
                let name = CDStudent.shortName(firstName: student.firstName, lastName: student.lastName)
                childNames[id] = name.isEmpty ? "a child" : name
            }
        }

        // MARK: - Lessons

        mutating func addLessons(marks: LedgerMarks) {
            let notALesson = Set(marks.notALesson.map(LibraryCensus.normalized))
            for lesson in all(CDLesson.self) {
                let id = recordID(lesson.id, lesson)
                lessonNames[id] = LibraryCensus.label(of: lesson)
                let state = lesson.isRetired ? "retired"
                    : (lesson.isTeacherNote || notALesson.contains(id)) ? "note" : "lesson"
                add(.lesson, id, lesson: id, state: state)
                if lesson.isRetired {
                    add(.forwarding, id, lesson: lesson.derivedFromLessonID)
                } else {
                    add(.derivedFrom, id, lesson: lesson.derivedFromLessonID)
                }
                add(.parentStory, id, lesson: lesson.parentStoryID)
                for target in LibraryCensus.idList(lesson.prerequisiteLessonIDs) {
                    add(.prerequisite, id, lesson: target)
                }
                for target in LibraryCensus.idList(lesson.relatedLessonIDs) { add(.relatedLesson, id, lesson: target) }
                // An old parsha key on a lesson outside the Parsha area is the
                // tie Step 3 turns into a connection, so both read as one.
                if let key = lesson.parshaKey?.trimmed(), !key.isEmpty, !lesson.isRetired,
                   !DaysSinceLastLesson.isParsha(area: lesson.area, sequence: lesson.sequence) {
                    add(.parsha, "parsha:" + key.lowercased(), lesson: id)
                }
            }
        }

        // MARK: - Children's records

        mutating func addStudentRecords() {
            for item in all(CDLessonPresentation.self) {
                add(.presentation, recordID(item.id, item), lesson: item.lessonID, children: [item.studentID],
                    date: item.presentedAt ?? item.createdAt, state: item.stateRaw)
            }
            for item in all(CDLessonAssignment.self) {
                add(.plan, recordID(item.id, item), lesson: item.lessonID, children: item.studentIDs,
                    date: item.presentedAt ?? item.scheduledFor ?? item.createdAt, state: item.stateRaw)
            }
            for item in all(CDNote.self) {
                let children = item.scope.studentIDs?.map(\.uuidString) ?? [LibraryCensus.wholeClass]
                add(.note, recordID(item.id, item), lesson: item.lessonID, children: children, date: item.createdAt)
            }
            for item in all(CDYearPlanEntry.self) {
                add(.yearPlanEntry, recordID(item.id, item), lesson: item.lessonID, children: [item.studentID],
                    date: item.plannedDate, state: item.statusRaw)
            }
            for item in all(CDLessonRecallCheck.self) {
                let id = recordID(item.id, item)
                add(.recallCheck, id, lesson: item.lessonID, children: [item.studentID],
                    date: item.checkedAt, state: item.outcomeRaw)
                add(.recallCoveredBy, id, lesson: item.coveredByLessonID, children: [item.studentID],
                    date: item.checkedAt, state: item.outcomeRaw)
            }
            for item in all(CDPlanningRecommendation.self) {
                add(.planningSuggestion, recordID(item.id, item), lesson: item.lessonID, children: item.studentIDs,
                    date: item.createdAt, state: item.decisionRaw ?? "")
            }
            for item in all(CDGoingOut.self) {
                let id = recordID(item.id, item)
                for target in LibraryCensus.idList(item.curriculumLinkIDs) {
                    add(.goingOut, id, lesson: target, children: item.studentIDsArray,
                        date: item.proposedDate, state: item.statusRaw)
                }
            }
        }

        /// Works and their check-ins: a check-in is about its work's lesson
        /// and children.
        mutating func addWorkRecords() {
            var works: [String: (lesson: String, children: [String])] = [:]
            for item in all(CDWorkModel.self) {
                let participants = ((item.participants as? Set<CDWorkParticipantEntity>) ?? [])
                    .filter { !$0.isDeleted }.map(\.studentID)
                let children = [item.studentID] + participants
                let id = recordID(item.id, item)
                works[id] = (item.lessonID, children)
                add(.work, id, lesson: item.lessonID, children: children,
                    date: item.assignedAt ?? item.createdAt, state: item.statusRaw)
            }
            for item in all(CDWorkCheckIn.self) {
                let workID = item.work.map { recordID($0.id, $0) } ?? LibraryCensus.normalized(item.workID)
                guard let work = works[workID] else { continue }
                add(.workCheckIn, recordID(item.id, item), lesson: work.lesson, children: work.children,
                    date: item.date, state: item.statusRaw)
            }
        }

        /// What hangs off a lesson by relationship.
        mutating func addLessonFiles() {
            for item in all(CDSampleWork.self) {
                add(.sampleWork, recordID(item.id, item), lesson: lessonID(of: item.lesson))
            }
            for item in all(CDLessonAttachment.self) {
                add(.lessonFile, recordID(item.id, item), lesson: lessonID(of: item.lesson), state: item.scopeRaw)
            }
            for item in all(CDParshaConnection.self) {
                let key = item.key.trimmed().lowercased()
                guard !key.isEmpty else { continue }
                add(.parsha, "\(item.kind.lowercased()):\(key)", lesson: lessonID(of: item.lesson))
            }
        }

        // MARK: - Links kept as text

        mutating func addLessonLinks() {
            for item in all(CDResource.self) {
                let id = recordID(item.id, item)
                for target in LibraryCensus.idList(item.linkedLessonIDs) { add(.resource, id, lesson: target) }
            }
            for item in all(CDStory.self) {
                let id = recordID(item.id, item)
                for target in LibraryCensus.idList(item.relatedLessonIDsRaw) { add(.story, id, lesson: target) }
                for target in LibraryCensus.reasonKeys(item.relatedLessonReasonsJSON) {
                    add(.storyReason, id, lesson: target)
                }
            }
        }

        mutating func addOtherLinks() {
            for item in all(CDProjectAssignmentTemplate.self) {
                add(.projectTemplate, recordID(item.id, item), lesson: item.defaultLinkedLessonID)
            }
            for item in all(CDProjectTemplateWeek.self) {
                let id = recordID(item.id, item)
                for target in LibraryCensus.jsonIDList(item.linkedLessonIDsJSON) {
                    add(.projectWeek, id, lesson: target)
                }
            }
            // Old track steps have no class of their own: read by key.
            guard context.persistentStoreCoordinator?.managedObjectModel
                .entitiesByName[LibraryCensus.trackStepEntity] != nil else { return }
            let request = NSFetchRequest<NSManagedObject>(entityName: LibraryCensus.trackStepEntity)
            for item in context.safeFetch(request) where !item.isDeleted {
                let lesson = item.value(forKey: "lessonTemplateID") as? UUID
                add(.trackStep, recordID(item.value(forKey: "id") as? UUID, item), lesson: lesson?.uuidString)
            }
        }

        // MARK: - Up next

        mutating func addLedger(_ marks: LedgerMarks) {
            addNotReady(marks.notReady)
            addHolds(marks.held)
            addMoves(marks.postponed)
            for (child, subjects) in marks.strandPicks {
                let childID = LibraryCensus.normalized(child)
                for (subject, strands) in subjects {
                    for strand in strands {
                        rows.insert(Row(kind: .strandPick, recordID: "\(childID)|\(subject)|\(strand)", lessonID: "",
                                        childIDs: [childID], date: "", state: ""))
                    }
                }
            }
        }

        private mutating func addNotReady(_ notReady: [String: [String]]) {
            for (child, entries) in notReady {
                for entry in entries {
                    let parts = entry.split(separator: "|").map(String.init)
                    guard parts.count == 2 else { continue }
                    add(.upNextNotReady, "\(LibraryCensus.normalized(child))|\(parts[1])", lesson: parts[0],
                        children: [child], dateText: parts[1])
                }
            }
        }

        private mutating func addHolds(_ held: [String]) {
            for entry in held {
                guard let (day, key) = LibraryCensus.dated(entry) else { continue }
                let parts = key.split(separator: "|").map(String.init)
                guard parts.count == 2 else { continue }
                add(.upNextHeld, "\(LibraryCensus.normalized(parts[0]))|\(day)", lesson: parts[1],
                    children: [parts[0]], dateText: day)
            }
        }

        private mutating func addMoves(_ postponed: [String]) {
            for entry in postponed {
                guard let (day, key) = LibraryCensus.dated(entry) else { continue }
                let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                let children = LibraryCensus.idList(parts[1])
                add(.upNextMoved, "\(children.sorted().joined(separator: ","))|\(day)", lesson: parts[0],
                    children: children, dateText: day)
            }
        }

        // MARK: - Helpers

        private func all<T: NSManagedObject>(_ type: T.Type) -> [T] {
            context.safeFetch(CDFetchRequest(T.self)).filter { !$0.isDeleted }
        }

        private func recordID(_ id: UUID?, _ object: NSManagedObject) -> String {
            id?.uuidString ?? "object:" + object.objectID.uriRepresentation().absoluteString
        }

        private func lessonID(of object: NSManagedObject?) -> String? {
            (object as? CDLesson)?.id?.uuidString
        }

        private mutating func add(
            _ kind: Kind, _ recordID: String, lesson: String?, children: [String] = [],
            date: Date? = nil, state: String = ""
        ) {
            add(kind, recordID, lesson: lesson, children: children,
                dateText: date.map(BackupDateCoding.string(from:)) ?? "", state: state)
        }

        private mutating func add(
            _ kind: Kind, _ recordID: String, lesson: String?, children: [String], dateText: String, state: String = ""
        ) {
            let lessonID = LibraryCensus.normalized(lesson ?? "")
            guard !lessonID.isEmpty else { return }
            let childIDs = Array(Set(children.map(LibraryCensus.normalized).filter { !$0.isEmpty })).sorted()
            rows.insert(Row(kind: kind, recordID: LibraryCensus.normalized(recordID), lessonID: lessonID,
                            childIDs: childIDs, date: dateText, state: state))
        }
    }

    // MARK: - Reading ids

    static let trackStepEntity = "TrackStep"

    static func normalized(_ id: String) -> String { id.trimmed().uppercased() }

    /// "Name (Area › Sub-area)".
    static func label(of lesson: CDLesson) -> String {
        let sequence = lesson.sequence.trimmed()
        let place = sequence.isEmpty ? lesson.area : "\(lesson.area) › \(sequence)"
        let name = lesson.name.trimmed().isEmpty ? "Untitled lesson" : lesson.name.trimmed()
        return "\(name) (\(place))"
    }

    /// A comma-separated id list.
    static func idList(_ text: String?) -> [String] {
        (text ?? "").split(separator: ",").map { normalized(String($0)) }.filter { !$0.isEmpty }
    }

    /// A JSON array of ids, or a comma-separated list when it isn't one.
    static func jsonIDList(_ text: String) -> [String] {
        guard let data = text.data(using: .utf8),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return idList(text) }
        return ids.map(normalized).filter { !$0.isEmpty }
    }

    /// The lesson ids a story's match reasons are keyed by.
    static func reasonKeys(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let reasons = try? JSONDecoder().decode([String: String].self, from: data) else { return [] }
        return reasons.keys.map(normalized).filter { !$0.isEmpty }
    }

    /// "2026-11-30#key" → ("2026-11-30", key).
    static func dated(_ entry: String) -> (String, String)? {
        guard let mark = entry.firstIndex(of: "#") else { return nil }
        return (String(entry[..<mark]), String(entry[entry.index(after: mark)...]))
    }
}
