// ClassGridScope.swift
// What carries across the Class Grid's views: the area menu, the search text
// and the children filter (canvas note, "What this replaces"). Display only;
// nothing here touches a record.
//
// Both views show one area. The Checklist remembers its own (`checklistArea`,
// under the key the Checklist has always used); picking an area from the menu
// sets `area` and that.

import CoreData
import Foundation

@Observable
final class ClassGridScope {
    /// The area last picked from the menu; nil until one is picked, when the
    /// Checklist's remembered area shows.
    var area: String?
    /// The one area the Checklist shows when `area` is nil.
    private(set) var checklistArea: String
    /// Every area with a lesson, in the Lessons screen's saved order.
    private(set) var areas: [String] = []
    /// The lesson search.
    var searchText = ""
    /// The Checklist's lens, kept while another view shows; the grid opens on
    /// All marks.
    var checklistLens: ChecklistLens = .allMarks
    /// The Ready lens's count, for its picker in the title row.
    var readyCount = 0
    /// Empty shows every child.
    var childFilterIDs: Set<UUID> = []
    /// The enrolled children the filter offers.
    private(set) var roster: [CDStudent] = []

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        checklistArea = defaults.string(forKey: UserDefaultsKeys.checklistSelectedArea) ?? ""
    }

    // MARK: - Area

    /// The menu's title: the area both views show.
    var menuTitle: String {
        let shown = checklistAreaToShow
        return shown.isEmpty ? "Area" : shown
    }

    /// The area the Checklist opens on: the one picked anywhere in the grid,
    /// else the one it showed last, else the first area.
    var checklistAreaToShow: String {
        if let area, !area.isEmpty { return area }
        if !checklistArea.isEmpty { return checklistArea }
        return areas.first ?? ""
    }

    /// A pick from the area menu.
    func pick(area newValue: String?) {
        area = newValue
        if let newValue, !newValue.isEmpty { rememberChecklistArea(newValue) }
    }

    /// The Checklist moved to `newValue` itself (a deep link, or its own load
    /// falling back to the first area): the menu follows it.
    func checklistDidShow(area newValue: String) {
        guard !newValue.isEmpty else { return }
        if area != nil, area != newValue { area = newValue }
        rememberChecklistArea(newValue)
    }

    private func rememberChecklistArea(_ value: String) {
        guard checklistArea != value else { return }
        checklistArea = value
        defaults.set(value, forKey: UserDefaultsKeys.checklistSelectedArea)
    }

    // MARK: - Search

    /// The search field's prompt: the area the grid shows.
    var searchPrompt: String {
        let shown = checklistAreaToShow
        return shown.isEmpty ? "Search lessons" : "Search \(shown)"
    }

    // MARK: - Loading

    /// The areas and the roster, read once when the grid opens: one distinct
    /// fetch of lesson areas and one of the enrolled children.
    func load(context: NSManagedObjectContext) {
        areas = Self.orderedAreas(in: context)
        let request = CDFetchRequest(CDStudent.self)
        request.predicate = CDStudent.enrolledPredicate
        roster = context.safeFetch(request).sorted(by: ClassAreaChecklistViewModel.rosterOrder)
        let known = Set(roster.compactMap(\.id))
        if !childFilterIDs.isSubset(of: known) { childFilterIDs.formIntersection(known) }
    }

    /// Every lesson area, trimmed, in the Lessons screen's saved order.
    static func orderedAreas(in context: NSManagedObjectContext) -> [String] {
        let request = NSFetchRequest<NSDictionary>(entityName: CDLesson.entity().name ?? "Lesson")
        request.resultType = .dictionaryResultType
        request.propertiesToFetch = ["area"]
        request.returnsDistinctResults = true
        let raw = (try? context.fetch(request)) ?? []
        let unique = Set(raw.compactMap { ($0["area"] as? String)?.trimmed() }.filter { !$0.isEmpty })
        let existing = unique.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return FilterOrderStore.loadAreaOrder(existing: existing)
    }
}
