// StudentsViewModel+ManualOrder.swift
// The roster's manual order: numbering a new class, separating children who
// share a place, and the guide's moves. The view model writes and saves; the
// view only asks (students essentials 2026-12-04, item 8).

import CoreData
import Foundation
import SwiftUI

/// Where the roster's own writes are saved: the view's context, through the
/// workspace's save coordinator.
struct RosterSaver {
    let context: NSManagedObjectContext
    let coordinator: SaveCoordinator

    func save(_ reason: String) {
        coordinator.save(context, reason: reason)
    }
}

extension StudentsViewModel {

    /// Gives every child a place in the manual order, and a place of her own:
    /// a class whose places are all zero is numbered A–Z by first name, and a
    /// child sharing a place with another (one just added, at 0) moves to the
    /// end. Saves once when anything moved. The roster calls this on appearing
    /// and when its children change; the view itself writes nothing. A second
    /// call finds nothing to do, so its own save can't set off another.
    @discardableResult
    func repairManualOrderIfNeeded(_ students: [CDStudent], saver: RosterSaver) -> Bool {
        let numbered = Self.numberManualOrderIfUnset(students)
        let separated = Self.separateSharedManualOrders(students)
        guard numbered || separated else { return false }
        saver.save("Repair student order")
        return true
    }

    /// Moves a child within `subset` (the rows of one level section) and
    /// renumbers the whole class around the move, then saves.
    func moveInManualOrder(
        from source: IndexSet, to destination: Int, in subset: [CDStudent], allStudents: [CDStudent],
        saver: RosterSaver
    ) {
        guard let fromIndex = source.first, subset.indices.contains(fromIndex),
              let movingID = subset[fromIndex].id else { return }
        let orderedIDs = mergeReorderedSubsetIntoAll(
            movingID: movingID, from: fromIndex, to: destination, current: subset, allStudents: allStudents
        )
        let byID = Dictionary(
            allStudents.compactMap { student in student.id.map { ($0, student) } },
            uniquingKeysWith: { first, _ in first }
        )
        for (index, id) in orderedIDs.enumerated() {
            byID[id]?.moveInRoster(to: Int64(index))
        }
        saver.save("Reorder students")
    }

    /// Numbers a class whose places are all zero A–Z by first name.
    private static func numberManualOrderIfUnset(_ students: [CDStudent]) -> Bool {
        guard !students.isEmpty, students.allSatisfy({ $0.manualOrder == 0 }) else { return false }
        var changed = false
        for (index, student) in students.sorted(by: StudentSortComparator.byFirstName).enumerated()
        where student.manualOrder != Int64(index) {
            student.manualOrder = Int64(index)
            changed = true
        }
        return changed
    }

    /// Keeps the first child at each place and moves the others to the end.
    private static func separateSharedManualOrders(_ students: [CDStudent]) -> Bool {
        var seen = Set<Int64>()
        var duplicates: [CDStudent] = []
        for student in students.sorted(by: { $0.manualOrder < $1.manualOrder })
        where !seen.insert(student.manualOrder).inserted {
            duplicates.append(student)
        }
        guard !duplicates.isEmpty else { return false }
        var next = (seen.max() ?? -1) + 1
        for student in duplicates {
            student.manualOrder = next
            next += 1
        }
        return true
    }

    private func mergeReorderedSubsetIntoAll(
        movingID: UUID, from fromIndex: Int, to toIndex: Int,
        current: [CDStudent], allStudents: [CDStudent]
    ) -> [UUID] {
        // Full list ordered by current manualOrder
        let allOrdered = allStudents.sorted { $0.manualOrder < $1.manualOrder }

        // IDs of the currently visible (filtered) subset
        let subsetIDs: [UUID] = current.compactMap(\.id)
        var subset = subsetIDs
        // Reorder within the subset
        if let sFrom = subset.firstIndex(of: movingID) {
            subset.move(fromOffsets: IndexSet(integer: sFrom), toOffset: toIndex)
        }

        // Merge: replace the positions of subset items in the full list with the new subset order
        let subsetSet = Set(subsetIDs)
        var subsetQueue = subset
        var newAllIDs: [UUID] = []
        for s in allOrdered {
            guard let sID = s.id else { continue }
            if subsetSet.contains(sID) {
                // Take next from the reordered subset
                if !subsetQueue.isEmpty {
                    newAllIDs.append(subsetQueue.removeFirst())
                }
            } else {
                newAllIDs.append(sID)
            }
        }
        return newAllIDs
    }
}

private extension CDStudent {
    /// The guide's reorder: a child whose place changed is stamped as edited (`modifiedAt`).
    func moveInRoster(to order: Int64) {
        guard manualOrder != order else { return }
        manualOrder = order
        modifiedAt = Date()
    }
}
