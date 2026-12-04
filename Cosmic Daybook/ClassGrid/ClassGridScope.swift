// ClassGridScope.swift
// What carries across the Class Grid's views: the area menu, the search text
// and the children filter (canvas note, "What this replaces"). Display only;
// nothing here touches a record.
//
// Both views show one area. The Checklist remembers its own (`checklistArea`,
// under the key the Checklist has always used); picking an area from the menu
// sets `area` and that, and By Strand shows the same one.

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
    /// Lessons on the Checklist, children on By Strand.
    var searchText = ""
    /// What `searchText` looks through: the target of the last view that showed
    /// a field.
    private(set) var searchTarget: ClassGridSearchTarget?
    /// The Checklist's lens, kept while another view shows; the grid opens on
    /// All marks.
    var checklistLens: ChecklistLens = .allMarks
    /// Empty shows every child.
    var childFilterIDs: Set<UUID> = []
    /// The enrolled children the filter offers, test students left out.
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

    /// The search field's prompt in `view`.
    func searchPrompt(for view: ClassGridViewKind) -> String {
        switch view {
        case .checklist:
            let shown = checklistAreaToShow
            return shown.isEmpty ? "Search lessons" : "Search \(shown)"
        case .byStrand: return "Search children"
        }
    }

    /// The grid now shows `view`. A view with no field leaves the search alone;
    /// a field that looks through something else than the search was typed for
    /// starts empty, so a child's name never becomes a lesson search.
    func viewDidChange(to view: ClassGridViewKind, isRegular: Bool) {
        guard let target = view.searchTarget(isRegular: isRegular) else { return }
        if let searchTarget, searchTarget != target, !searchText.isEmpty { searchText = "" }
        searchTarget = target
    }

    /// The search `view` applies: none where it shows no field to see or clear it.
    func query(for view: ClassGridViewKind, isRegular: Bool) -> String {
        view.searchTarget(isRegular: isRegular) == nil ? "" : searchText
    }

    // MARK: - Loading

    /// The areas and the roster, read once when the grid opens: one distinct
    /// fetch of lesson areas and one of the enrolled children.
    func load(context: NSManagedObjectContext, showTestStudents: Bool, testNamesRaw: String) {
        areas = Self.orderedAreas(in: context)
        let request = CDFetchRequest(CDStudent.self)
        request.predicate = CDStudent.enrolledPredicate
        let enrolled = context.safeFetch(request).sorted(by: ClassAreaChecklistViewModel.rosterOrder)
        roster = TestStudentsFilter.filterVisible(enrolled, show: showTestStudents, namesRaw: testNamesRaw)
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
