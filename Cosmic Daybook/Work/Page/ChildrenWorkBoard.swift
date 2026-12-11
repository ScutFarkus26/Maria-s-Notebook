// ChildrenWorkBoard.swift
// What the Work page shows, worked out once per pass from the open work:
// each child's open items under the chosen chip and the search field, her
// counts, and the old items the clear-out banner and sheet list.
// Plan: docs/Plans/Plan - Work page.md

import CoreData
import Foundation

struct ChildrenWorkBoard {

    struct Item: Identifiable {
        /// The work and the child it's listed under: a row shared by two
        /// children is an item under each.
        let id: String
        let work: CDWorkModel
        let childID: UUID
        let group: ChildrenWorkRules.Group
        let givenOn: Date?
        let isOld: Bool
        /// Whether the three buttons may log it: the row is hers alone. A row
        /// several children share shows Open instead, so a button under one
        /// child can't close it for the others.
        let isHersAlone: Bool
    }

    struct Child: Identifiable {
        let id: UUID
        let name: String
        let openCount: Int
        let oldCount: Int
    }

    struct OldItem: Identifiable {
        var id: String { item.id }
        let item: Item
        var givenOn: Date { item.givenOn ?? .distantPast }
    }

    let children: [Child]
    let oldItems: [OldItem]
    private let itemsByChild: [UUID: [Item]]

    init(
        openWork: [CDWorkModel], ownership: WorkOwnership.Reader, roster: [CDStudent],
        filter: ChildrenWorkRules.Filter, searchText: String, now: Date, calendar: Calendar
    ) {
        let cutoff = ChildrenWorkRules.oldCutoff(now: now, calendar: calendar)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rosterIDs = Set(roster.compactMap(\.id))
        var byChild: [UUID: [Item]] = [:]
        var seen = Set<NSManagedObjectID>()
        for work in openWork where !work.isDeleted && work.status.isOpen && seen.insert(work.objectID).inserted {
            guard filter.matches(work.kind) else { continue }
            if !query.isEmpty, !work.title.localizedStandardContains(query) { continue }
            let givenOn = ChildrenWorkRules.givenOn(assignedAt: work.assignedAt, createdAt: work.createdAt)
            let isOld = ChildrenWorkRules.isOld(givenOn: givenOn, cutoff: cutoff)
            for childID in ownership.students(of: work) where rosterIDs.contains(childID) {
                byChild[childID, default: []].append(Item(
                    id: "\(work.objectID.uriRepresentation().absoluteString)|\(childID.uuidString)",
                    work: work, childID: childID, group: ChildrenWorkRules.Group(kind: work.kind),
                    givenOn: givenOn, isOld: isOld,
                    isHersAlone: ownership.isHersAlone(work, childID)
                ))
            }
        }
        for key in byChild.keys {
            byChild[key]?.sort(by: Self.order)
        }
        itemsByChild = byChild

        var seenChildren = Set<UUID>()
        children = roster.compactMap { student in
            guard let id = student.id, seenChildren.insert(id).inserted else { return nil }
            let items = byChild[id] ?? []
            return Child(id: id, name: student.shortName, openCount: items.count, oldCount: items.filter(\.isOld).count)
        }

        // The banner counts each piece of work once, under the first child
        // it's listed for.
        var counted = Set<NSManagedObjectID>()
        oldItems = children.flatMap { child in
            (byChild[child.id] ?? []).filter { $0.isOld && counted.insert($0.work.objectID).inserted }
                .map(OldItem.init(item:))
        }
    }

    func items(of childID: UUID) -> [Item] {
        itemsByChild[childID] ?? []
    }

    func child(_ id: UUID?) -> Child? {
        guard let id else { return nil }
        return children.first { $0.id == id }
    }

    /// Old work first, then the oldest given first, then by title.
    private static func order(_ lhs: Item, _ rhs: Item) -> Bool {
        if lhs.isOld != rhs.isOld { return lhs.isOld }
        let left = lhs.givenOn ?? .distantFuture
        let right = rhs.givenOn ?? .distantFuture
        if left != right { return left < right }
        return lhs.work.title.localizedCaseInsensitiveCompare(rhs.work.title) == .orderedAscending
    }
}
