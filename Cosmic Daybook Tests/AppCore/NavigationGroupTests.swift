import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// `RootView.NavigationGroup` is the one table the macOS sidebar, the iPad
/// sidebar, and the iPhone tab bar plus More list all read. These lock down
/// what a careless edit to it would silently break: a destination nobody can
/// reach, one listed twice, a raw value renamed under a saved selection, and
/// the migrations that keep an old scene landing where it expects.
@Suite("Navigation groups")
@MainActor
struct NavigationGroupTests {
    typealias NavigationItem = RootView.NavigationItem
    typealias NavigationGroup = RootView.NavigationGroup
    typealias Restorer = RootView.NavigationSelectionRestorer

    private var destinations: Set<NavigationItem> {
        Set(NavigationItem.allCases).subtracting(NavigationItem.aliases.keys)
    }

    // MARK: - Every destination has exactly one home

    @Test("Every destination but Attendance sits in exactly one group")
    func everyDestinationInExactlyOneGroup() {
        let listed = NavigationGroup.all.flatMap(\.items)
        // Attendance is an iPhone tab and a Today button, in no sidebar.
        #expect(Set(listed) == destinations.subtracting([.attendance]))
        #expect(listed.count == Set(listed).count, "a destination is listed in two groups")
    }

    @Test("Aliases resolve into a group, idempotently, and never onto another alias")
    func aliasesResolveIntoGroups() {
        for (alias, target) in NavigationItem.aliases {
            #expect(NavigationItem.aliases[target] == nil, "\(alias) points at another alias")
            #expect(alias.canonical == target)
            #expect(target.canonical == target)
            #expect(NavigationGroup.containing(alias)?.items.contains(target) == true)
        }
        for item in destinations {
            #expect(item.canonical == item)
        }
    }

    // MARK: - The iOS TabView lists everything once

    @Test("The iPhone tab bar plus its More list show every row once, and Attendance")
    func tabViewListsEveryDestinationOnce() {
        let tabs = NavigationGroup.primaryTabs + NavigationGroup.secondaryGroups.flatMap(\.secondaryItems)
        #expect(Set(tabs) == destinations)
        #expect(tabs.count == Set(tabs).count, "a Tab value appears twice")
    }

    // MARK: - Group shape

    @Test("Slim sidebar: three groups, six rows, in the order Danny approved")
    func groupOrderAndRows() {
        #expect(NavigationGroup.all.map(\.id) == [.today, .children, .system])
        #expect(NavigationGroup.all.map(\.items) == [[.today, .upNext, .work], [.students, .lessons], [.settings]])
        #expect(NavigationGroup.primaryTabs == [.today, .students, .attendance, .upNext])
    }

    @Test("Sidebar style A: two groups from the top, a line between, Settings pinned to the bottom")
    func sidebarGroupsAndPinnedRows() {
        #expect(NavigationGroup.sidebarGroups.map(\.id) == [.today, .children])
        #expect(NavigationGroup.sidebarGroups.map(\.items) == [[.today, .upNext, .work], [.students, .lessons]])
        #expect(NavigationGroup.pinnedItems == [.settings])
    }

    @Test("The Mac sidebar's list selects the row it lights: an alias selects its canonical row")
    func macSidebarListSelectsTheLitRow() {
        let rows = Set(NavigationGroup.sidebarGroups.flatMap(\.items) + NavigationGroup.pinnedItems)
        for (alias, target) in NavigationItem.aliases {
            #expect(RootSidebar.listRow(for: alias) == target, "\(alias)")
            #expect(rows.contains(RootSidebar.listRow(for: alias)), "\(alias) lights no row")
        }
        for item in rows {
            #expect(RootSidebar.listRow(for: item) == item)
        }
    }

    @Test(
        "Each row that left the sidebar opens inside its new home, on its view",
        arguments: [
            (NavigationItem.attendance, NavigationItem.attendance, ScreenLanding?.none),
            (.meetings, .students, nil),
            (.notes, .students, .wholeClass(.notes)),
            (.logs, .students, .wholeClass(.notes)),
            (.planningChecklist, .students, .wholeClass(.record)),
            (.curriculumMap, .students, .wholeClass(.record)),
            (.progressDashboard, .students, .wholeClass(.record)),
            (.lessonRecall, .students, .wholeClass(.record)),
            (.wholeClass, .students, .wholeClass(nil)),
            (.planningCalendar, .settings, .settings(.schoolCalendar)),
            (.perpetualCalendar, .settings, .settings(.schoolCalendar)),
            (.schedules, .settings, .settings(.schedules)),
            (.planningAgenda, .work, nil),
            (.smallSequencePlanner, .upNext, nil)
        ]
    )
    func movedRows(item: NavigationItem, home: NavigationItem, landing: ScreenLanding?) {
        #expect(item.canonical == home)
        #expect(item.landing == landing)
    }

    @Test("Work has its own row, behind More on iPhone, and the router opens it")
    func workRow() {
        #expect(NavigationItem.work.displayName == "Work")
        #expect(NavigationGroup.primaryTabs.contains(.work) == false)
        #expect(NavigationGroup.containing(.work)?.secondaryItems.contains(.work) == true)
        #expect(Restorer.resolve(navItemRaw: "work") == .init(item: .work))
        let router = AppRouter()
        router.navigateTo(.work)
        #expect(router.selectedNavItem == .work)
    }

    @Test("Settings is the last sidebar row, alone in its group")
    func settingsIsTheLastSidebarRow() {
        #expect(NavigationGroup.containing(.settings)?.id == .system)
        #expect(NavigationGroup.all.last?.items == [.settings])
    }

    // MARK: - Raw values are frozen

    @Test("Every raw value is byte-identical to what saved scenes hold")
    func rawValuesArePinned() {
        #expect(NavigationItem.allCases.count == 37)
        #expect(NavigationItem.today.rawValue == "today")
        #expect(NavigationItem.upNext.rawValue == "upNext")
        #expect(NavigationItem.work.rawValue == "work")
        #expect(NavigationItem.attendance.rawValue == "attendance")
        #expect(NavigationItem.note.rawValue == "note")
        #expect(NavigationItem.students.rawValue == "students")
        #expect(NavigationItem.parentReports.rawValue == "parentReports")
        #expect(NavigationItem.supplies.rawValue == "supplies")
        #expect(NavigationItem.procedures.rawValue == "procedures")
        #expect(NavigationItem.meetings.rawValue == "meetings")
        #expect(NavigationItem.lessons.rawValue == "lessons")
        #expect(NavigationItem.teachingAlbums.rawValue == "teachingAlbums")
        #expect(NavigationItem.stories.rawValue == "stories")
        #expect(NavigationItem.bookClub.rawValue == "bookClub")
        #expect(NavigationItem.more.rawValue == "more")
        #expect(NavigationItem.todos.rawValue == "todos")
        #expect(NavigationItem.planningChecklist.rawValue == "planningChecklist")
        #expect(NavigationItem.planningAgenda.rawValue == "planningAgenda")
        #expect(NavigationItem.planningProjects.rawValue == "planningProjects")
        #expect(NavigationItem.planningCalendar.rawValue == "planningCalendar")
        #expect(NavigationItem.progressDashboard.rawValue == "progressDashboard")
        #expect(NavigationItem.curriculumMap.rawValue == "curriculumMap")
        #expect(NavigationItem.lessonRecall.rawValue == "lessonRecall")
        #expect(NavigationItem.goingOut.rawValue == "goingOut")
        #expect(NavigationItem.smallSequencePlanner.rawValue == "smallSequencePlanner")
        #expect(NavigationItem.perpetualCalendar.rawValue == "perpetualCalendar")
        #expect(NavigationItem.community.rawValue == "community")
        #expect(NavigationItem.schedules.rawValue == "schedules")
        #expect(NavigationItem.resourceLibrary.rawValue == "resourceLibrary")
        #expect(NavigationItem.askAI.rawValue == "askAI")
        #expect(NavigationItem.logs.rawValue == "logs")
        #expect(NavigationItem.notes.rawValue == "notes")
        #expect(NavigationItem.settings.rawValue == "settings")
        #expect(NavigationItem.thisWeeksParsha.rawValue == "thisWeeksParsha")
        #expect(NavigationItem.parshaCalendar.rawValue == "parshaCalendar")
        #expect(NavigationItem.orders.rawValue == "orders")
        #expect(NavigationItem.wholeClass.rawValue == "wholeClass")
        #expect(Restorer.retiredOpenWorkNavItemRaw == "planningWork")
        #expect(Restorer.retiredNeedsLessonNavItemRaw == "needsLesson")
    }

    // MARK: - Selection restore

    @Test(
        "A saved navigation item lands on the destination it meant, on its view",
        arguments: [
            ("planningWork", NavigationItem.work, ScreenLanding?.none),
            ("needsLesson", .upNext, nil),
            ("planningAgenda", .work, nil),
            ("perpetualCalendar", .settings, .settings(.schoolCalendar)),
            ("planningCalendar", .settings, .settings(.schoolCalendar)),
            ("schedules", .settings, .settings(.schedules)),
            ("meetings", .students, nil),
            ("notes", .students, .wholeClass(.notes)),
            ("logs", .students, .wholeClass(.notes)),
            ("planningChecklist", .students, .wholeClass(.record)),
            ("curriculumMap", .students, .wholeClass(.record)),
            ("progressDashboard", .students, .wholeClass(.record)),
            ("lessonRecall", .students, .wholeClass(.record)),
            ("parshaCalendar", .today, .thisWeek(opensYearMap: true)),
            ("thisWeeksParsha", .today, .thisWeek(opensYearMap: false)),
            ("attendance", .attendance, nil),
            ("stories", .lessons, nil),
            ("procedures", .lessons, nil),
            ("resourceLibrary", .lessons, nil),
            ("goingOut", .today, nil),
            ("todos", .today, nil),
            ("bookClub", .today, nil),
            ("planningProjects", .today, nil),
            ("community", .today, nil),
            ("askAI", .today, nil),
            ("parentReports", .students, nil),
            ("more", .today, nil),
            ("note", .today, nil),
            ("orders", .today, nil),
            ("supplies", .today, nil),
            ("garbage", .today, nil)
        ]
    )
    func savedNavItemResolves(raw: String, item: NavigationItem, landing: ScreenLanding?) {
        let resolution = Restorer.resolve(navItemRaw: raw)
        #expect(resolution == .init(item: item, landing: landing))
    }

    @Test("Every retired row lands on a visible tab on iPhone")
    func retiredRowsLandOnVisibleTabs() {
        let visible = Set(NavigationGroup.primaryTabs + NavigationGroup.secondaryGroups.flatMap(\.secondaryItems))
        for alias in NavigationItem.aliases.keys {
            #expect(visible.contains(alias.canonical), "\(alias) restores to a hidden tab")
        }
    }

    @Test("A router jump to a retired row opens its new screen on its view, once")
    func routerJumpToRetiredRowSetsLanding() {
        let router = AppRouter()
        router.navigateTo(.curriculumMap)
        #expect(router.selectedNavItem == .curriculumMap)
        #expect(router.takePendingNavItem() == .students)
        #expect(router.screenLanding == .wholeClass(.record))
        // A screen asking for another landing doesn't take Whole class's.
        #expect(router.consumeScreenLanding { landing -> Bool? in
            if case .thisWeek = landing { return true }
            return nil
        } == nil)
        #expect(router.consumeScreenLanding { landing -> WholeClassTab?? in
            if case .wholeClass(let tab) = landing { return .some(tab) }
            return nil
        } == .some(.record))
        #expect(router.screenLanding == nil)

        router.navigateTo(.students)
        #expect(router.screenLanding == nil)
    }

    @Test("An unknown or missing saved item opens Today")
    func unknownSavedItemOpensToday() {
        #expect(Restorer.resolve(navItemRaw: "students") == .init(item: .students))
        #expect(Restorer.resolve(navItemRaw: "garbage") == .init(item: .today))
        #expect(Restorer.resolve(navItemRaw: nil) == .init(item: .today))
    }

    // MARK: - Restock

    @Test("Restock and Orders were taken out: both open Today and no group lists them")
    func restockTakenOut() {
        #expect(NavigationItem.supplies.canonical == .today)
        #expect(NavigationItem.orders.canonical == .today)
        #expect(NavigationGroup.containing(.supplies)?.id == .today)
        #expect(NavigationGroup.all.flatMap(\.items).contains(.supplies) == false)
        #expect(NavigationGroup.all.flatMap(\.items).contains(.orders) == false)
    }

    #if os(iOS)
    @Test("A full-size iPad's tab view always selects a tab it shows")
    func iPadSidebarSelectionIsAlwaysATab() {
        let visible = Set(NavigationGroup.all.flatMap(\.items))
        for item in NavigationItem.allCases {
            #expect(visible.contains(RootAdaptiveTabs.visibleSidebarTab(for: item)), "\(item)")
        }
        #expect(RootAdaptiveTabs.visibleSidebarTab(for: .more) == .today)
        #expect(RootAdaptiveTabs.visibleSidebarTab(for: .today) == .today)
        // Attendance is a Today button on iPad, not a sidebar row.
        #expect(RootAdaptiveTabs.visibleSidebarTab(for: .attendance) == .today)
    }
    #endif
}
