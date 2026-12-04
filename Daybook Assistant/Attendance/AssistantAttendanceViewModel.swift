// swiftlint:disable file_length
import Foundation
import CoreData
import OSLog
import Observation
import UIKit

/// One day's roster paired with whatever attendance record exists for each
/// student, if any. The day starts as today and moves with the arrows or the
/// date picker, past or future.
///
/// A morning runs in two phases. During **Arrival** a tap marks a child
/// present; switching to **Late** marks everyone still unmarked absent, and a
/// tap then turns an absent child tardy. Tapping again undoes the last tap.
///
/// Rows are *virtual* until marked: a student with no record yet shows as
/// unmarked without anything being inserted. Inserting a roster-wide set of
/// blank records on screen-open is what produced duplicate floods when two
/// devices opened the same day, and a third device would only make it worse.
@MainActor
@Observable
final class AssistantAttendanceViewModel { // swiftlint:disable:this type_body_length

    private static let logger = Logger.app(category: "attendance")

    /// One child on the day, with their record's values copied in.
    typealias Row = AttendanceRow

    /// Which part of the morning the taps are for.
    typealias Phase = AttendancePhase

    /// Why there is no school on `date`, when there isn't.
    enum DayOff: Equatable {
        case weekend
        /// A day off in the guide's school calendar, with its reason if given.
        case holiday(String?)
    }

    private(set) var rows: [Row] = []
    /// Bumped by every full load (a day change, an import), for work that
    /// follows the roll as a whole: rescheduling the arrival reminder.
    private(set) var loadGeneration = 0
    /// Bumped when she sets or removes a pickup time here (`setPickup`), for
    /// the pickup reminders (`EarlyPickupReminder`); other devices' arrive by
    /// import, which reloads.
    var pickupEdits = 0

    /// The children still to mark: those Close Arrival would mark absent
    /// (`AttendanceRow.closeArrivalMarks`). A child with no id, or a status
    /// a newer build added, shows unmarked but isn't counted, as Siri
    /// doesn't count her (bug hunt 2026-11-06, #11).
    var unmarkedCount: Int { rows.count(where: \.closeArrivalMarks) }
    /// How much of the class is in the room (late counts, left early
    /// doesn't), 0 to 1: the Cosmic background's stars.
    var hereFraction: Double {
        guard !rows.isEmpty else { return 0 }
        return Double(rows.count(where: \.isInRoom)) / Double(rows.count)
    }
    /// Bumped when her own mark (or closing arrival) leaves no one unmarked
    /// on a day that has arrived: the grid's ripple and the bar's "Everyone's
    /// here". Never by an import or a change of day.
    private(set) var completions = 0

    /// Whether `completions` going from `old` to `new` is a real finish. The
    /// screen reads it through an optional view model, so its first value
    /// arrives as nil to 0 when the model is made: that is a launch, not
    /// everyone being marked, and must not buzz or ring.
    nonisolated static func isCompletion(from old: Int?, to new: Int?) -> Bool {
        guard let old, let new else { return false }
        return new > old
    }

    /// A child just marked in after days away: "Welcome back, Maya" in the
    /// bar. Set only by her own marks, never an import or a change of day.
    private(set) var welcome: Welcome?

    /// The day on screen's school day of the year ("Day 37"), nil on a day
    /// off, before the first day, or before any mark this year has synced.
    private(set) var dayNumber: Int?
    var milestone: AttendanceSchoolDayCount.Milestone? { AttendanceSchoolDayCount.milestone(for: dayNumber) }
    @ObservationIgnored private var dayCounter = AttendanceDayCounter()

    /// The last failed save or bulk mark, else the last failed load. A save
    /// failure outlasts a successful reload (the change is still unsaved);
    /// a load failure clears on the next load that works.
    var errorMessage: String? { saveError ?? loadError }
    private var saveError: String?
    private var loadError: String?
    /// Set on weekends and on the guide's days off, which follow the notebook's
    /// school calendar (`SchoolDayChecker`): no marks are taken then.
    private(set) var dayOff: DayOff?
    /// She said school is in session on this day off, on this iPhone
    /// (`AssistantSchoolInSession`): the grid shows and marks save.
    private(set) var schoolConfirmedHere = false
    /// The share's first day with attendance: the grid pages no earlier (`canStepBack`).
    private(set) var earliestDay: Date?
    /// Set when the guide has locked this day: its rows are read-only.
    private(set) var isLocked = false
    /// The phase for the day on screen: Late once arrival closed here, or on
    /// another device, which shows as Close Arrival's automatic absences
    /// (`AttendanceLatePhase`). Reopening it here holds on this phone.
    private(set) var phase: Phase = .arrival
    /// Bumped when her own Close Arrival, Reopen or Undo changes the phase,
    /// for the bar's tap of feedback. `phase` itself is worked out again by
    /// every load, so an import that closed arrival elsewhere buzzed too.
    private(set) var phaseSwitches = 0
    /// The day's records read as arrival closed (`AttendanceLatePhase.closedAnywhere`):
    /// Close Arrival's automatic absences stand, or children this phone saw
    /// the close take in aren't all undone. So after Reopen Arrival the bar
    /// still offers the way back to Late with nobody left unmarked, also once
    /// every absence is resolved: it used to go with the last of them, and
    /// Reopen was one way (review of the 2026-10-20 fixes, (a) 3).
    private(set) var readsClosed = false
    /// Her last tap on the day on screen, while the next tap on the same
    /// tile can take it back (`tap`).
    private var lastTap: LastTap?
    /// Set by a tapped front-desk reminder with children still unmarked: the
    /// bar asks its Mark N Absent & Email question (`AssistantFrontDeskMail`),
    /// and clears it.
    var asksToCloseAndEmail = false
    /// The front-desk email for the day on screen.
    let frontDesk: AssistantFrontDesk
    /// The records the last Close Arrival marked absent, for its Undo.
    @ObservationIgnored private var lastLateBatch: [NSManagedObjectID] = []
    /// The last Close Arrival came after a Reopen Arrival on this phone, so
    /// its Undo reopens the day again rather than going by the records,
    /// where the first close's absences still stand (as Siri's Undo does,
    /// bug hunt 2026-11-06, #3; found in its Phase 4 review).
    @ObservationIgnored private var lastLateReopened = false

    /// The day on screen (start of day).
    private(set) var date: Date
    let context: NSManagedObjectContext
    private let container: NSPersistentCloudKitContainer?
    private let store: CDAttendanceStore
    /// Every record the day holds, CloudKit duplicates included, by student
    /// id: a pickup can sit on a copy that lost to another's mark
    /// (`AttendanceRow.leavesAt`).
    @ObservationIgnored private var copiesByStudentID: [String: [CDAttendanceRecord]] = [:]
    /// Records created since the last save, to put into the classroom share
    /// once that save gives them permanent IDs.
    private var createdSinceSave: [CDAttendanceRecord] = []
    /// Reloads the day when the guide's changes (or the whole class, on the
    /// first download) arrive from iCloud.
    @ObservationIgnored private(set) var importReloader: RemoteImportReloader?

    /// Where the Late phase is remembered; tests pass their own suite.
    private let defaults: UserDefaults
    /// The time now, which today and the days ahead are told by; tests fix it.
    private let now: () -> Date
    /// The calendar day the screen was last shown on, by `now`: a return
    /// after the day has turned goes to today (`reloadAfterAway`).
    @ObservationIgnored private var shownOn: Date
    /// The Sample Class is open: its one in-memory store has no imports to
    /// follow, so a Siri mark loads the day itself (`siriChanged`).
    private let isSampleClass: Bool

    init(
        context: NSManagedObjectContext,
        container: NSPersistentCloudKitContainer?,
        date: Date = Date(),
        defaults: UserDefaults = .standard,
        isSampleClass: Bool = false,
        now: @escaping () -> Date = Date.init
    ) {
        self.context = context
        self.isSampleClass = isSampleClass
        self.container = container
        self.defaults = defaults
        self.now = now
        self.shownOn = AppCalendar.shared.startOfDay(for: now())
        self.date = AppCalendar.shared.startOfDay(for: date)
        // The role is hardcoded rather than read from the membership row: this
        // app is only ever used by an assistant, and ClassroomPermissions is
        // what stops a mis-set membership from writing beyond attendance.
        self.store = CDAttendanceStore(context: context, role: .assistant)
        self.frontDesk = AssistantFrontDesk(context: context, container: container)
        self.importReloader = RemoteImportReloader { [weak self] in self?.load() }
    }

    /// Reloads the day whenever an import into the classroom's store finishes,
    /// until the calling task is cancelled. The screen's task calls this
    /// right after loading the day, so the screen is showing whatever scene
    /// change it last heard (a tab out of sight may not hear the return):
    /// nothing held from a trip away outlasts that load.
    ///
    /// A screen first shown with the app already in the background (the
    /// launch finishing after she swiped away) hears no scene change until
    /// she's back, so it starts away: imports wait for the return's load
    /// rather than reload in the background (bug hunt 2026-11-03, #22). Only
    /// the background: at launch the app is briefly inactive before it's
    /// active, and a screen started away then could miss the change back.
    /// `isInBackground`: tests say; nil asks the app.
    ///
    /// When the task ends (another tab), a reload still settling goes: the
    /// tab's return loads the day anyway, and it ran about a second after she
    /// left (#24).
    func followRemoteImports(into storeIdentifier: String, isInBackground: Bool? = nil) async {
        importReloader?.appReturned()
        if isInBackground ?? (UIApplication.shared.applicationState == .background) {
            importReloader?.appLeft()
        }
        await importReloader?.observeImports(into: storeIdentifier)
        importReloader?.dropSettlingReload()
    }

    /// The app left the screen (`isActive` false) or came back to it. Away,
    /// an import doesn't reload the day; back, the return-to-app reload
    /// (`AssistantReloadOnReturn`) shows it, and a reload held meanwhile is
    /// dropped rather than run as a second one.
    func followScene(isActive: Bool) {
        if isActive {
            importReloader?.appReturned()
        } else {
            importReloader?.appLeft()
        }
    }

    /// The app is in front again (`AssistantReloadOnReturn`). Back from the
    /// background, the day loads again (`reloadAfterAway`). Back from a
    /// moment that never reached the background (Control Center, a system
    /// alert, Siri over the app), it loads only when there's something to
    /// show: an import's reload held or still settling, a Siri mark held
    /// (`siriChanged`), or the day having turned. Every such flip used to
    /// load the whole day again (bug hunt 2026-11-03, #6).
    func returnedToApp(fromBackground: Bool) {
        let reloadDue = importReloader?.hasReloadDue ?? false
        followScene(isActive: true)
        let dayTurned = AppCalendar.shared.startOfDay(for: now()) != shownOn
        guard fromBackground || reloadDue || dayTurned else { return }
        reloadAfterAway()
    }

    /// A mark made with Siri: the day reloads now while the screen is on
    /// show, waits for the app's return while it's away (Siri over the app,
    /// or in the background), and isn't loaded while another tab is showing,
    /// whose return to this one loads it (bug hunt 2026-11-03, #6).
    ///
    /// In the Sample Class it loads now: the import listener that tells the
    /// screen on show from one away never starts there, so Siri's marks
    /// never showed on an open grid (bug hunt 2026-11-06, #12).
    func siriChanged() {
        if isSampleClass { return load() }
        importReloader?.changeArrived()
    }

    /// A tapped reminder: today on screen. Already on today with the app in
    /// front, the day is as a load would make it (imports reload it as they
    /// come), so it isn't loaded a second time beside the tap's own work
    /// (the front desk's email reads the day itself). Otherwise, today
    /// (bug hunt 2026-11-03, #6).
    func showToday() {
        guard !isToday || importReloader?.isAway != false else { return }
        load(now())
    }

    /// Holds remote reloads while a sheet is editing one of the rows.
    func pauseRemoteReloads(_ paused: Bool) {
        importReloader?.isPaused = paused
    }

    /// Whether this day's marks can be changed: the role may write
    /// attendance, and the guide hasn't locked the day. Worked out once per
    /// load; every tile reads it on every redraw.
    private(set) var canMark = false

    /// Whether this phone may write attendance at all: false while the guide
    /// has her as View only, whatever the day. Its saves would stay on the
    /// phone, so the front desk's email and ParentLocker's sends aren't
    /// offered either (bug hunt 2026-11-06, #6). Worked out once per load.
    private(set) var roleMayWrite = false

    /// Everyone's names as the classroom's list has them, read once per load
    /// (an import reloads, so a rename on another device shows), for who
    /// made each mark and who sent the front-desk email.
    private(set) var names = ClassroomNames.Snapshot()

    private func refreshNames() {
        let current = ClassroomNames.snapshot(in: context)
        if current != names { names = current }
    }

    var isToday: Bool { AppCalendar.shared.isDate(date, inSameDayAs: now()) }

    /// A day after today: only absences (a known vacation, an appointment)
    /// and notes can be marked ahead.
    var isFuture: Bool { date > AppCalendar.shared.startOfDay(for: now()) }

    /// The statuses the long-press menu offers on the day on screen.
    var menuStatuses: [AttendanceStatus] {
        [.present, .absent, .tardy, .leftEarly, .unmarked].filter { Self.allows($0, on: date, now: now()) }
    }

    /// What a tap on `row` does today, or nil when it does nothing: a present
    /// child during Late, and every tap on a day ahead. Right after her tap
    /// on the tile, the mark from before it (`tap`).
    func statusAfterTap(for row: Row) -> AttendanceStatus? {
        statusAfterTap(for: row, isFuture: isFuture)
    }

    /// `statusAfterTap(for:)` with `isFuture` already worked out: the grid
    /// reads it once per redraw, not once per tile.
    func statusAfterTap(for row: Row, isFuture: Bool) -> AttendanceStatus? {
        guard !isFuture, let next = Self.statusAfterTap(from: row.status, in: phase) else { return nil }
        return restorable(for: row)?.before.values.status ?? next
    }

    /// A readable name for the day on screen, for messages.
    private var dayPhrase: String {
        isToday ? "today" : date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
    /// Shows `newDate` (any day, school or not), or reloads the current one.
    /// "School Is in Session Today", after she said yes: the day on screen
    /// counts as a school day on this iPhone, and the grid comes up.
    func confirmSchoolInSession() {
        AssistantSchoolInSession.confirm(date, now: now(), defaults: defaults)
        load()
    }

    func load(_ newDate: Date? = nil) {
        if let newDate {
            let day = AppCalendar.shared.startOfDay(for: newDate)
            if day != date {
                lastLateBatch = []
                lastLateReopened = false
                forgetLastTap()
            }
            date = day
        }
        earliestDay = AssistantDayRoll.earliestRecordDay(in: context)
        schoolConfirmedHere = AssistantSchoolInSession.isConfirmed(date, defaults: defaults)
        dayOff = schoolConfirmedHere ? nil : Self.dayOff(on: date, in: context)
        loadGeneration &+= 1
        isLocked = store.isLocked(date)
        // The lock just read, not read again by `canWrite(on:)` (#23).
        roleMayWrite = store.roleMayWrite
        canMark = roleMayWrite && !isLocked
        frontDesk.load(date)
        refreshNames()

        let (fetched, closedAnywhere) = fetchDay()
        readsClosed = closedAnywhere
        phase = AttendanceLatePhase.isLate(on: date, closedAnywhere: closedAnywhere, defaults: defaults)
            ? .late : .arrival
        let records = fetched.deduplicatedPerStudentDay()
        copiesByStudentID = Dictionary(grouping: fetched, by: \.studentID)

        // The day's roll, not today's: a child who has since left still shows
        // on the days she was here, and anyone with a record that day shows
        // whatever their dates say (`AttendanceRoster`).
        let students = AssistantDayRoll.students(
            on: date, recordStudentIDs: Set(records.map(\.studentID)), in: context
        )
        // Siri marks today only, so its names follow today's roll.
        if isToday { AssistantSiriVocabulary.refresh(for: students) }

        let byStudent = Dictionary(records.map { ($0.studentID, $0) }, uniquingKeysWith: { first, _ in first })

        let gridNames = AttendanceGridNames.names(for: students)
        let returning = dayOff == nil ? AttendanceWelcomeBack.returning(on: date, in: context) : [:]
        rows = students.map { student in
            let key = student.id?.uuidString ?? ""
            return Row(
                student: student,
                record: byStudent[key],
                copies: copiesByStudentID[key] ?? [],
                shortName: gridNames[student.objectID] ?? student.shortName,
                day: date,
                daysAway: returning[key]
            )
        }
        if case .counted(let number) = dayCounter.count(
            date, isDayOff: dayOff != nil, current: dayNumber, in: context
        ) {
            dayNumber = number
        }
    }

    /// The day's records, every copy, and whether arrival reads as closed
    /// from them: closed on another device (its automatic absences), or this
    /// phone saw it closed and the children who carried them aren't all
    /// unmarked again (an Undo), as `CDAttendanceStore.arrivalClosed` reads
    /// it. A failed load reads nothing, so it forgets nothing either.
    private func fetchDay() -> (records: [CDAttendanceRecord], closedAnywhere: Bool) {
        do {
            let fetched = try store.loadRecords(for: date)
            loadError = nil
            let noted = AttendanceEmailLog.arrivalClosedAt(on: date, in: context)
            let closed = AttendanceLatePhase.closedAnywhere(
                on: date, records: fetched, closedAt: noted, defaults: defaults
            )
            return (fetched, closed)
        } catch {
            Self.logger.error("Loading attendance failed: \(error.localizedDescription, privacy: .public)")
            loadError = "Couldn't load the attendance for \(dayPhrase). Pull down to try again."
            return ([], false)
        }
    }

    /// The screen is back after being away: its tab shown again (the
    /// screen's `.task`) or the app back in front (`AssistantReloadOnReturn`).
    /// Both call this, since a tab out of sight may not hear the app come
    /// back. When the calendar day has turned since she was last here, the
    /// grid goes to today, whatever day it was left on: left on Restock
    /// overnight, or on last Friday, her taps the next morning changed
    /// yesterday's marks (bug hunt 2026-10-20, #1). Within the day, a day
    /// she picked stays.
    func reloadAfterAway() {
        let today = AppCalendar.shared.startOfDay(for: now())
        defer { shownOn = today }
        load(today == shownOn ? nil : today)
    }

    /// A tap on `row`'s tile: what `statusAfterTap` says. Returns whether it
    /// marked anything, so a tap that does nothing (VoiceOver's double tap on
    /// a present child during Late) leaves Close Arrival's Undo be.
    ///
    /// The mark from before her tap is kept while that tap is the last change
    /// on the day: the next tap on the same tile puts it back exactly
    /// (`CDAttendanceStore.revert`), reason, time and who made it. A stray tap
    /// on "Absent, Sick" made the child present and lost the reason, and a
    /// second tap cleared the mark (bug hunt 2026-10-20, #3). Another tile's
    /// tap, a menu, Close Arrival, a reopen, an Undo of a close, a change of
    /// day, or the record changing since (an import) drop it.
    @discardableResult
    func tap(_ row: Row) -> Bool {
        guard !isFuture, let next = Self.statusAfterTap(from: row.status, in: phase) else { return false }
        if let last = restorable(for: row) { return restore(last, for: row) }
        forgetLastTap()
        return mark(next, for: row, remembering: true)
    }

    /// Sets any status directly (the long-press menu), creating the record on
    /// the first mark.
    func setStatus(_ status: AttendanceStatus, for row: Row) {
        forgetLastTap()
        mark(status, for: row)
    }

    /// Sets `status` on `row`'s record, creating it on the first mark.
    /// `remembering`: a tap's, kept for the next tap on the tile to take back
    /// when the child was marked before it. Returns whether it marked.
    @discardableResult
    private func mark(_ status: AttendanceStatus, for row: Row, remembering: Bool = false) -> Bool {
        guard !reloadIfGone(row) else { return false }
        guard canMark, Self.allows(status, on: date, now: now()) else { return false }
        do {
            // The store's one mark, with the rules every path follows:
            // clearing goes through every copy of the day, or a duplicate's
            // mark would win the child straight back (`CDAttendanceStore.mark`).
            guard let outcome = try storeMark(status, for: row), let record = outcome.record else { return false }
            let wasHere = Self.isHere(outcome.previous)
            let before = outcome.wasMarked ? outcome.before : nil
            persist(updating: [record])
            guard saveError == nil else { return true }
            // After the save, so the snapshots carry the record's lasting id.
            if remembering, let before {
                lastTap = LastTap(
                    studentID: row.id,
                    before: AttendanceRecordSnapshot(objectID: record.objectID, values: before),
                    after: AttendanceRecordSnapshot(record)
                )
            }
            if row.daysAway != nil, !wasHere, Self.comesIn(status) { welcome = Welcome(name: row.shortName) }
            return true
        } catch {
            Self.logger.error("Marking failed: \(error.localizedDescription, privacy: .public)")
            saveError = "Couldn't save that mark. Try again."
            return false
        }
    }

    /// `CDAttendanceStore.mark(student:…)` for `row` on the day on screen,
    /// the rules every path follows. A record it made joins
    /// `createdSinceSave`. A refusal means the day changed since the load
    /// (locked, made a day off, the child gone from the roll), so the day
    /// reloads and the grid says why; nil then. A day off the screen already
    /// shows (`dayOff`, the day-off view in place of the grid) is its own
    /// warning, as the notebook's banner is; one made since the load is
    /// refused, and the reload shows it.
    private func storeMark(
        _ status: AttendanceStatus, reason: AbsenceReason? = nil, for row: Row
    ) throws -> AttendanceMarkOutcome? {
        do {
            let outcome = try store.mark(
                student: row.student, status: status, reason: reason, on: date, now: now(),
                dayOffConfirmed: dayOff != nil || schoolConfirmedHere
            )
            if outcome.created, let record = outcome.record { createdSinceSave.append(record) }
            return outcome
        } catch let refusal as AttendanceMarkRefusal {
            load()
            saveError = refusal.userMessage
            return nil
        }
    }

    /// Her last tap, kept while the next tap on its tile can put back the
    /// mark from before it.
    struct LastTap {
        let studentID: UUID
        let before: AttendanceRecordSnapshot
        let after: AttendanceRecordSnapshot
    }

    /// Any change but a tap's ends the chance to take one back. Set only when
    /// there is one: every set redraws the grid.
    private func forgetLastTap() {
        if lastTap != nil { lastTap = nil }
    }

    /// `lastTap`, when it's `row`'s and still the last change on its record:
    /// the record and the tile still hold what the tap left.
    private func restorable(for row: Row) -> LastTap? {
        guard let last = lastTap, last.studentID == row.id, row.status == last.after.values.status,
              let record = try? context.existingObject(with: last.after.objectID) as? CDAttendanceRecord,
              !record.isDeleted, last.after.matches(record) else { return nil }
        return last
    }

    /// Puts back the mark from before her last tap, as a tap: saved, its
    /// tile redrawn, and a child coming back in welcomed.
    private func restore(_ last: LastTap, for row: Row) -> Bool {
        forgetLastTap()
        guard !reloadIfGone(row), canMark,
              let record = try? context.existingObject(with: last.after.objectID) as? CDAttendanceRecord,
              store.revert(record, to: last.before, ifStill: last.after) else { return false }
        persist(updating: [record])
        let status = last.before.values.status
        if row.daysAway != nil, !Self.isHere(row.status), Self.comesIn(status), saveError == nil {
            welcome = Welcome(name: row.shortName)
        }
        return true
    }

    /// Whether Mark N Absent & Email may open the email after its close:
    /// only once arrival has closed with nobody on the roll left unmarked. A
    /// close that failed (a save refused, the day locked meanwhile) opened it
    /// anyway, and the email left out the children still unmarked (bug hunt
    /// 2026-10-20, #4). When it may not, the line above the grid says why:
    /// the lock, the failed save, or that the email didn't open.
    ///
    /// Judged by what the store holds, by Close Arrival's own rule: the
    /// grid's rows said "unmarked" for a child Close Arrival can't mark (no
    /// id, a newer build's status), and for one another device marked in the
    /// second before her yes, so the email never opened and the error said
    /// the close had failed (bug hunt 2026-11-06, #11). Such a child's tile,
    /// still showing her as unmarked, is brought up to date.
    func emailCanFollowClose() -> Bool {
        guard phase == .late, !storeHasChildToClose() else {
            if saveError == nil, !isLocked {
                saveError = "Couldn't mark everyone absent, so the email didn't open. Try again."
            }
            return false
        }
        if rows.contains(where: { !$0.studentIsGone && $0.closeArrivalMarks }) { load() }
        return true
    }

    /// Whether a child on the grid is still one Close Arrival would mark, by
    /// the day's records as the store holds them now (an unreadable day
    /// counts as yes).
    private func storeHasChildToClose() -> Bool {
        guard let records = try? store.loadRecords(for: date).deduplicatedPerStudentDay() else { return true }
        let byStudent = Dictionary(records.map { ($0.studentID, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.contains { row in
            guard !row.studentIsGone, let id = row.student.id?.uuidString else { return false }
            return AttendanceDeduplication.closeArrivalMarks(byStudent[id])
        }
    }

    /// Closes arrival: every child still unmarked is marked absent. Returns
    /// how many it marked, for the Undo bar.
    @discardableResult
    func beginLate() -> Int {
        guard canMark, !isFuture, phase == .arrival else { return 0 }
        // Locked since the day loaded: the store would mark no one, and
        // arrival used to close anyway. The reload shows the lock ("Your
        // guide has locked this day.") and takes the control away.
        guard store.canWrite(on: date) else {
            load()
            return 0
        }
        let changed: [CDAttendanceRecord]
        do {
            let students = rows.filter { !$0.studentIsGone }.map(\.student)
            changed = try store.markUnmarkedAbsent(for: date, students: students)
        } catch {
            // Nothing was marked, so arrival stays open (it used to go to
            // Late with the rest still unmarked).
            Self.logger.error("Closing arrival failed: \(error.localizedDescription, privacy: .public)")
            saveError = "Couldn't mark the rest absent. Try again."
            return 0
        }
        phase = .late
        phaseSwitches += 1
        forgetLastTap()
        lastLateReopened = AttendanceLatePhase.isReopened(on: date, defaults: defaults)
        AttendanceLatePhase.setLate(true, on: date, defaults: defaults)
        // The close's time, for every device's Late rule: one note a day,
        // saved and put into the classroom share with the marks (`persist`
        // files every classroom record the save inserts, `AssistantSave`).
        store.recordArrivalClosed(on: date)
        // Siri's last change is from before arrival closed: "Undo that" now
        // would put back an older voice mark, not this.
        SiriAttendanceChange.forget(ifOn: date, defaults: defaults)
        createdSinceSave.append(contentsOf: changed.filter(\.isInserted))
        persist(updating: changed)
        lastLateBatch = changed.map(\.objectID)
        return changed.count
    }

    /// Back to Arrival. Reopen Arrival (no `undo`) is on purpose: marks stay
    /// as they are, and it holds on this phone even where another device's
    /// Close Arrival shows on the records (`AttendanceLatePhase.reopen`). The
    /// children the close took in stay remembered, so the bar offers Close
    /// Arrival as the way back to Late (`showsArrivalControl`).
    /// Close Arrival's Undo (`undo`) puts the children it marked absent (and
    /// still are) back to unmarked, and the day follows the records again:
    /// a Close Arrival made on another device since still counts. Undo used
    /// to reopen on purpose, and the guide's later close was ignored here.
    /// A close made after a Reopen Arrival here is the exception: its Undo
    /// reopens the day again, as it was (bug hunt 2026-11-06, #3).
    /// Either way the day's arrival-closed notes go, the guide's too, and
    /// the delete is saved (plan "Tide list clean-up 2026-11", D3).
    /// Returns whether it went back: false on a day locked meanwhile, whose
    /// absences stand, so a ParentLocker send waiting on them goes ahead.
    @discardableResult
    func returnToArrival(undo: Bool = false) -> Bool {
        // A day locked since arrival closed stays as it was: its absences
        // can't be put back, so reopening arrival would only mislead.
        guard canMark else { return false }
        guard store.canWrite(on: date) else {
            load()
            return false
        }
        let before = phase
        let batch = lastLateBatch
        let reopenedBefore = lastLateReopened
        lastLateBatch = []
        lastLateReopened = false
        forgetLastTap()
        guard undo else {
            phase = .arrival
            if before != phase { phaseSwitches += 1 }
            AttendanceLatePhase.reopen(on: date, defaults: defaults)
            // Its only change in the store. A save that fails says nothing:
            // the day reads open or closed from its records, never the note.
            if store.deleteArrivalClosedNotes(on: date) > 0 { save(quietly: true) }
            return true
        }
        if reopenedBefore {
            AttendanceLatePhase.reopen(on: date, defaults: defaults)
        } else {
            AttendanceLatePhase.setLate(false, on: date, defaults: defaults)
        }
        var reverted: [CDAttendanceRecord] = []
        for id in batch {
            // Still Close Arrival's own absence: a child marked "Absent,
            // Sick" since keeps the reason, rather than going back to unmarked.
            guard let record = try? context.existingObject(with: id) as? CDAttendanceRecord,
                  store.undoAutomaticAbsence(record) else { continue }
            reverted.append(record)
        }
        store.deleteArrivalClosedNotes(on: date)
        // Saved only: the load below redraws every row and works out the
        // phase, which `persist` would do first for the reverted rows (#24).
        save()
        // The copies the Undo cleared too, and the phase the records now give.
        load()
        if before != phase { phaseSwitches += 1 }
        return true
    }

    /// Absent with a reason (or none), in one save: the menu's Absent
    /// choices. Allowed on days ahead, for a known vacation or appointment.
    func markAbsent(reason: AbsenceReason, for row: Row) {
        forgetLastTap()
        guard !reloadIfGone(row) else { return }
        guard canMark, Self.allows(.absent, on: date, now: now()) else { return }
        do {
            guard let record = try storeMark(.absent, reason: reason, for: row)?.record else { return }
            persist(updating: [record])
        } catch {
            Self.logger.error("Marking absent failed: \(error.localizedDescription, privacy: .public)")
            saveError = "Couldn't save that mark. Try again."
        }
    }

    /// Writes `day`'s note for a student (the day on screen when nil),
    /// creating the record if there is none yet. Empty text removes the note.
    func setNote(_ text: String?, for row: Row, on day: Date? = nil) {
        editRecord(for: row, on: day, failure: "Couldn't save that note. Try again.") { store, record in
            store.updateNote(record, to: text)
        }
    }

    /// Writes one of a record's values that isn't its mark (the note, the
    /// pickup time), creating the record if there is none yet. `update`
    /// returns whether it changed anything; when it didn't, a record made
    /// just for it is dropped rather than left blank for the next save.
    /// Returns whether it saved.
    ///
    /// `day` is the day the sheet was opened on (the day on screen when
    /// nil): a reminder tapped or the morning coming round while it was
    /// open moves the grid on, and the note used to land on the new day.
    @discardableResult
    func editRecord(
        for row: Row,
        on day: Date? = nil,
        failure: String,
        _ update: (CDAttendanceStore, CDAttendanceRecord) -> Bool
    ) -> Bool {
        forgetLastTap()
        let day = day.map { AppCalendar.shared.startOfDay(for: $0) } ?? date
        let isOnScreen = day == date
        guard !reloadIfGone(row), isOnScreen ? canMark : store.canWrite(on: day) else { return false }
        do {
            guard let record = try store.ensureRecord(for: row.student, on: day) else { return false }
            let isNew = record.isInserted
            guard update(store, record) else {
                if isNew { context.delete(record) }
                return false
            }
            if isNew { createdSinceSave.append(record) }
            // Another day's record is no row on screen.
            persist(updating: isOnScreen ? [record] : [])
            return saveError == nil
        } catch {
            Self.logger.error("Saving a record failed: \(error.localizedDescription, privacy: .public)")
            saveError = failure
            return false
        }
    }

    /// Saves, puts new records into the classroom share, and redraws the
    /// rows for `records`. Only those rows: the rest of the day hasn't
    /// changed, and a full `load()` (every student, every record, the
    /// calendar and the lock) after each tap was most of a tap's cost.
    private func persist(updating records: [CDAttendanceRecord]) {
        guard save() else { return }
        // A record made since the load joins the day's copies, so Close
        // Arrival's own absences count until the next load.
        for record in records where copiesByStudentID[record.studentID]?.contains(record) != true {
            copiesByStudentID[record.studentID, default: []].append(record)
        }
        let copies = copiesByStudentID.values.flatMap { $0 }
        // Who carries Close Arrival's absence now (a close here, a tap on
        // one of them), and the phase that gives, as a load would read it.
        let closedAnywhere = AttendanceLatePhase.closedAnywhere(
            on: date, records: copies,
            closedAt: AttendanceEmailLog.arrivalClosedAt(on: date, in: context), defaults: defaults
        )
        readsClosed = closedAnywhere
        phase = AttendanceLatePhase.isLate(on: date, closedAnywhere: closedAnywhere, defaults: defaults)
            ? .late : .arrival
        let wasOpen = unmarkedCount > 0
        updateRows(for: records)
        if wasOpen, unmarkedCount == 0, !rows.isEmpty, !isFuture { completions += 1 }
        // The year's first mark, made here, gives the First Day its number
        // now rather than at the next reload (bug hunt 2026-10-20, #6).
        if dayNumber == nil, dayOff == nil,
           case .counted(let number) = dayCounter.count(date, isDayOff: false, current: nil, in: context) {
            dayNumber = number
        }
    }

    /// Saves and puts new records into the classroom share. Returns whether
    /// the save went through. `quietly`: a failure is logged, not shown.
    @discardableResult
    private func save(quietly: Bool = false) -> Bool {
        // A failed save here is this phone's own store refusing the change,
        // not the network: iCloud sending is the sync line's business, and it
        // retries by itself. The change stays pending, so the next mark's
        // save tries it again.
        guard AssistantSave.save(context, container: container, created: createdSinceSave) else {
            if quietly {
                Self.logger.error("Saving the day's taken-back arrival-closed note failed; the next save tries again")
            } else {
                saveError = "Couldn't save that change. Try again."
            }
            return false
        }
        saveError = nil
        createdSinceSave = []
        frontDesk.marksChanged()
        return true
    }

    /// Rebuilds the rows whose student's record is among `records`.
    private func updateRows(for records: [CDAttendanceRecord]) {
        guard !records.isEmpty else { return }
        let byStudent = Dictionary(records.map { ($0.studentID, $0) }, uniquingKeysWith: { first, _ in first })
        rows = rows.map { row in
            guard !row.studentIsGone, let key = row.student.id?.uuidString, let record = byStudent[key] else {
                return row
            }
            return Row(
                student: row.student, record: record, copies: copiesByStudentID[key] ?? [],
                shortName: row.shortName, day: date, daysAway: row.daysAway
            )
        }
    }
}
