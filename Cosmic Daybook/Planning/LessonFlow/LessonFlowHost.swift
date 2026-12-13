// LessonFlowHost.swift
// Start and Finish, the same on every surface that gives a lesson (plan
// "Giving a lesson", step 2): Today's rows, Up next's lesson page, the
// teaching view, wrap-up and the child's page. A surface only sets
// `request`; this hosts everything after it.
//
// - Start on a lesson planned for another day (or for no day) asks once,
//   "Give it now?", then moves it into today and starts it. The running
//   list fills the day it left on its own.
// - Start with nothing to ask (`UpNextStartAnswers.asks`) is one tap: it
//   stamps the start time. Otherwise the slim Start sheet opens.
// - The Start sheet's moves: the whole group to the next school day, or the
//   children not here onto the lesson later today or on the next school day
//   (`TodayAbsentMover`, with Undo on the toast).
// - Finish opens "How did it go?" (`GivenSheet`), without the earlier
//   practice already answered at Start.

import CoreData
import SwiftUI

/// What a surface asks the lesson flow for: a plan to start or to finish.
enum LessonFlowRequest: Hashable, Identifiable {
    case start(NSManagedObjectID)
    /// Finish, recorded on `day` (nil: today).
    case finish(NSManagedObjectID, on: Date? = nil)

    var id: Self { self }

    var planObjectID: NSManagedObjectID {
        switch self {
        case .start(let id), .finish(let id, _): id
        }
    }
}

/// When a lesson was started, and Undo Start, read and written the one way.
@MainActor
enum LessonFlowStarts {
    /// When the plan was started today, else nil. The ledger keeps a start
    /// for a week; one from an earlier day doesn't count.
    static func started(
        _ plan: CDLessonAssignment, ledger: UpNextLedger, now: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) -> Date? {
        guard let id = plan.id?.uuidString.uppercased(), let started = ledger.started[id],
              calendar.isDate(started, inSameDayAs: now) else { return nil }
        return started
    }

    /// Stamps (or with nil takes back) the start, in one save.
    @discardableResult
    static func set(
        _ date: Date?, plan: CDLessonAssignment, ledger: UpNextLedger,
        context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) -> Bool {
        guard let id = plan.id?.uuidString else { return false }
        ledger.withRecords(in: context).setStarted(date, planID: id)
        return saveCoordinator.save(context, reason: date == nil ? "Undo Start" : "Start a lesson")
    }

    /// "Started 9:22".
    static func line(_ date: Date) -> String {
        "Started \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// The Give it now? message for a plan that isn't on today.
    static func giveNowMessage(planned day: Date?, today: Date, calendar: Calendar = AppCalendar.shared) -> String {
        guard let day else { return "It isn't on a day yet. This puts it on today and starts it." }
        let name = day.formatted(.dateTime.weekday(.wide))
        let when = calendar.isDate(day, inSameDayAs: today)
            ? "today" : (day < today ? "\(name), which has passed" : name)
        return "It's planned for \(when). This moves it into today and starts it."
            + (day > today ? " Up next fills \(name)'s place." : "")
    }
}

struct LessonFlowHost: ViewModifier {
    @Binding var request: LessonFlowRequest?
    let model: UpNextTodayModel
    /// The sheet's lesson for a plan (names, earlier practice), as the surface builds it.
    let makeGiven: (CDLessonAssignment) -> UpNextGiven
    /// After anything is saved, with a line to show (nil: nothing to say).
    let onChange: (String?) -> Void
    /// How did it go? closed with Cancel.
    var onFinishCancelled: (() -> Void)?

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies

    @State private var starting: UpNextGiven?
    @State private var finishing: UpNextGiven?
    /// Whether How did it go? closed by its own Done or Cancel, not a swipe.
    @State private var finishClosed = false
    @State private var giveNow: GiveNowAsk?

    struct GiveNowAsk: Identifiable {
        let planObjectID: NSManagedObjectID
        let message: String
        var id: NSManagedObjectID { planObjectID }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, new in
                guard let new else { return }
                request = nil
                handle(new)
            }
            .confirmationDialog("Give it now?", item: $giveNow, titleVisibility: .visible) { ask in
                Button("Give It Now") { moveIntoToday(ask.planObjectID) }
                Button("Cancel", role: .cancel) { giveNow = nil }
            } message: { ask in
                Text(ask.message)
            }
            .sheet(item: $starting) { given in
                UpNextStartSheet(
                    given: given,
                    onSettle: settle,
                    onOutcome: { outcome in
                        starting = nil
                        begin(given, outcome)
                    },
                    onCancel: { starting = nil },
                    readyChecks: model.readyChecks(for: given)
                )
            }
            .sheet(item: $finishing, onDismiss: {
                // Swiped away (allowed only before any answer): that's Cancel too.
                if !finishClosed { onFinishCancelled?() }
                finishClosed = false
            }) { given in
                GivenSheet(model: model, given: given) { line in
                    finishClosed = true
                    finishing = nil
                    if let line { onChange(line) } else { onFinishCancelled?() }
                }
            }
    }

    // MARK: - Requests

    private func plan(_ objectID: NSManagedObjectID) -> CDLessonAssignment? {
        guard let plan = viewContext.existing(CDLessonAssignment.self, objectID), !plan.isDeleted,
              plan.lesson != nil, !plan.isPresented else { return nil }
        return plan
    }

    private func handle(_ request: LessonFlowRequest) {
        guard let plan = plan(request.planObjectID) else { return }
        switch request {
        case .start:
            let today = AppCalendar.startOfDay(Date())
            if let day = plan.scheduledFor, AppCalendar.shared.isDate(day, inSameDayAs: today) {
                start(plan)
            } else {
                giveNow = GiveNowAsk(
                    planObjectID: plan.objectID,
                    message: LessonFlowStarts.giveNowMessage(planned: plan.scheduledFor, today: today)
                )
            }
        case .finish(_, let day):
            var given = withoutAnsweredPractice(makeGiven(plan), plan: plan)
            if let day, !AppCalendar.shared.isDate(day, inSameDayAs: given.day) {
                given.day = AppCalendar.startOfDay(day)
                given.otherDay = nil
            }
            finishClosed = false
            finishing = given
        }
    }

    /// Give it now: the lesson comes into today and starts.
    private func moveIntoToday(_ objectID: NSManagedObjectID) {
        giveNow = nil
        guard let plan = plan(objectID) else { return }
        plan.schedule(onDay: AppCalendar.startOfDay(Date()))
        guard saveCoordinator.save(viewContext, reason: "Give a lesson now") else { return }
        onChange(nil)
        start(plan)
    }

    /// One tap when there's nothing to ask, else the Start sheet.
    private func start(_ plan: CDLessonAssignment) {
        let given = makeGiven(plan)
        if UpNextStartAnswers.asks(given, readyChecks: model.readyChecks(for: given)) {
            starting = given
        } else {
            markStarted(plan)
        }
    }

    private func markStarted(_ plan: CDLessonAssignment) {
        guard LessonFlowStarts.set(
            Date(), plan: plan, ledger: model.ledger, context: viewContext, saveCoordinator: saveCoordinator
        ) else { return }
        onChange("Started")
    }

    private func settle(_ answers: [NSManagedObjectID: PracticeAnswer]) -> Bool {
        do {
            try LessonRecorder.settle(answers, context: viewContext, saveCoordinator: saveCoordinator)
            return true
        } catch {
            return false
        }
    }

    private func begin(_ given: UpNextGiven, _ outcome: UpNextStartAnswers.Outcome) {
        guard let plan = plan(given.planObjectID) else { return }
        switch outcome {
        case .moveGroup:
            let name = nextDayName
            plan.schedule(onDay: nextSchoolDay, keepingTimeUsing: AppCalendar.shared)
            // Moved to a new day: earlier practice's check-in comes before it.
            PracticeCheckInTiming.followPlannedLessons([plan], in: viewContext)
            guard saveCoordinator.save(viewContext, reason: "Bump lesson to tomorrow") else { return }
            onChange("Moved to \(name)")
        case .start(let without, let laterToday):
            if !without.isEmpty { move(without, from: plan, laterToday: laterToday, names: given.children) }
            markStarted(plan)
        }
    }

    // MARK: - Moving children

    private var nextSchoolDay: Date {
        SchoolCalendarService.shared.nextSchoolDaySync(after: AppCalendar.startOfDay(Date()), using: viewContext)
    }

    private var nextDayName: String {
        TodayBumpDay.name(for: nextSchoolDay, today: Date(), calendar: AppCalendar.shared)
    }

    /// The children not here onto the lesson later today or on the next school day.
    private func move(
        _ children: Set<UUID>, from plan: CDLessonAssignment, laterToday: Bool, names: [UpNextRecordChild]
    ) {
        let day = laterToday ? AppCalendar.startOfDay(Date()) : nextSchoolDay
        let when = laterToday ? "later today" : nextDayName
        let nameByID = Dictionary(names.map { ($0.id.uppercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        do {
            guard let receipt = try TodayAbsentMover.moveAbsent(
                from: [plan], absent: children, to: day, context: viewContext, saveCoordinator: saveCoordinator
            ) else { return }
            onChange(nil)
            let moved = receipt.movedStudentIDs.map { nameByID[$0.uuidString.uppercased()] ?? "A child" }.sorted()
            dependencies.toastService.show(
                "\(PresentationSessionSummary.list(moved)) gets it \(when)",
                type: .success, duration: 6,
                undoAction: { undoMove(receipt) }
            )
        } catch {
            dependencies.toastService.showError(PresentationFailureMessage.message(
                for: error, fallback: TodayAbsentMover.MoveError.saveFailed.errorDescription ?? ""
            ))
        }
    }

    private func undoMove(_ receipt: TodayAbsentMover.Receipt) {
        do {
            try TodayAbsentMover.undo(receipt, context: viewContext, saveCoordinator: saveCoordinator)
            onChange(nil)
        } catch {
            dependencies.toastService.showError(PresentationFailureMessage.message(
                for: error, fallback: TodayAbsentMover.MoveError.undoSaveFailed.errorDescription ?? ""
            ))
        }
    }

    // MARK: - Finish

    /// Earlier practice answered at Start isn't asked again: a piece touched
    /// since the lesson started is left off the sheet.
    private func withoutAnsweredPractice(_ given: UpNextGiven, plan: CDLessonAssignment) -> UpNextGiven {
        guard let started = LessonFlowStarts.started(plan, ledger: model.ledger.withRecords(in: viewContext))
        else { return given }
        var given = given
        given.children = given.children.map { child in
            var child = child
            child.earlierPractice.removeAll { practice in
                guard let work = viewContext.existing(CDWorkModel.self, practice.workObjectID) else { return true }
                return !work.status.isOpen || (work.lastTouchedAt.map { $0 >= started } ?? false)
            }
            return child
        }
        return given
    }
}

extension View {
    /// Hosts Start and Finish for `request` (`LessonFlowHost`).
    func lessonFlow(
        _ request: Binding<LessonFlowRequest?>, model: UpNextTodayModel,
        makeGiven: @escaping (CDLessonAssignment) -> UpNextGiven,
        onFinishCancelled: (() -> Void)? = nil,
        onChange: @escaping (String?) -> Void
    ) -> some View {
        modifier(LessonFlowHost(
            request: request, model: model, makeGiven: makeGiven, onChange: onChange,
            onFinishCancelled: onFinishCancelled
        ))
    }
}
