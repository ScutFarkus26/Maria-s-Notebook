// TodayAgendaBuilder.swift
// Builds the unified agenda by merging lessons and work items with persisted ordering.
// Booked meetings join it in their saved places (`TodayRunningOrder`), and the
// whole day's order, meetings and the Afternoon marker included, is saved in
// one go (`saveOrder(halves:)`).
// Neither is quiet work: Gone quiet groups it here (`groupFollowUpWork`) and
// lists it in its own section, most quiet first.

import Foundation
import CoreData
import SwiftUI

enum TodayAgendaBuilder {

    // Builds the unified agenda by merging items with persisted order.
    // Lessons with a set start time lead, in clock order (they can't be
    // dragged: their time decides). The rest follow: items with a saved
    // position first (in position order), then new items in default order.
    //
    // `includingGiven`: given lessons are left out by default. Today's list
    // leaves them out too: a lesson given today shows under Also today ›
    // Todos and the rest › Done so far today, and in Wrap-up, instead.
    static func buildAgenda(
        lessons: [CDLessonAssignment],
        day: Date,
        context: NSManagedObjectContext,
        includingGiven: Bool = false
    ) -> [AgendaItem] {
        // 1. Build the complete set in default order
        let allItems: [AgendaItem] = lessons.filter { includingGiven || !$0.isPresented }.map { .lesson($0) }

        // 2. Fetch saved order
        let savedOrder = fetchSavedOrder(for: day, context: context)

        if savedOrder.isEmpty {
            return leadingWithSetTimes(allItems)
        }

        // 3. Build ordered result
        let itemsByID = Dictionary(allItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ordered: [AgendaItem] = []
        var usedIDs = Set<UUID>()

        // Two devices can each save a row for the same item; the first one
        // places it and the rest are ignored.
        for entry in savedOrder {
            guard let entryItemID = entry.itemID, let item = itemsByID[entryItemID],
                  usedIDs.insert(entryItemID).inserted else { continue }
            ordered.append(item)
        }

        // 4. Append any new items that weren't in the saved order
        for item in allItems where !usedIDs.contains(item.id) {
            ordered.append(item)
        }

        return leadingWithSetTimes(ordered)
    }

    // MARK: - Set times (plan "Lesson times on cards", decision 9)

    /// The start time a lesson row carries, or nil: a work row, or a lesson
    /// with only a place in its half.
    static func setTime(of item: AgendaItem, using calendar: Calendar = AppCalendar.shared) -> LessonClockTime? {
        guard case .lesson(let assignment) = item, !assignment.isPresented,
              let minute = assignment.setTimeMinute(using: calendar) else { return nil }
        return LessonClockTime(minutesAfterMidnight: minute)
    }

    /// `items` with the lessons that have a set time first, in clock order,
    /// and everything else after them in the order given. A saved hand order
    /// can rank an untimed row above a timed one (it was saved before the
    /// time was set, or on a device without times); this puts it back below.
    static func leadingWithSetTimes(
        _ items: [AgendaItem],
        using calendar: Calendar = AppCalendar.shared
    ) -> [AgendaItem] {
        struct Timed { let offset: Int; let time: LessonClockTime; let item: AgendaItem }
        var timed: [Timed] = []
        var rest: [AgendaItem] = []
        for (offset, item) in items.enumerated() {
            if let time = setTime(of: item, using: calendar) {
                timed.append(Timed(offset: offset, time: time, item: item))
            } else {
                rest.append(item)
            }
        }
        guard !timed.isEmpty else { return items }
        let sortedTimed = timed.sorted { lhs, rhs in
            lhs.time == rhs.time ? lhs.offset < rhs.offset : lhs.time < rhs.time
        }
        return sortedTimed.map(\.item) + rest
    }

    /// The agenda after a drag. Timed rows can't be picked up, but a row can
    /// still be dropped above them; the timed rows stay on top and the moved
    /// row takes its place among the others.
    static func moving(
        _ items: [AgendaItem],
        fromOffsets source: IndexSet,
        toOffset destination: Int,
        using calendar: Calendar = AppCalendar.shared
    ) -> [AgendaItem] {
        var moved = items
        moved.move(fromOffsets: source, toOffset: destination)
        return leadingWithSetTimes(moved, using: calendar)
    }

    /// Groups quiet work by check-in style and lessonID, for Gone quiet: a
    /// group or flexible lesson's children share one row. Rows keep the order
    /// of the items given (most quiet first); a group sits where its most
    /// quiet child first appears.
    static func groupFollowUpWork(_ items: [FollowUpWorkItem]) -> [AgendaItem] {
        // Each slot is one row: an individual item, or a lesson's group key.
        enum Slot { case single(FollowUpWorkItem), group(String) }
        var slots: [Slot] = []
        var groupBuckets: [String: [FollowUpWorkItem]] = [:]

        for item in items {
            if item.work.checkInStyle == .individual {
                slots.append(.single(item))
            } else {
                let key = item.work.lessonID
                if groupBuckets[key] == nil { slots.append(.group(key)) }
                groupBuckets[key, default: []].append(item)
            }
        }

        return slots.compactMap { slot in
            switch slot {
            case .single(let item):
                return .followUp(item)
            case .group(let key):
                guard let bucket = groupBuckets[key], let first = bucket.first else { return nil }
                // A lone child of a group lesson needs no group row.
                return bucket.count == 1 ? .followUp(first) : .groupedFollowUp(bucket)
            }
        }
    }

    /// Persists the day's running order: the morning, the Afternoon marker,
    /// the afternoon, with the meetings among the lessons (`TodayRunningOrder`).
    static func saveOrder(
        halves: TodayDayHalves.Split<AgendaItem>,
        day: Date,
        context: NSManagedObjectContext
    ) {
        replaceOrder(
            with: TodayRunningOrder.savedEntries(halves) { ($0.itemType, $0.id) },
            day: day,
            context: context
        )
    }

    /// The ids of the day's saved order, first to last.
    static func savedOrderIDs(for day: Date, context: NSManagedObjectContext) -> [UUID] {
        fetchSavedOrder(for: day, context: context).compactMap(\.itemID)
    }

    // MARK: - Private

    /// Rewrites the day's order rows.
    /// `entries` are the rows on screen, which under a level filter are only
    /// some of the day's: the rows saved for items not on screen keep their
    /// places (`mergedOrder`), so reordering under one level no longer erases
    /// the order arranged under another.
    private static func replaceOrder(
        with entries: [(AgendaItemType, UUID)],
        day: Date,
        context: NSManagedObjectContext
    ) {
        let dayStart = AppCalendar.startOfDay(day)

        // Delete the day's existing entries, remembering their order
        var saved: [(AgendaItemType, UUID)] = []
        for entry in fetchSavedOrder(for: day, context: context) {
            if let itemID = entry.itemID { saved.append((entry.itemType, itemID)) }
            context.delete(entry)
        }

        // Write new entries
        for (index, (type, id)) in mergedOrder(saved: saved, shown: entries).enumerated() {
            let entry = CDTodayAgendaOrder(context: context)
            entry.day = dayStart
            entry.itemType = type
            entry.itemID = id
            entry.position = Int64(index)
        }

        context.safeSave()
    }

    /// The saved order with the shown items rearranged among themselves: each
    /// slot a shown item held now takes the next shown item in its new order,
    /// a hidden item keeps its slot, and shown items with no slot yet follow at
    /// the end. Repeated ids keep their first slot.
    static func mergedOrder(
        saved: [(AgendaItemType, UUID)], shown: [(AgendaItemType, UUID)]
    ) -> [(AgendaItemType, UUID)] {
        let shownIDs = Set(shown.map(\.1))
        var queue = shown[...]
        var merged: [(AgendaItemType, UUID)] = []
        var placed = Set<UUID>()
        for entry in saved where placed.insert(entry.1).inserted {
            if shownIDs.contains(entry.1) {
                if let next = queue.popFirst() { merged.append(next) }
            } else {
                merged.append(entry)
            }
        }
        merged.append(contentsOf: queue)
        return merged
    }

    private static func fetchSavedOrder(for day: Date, context: NSManagedObjectContext) -> [CDTodayAgendaOrder] {
        let dayStart = AppCalendar.startOfDay(day)
        do {
            let request = CDFetchRequest(CDTodayAgendaOrder.self)
            request.predicate = NSPredicate(format: "day == %@", dayStart as NSDate)
            request.sortDescriptors = [NSSortDescriptor(keyPath: \CDTodayAgendaOrder.position, ascending: true)]
            request.fetchLimit = 200
            return try context.fetch(request)
        } catch {
            return []
        }
    }
}
