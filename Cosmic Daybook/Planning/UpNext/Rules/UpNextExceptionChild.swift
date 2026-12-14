//
//  UpNextExceptionChild.swift
//  Cosmic Daybook
//
//  The roster as the special-case builder and the type-or-say box read it
//  (moved out of UpNextExceptionsView.swift).
//

import CoreData

/// A child on the roster, for the special-case builder and the box.
struct UpNextExceptionChild: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// First name, last name and nickname, for matching what Danny typed.
    let words: [String]

    @MainActor
    static func roster(in context: NSManagedObjectContext) -> [UpNextExceptionChild] {
        DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
            .compactMap { student in
                student.id.map {
                    UpNextExceptionChild(
                        id: $0.uuidString, name: student.shortName,
                        words: [student.firstName, student.lastName, student.nickname ?? ""].filter { !$0.isEmpty }
                    )
                }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
