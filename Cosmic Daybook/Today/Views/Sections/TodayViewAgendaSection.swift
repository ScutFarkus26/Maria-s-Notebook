// TodayViewAgendaSection.swift
// The Lessons section for TodayView — the day's lessons in one reorderable
// list (plan "One lesson list on Today"): the first lesson not yet given drawn
// open as the Next lesson with its Given button (⌘↩), the rest compact, each
// with its Up next pick's parts when it has one and a … menu
// (`lessonRowActions`). Since plan "Today in two halves" the list has two
// heading rows, Morning and Afternoon (`TodayViewHalves.swift`); dragging a
// lesson past a heading moves it to that half. Meetings, quiet work and Next
// up sit under Also today (`TodayViewAlsoTodaySection.swift`), and what
// wasn't recorded is a line on the Needs you card.
// The header and the absent-children move
// live in TodayView+AbsentMove.swift. The retrospective halves it used to
// carry (Lessons Presented, Work Checked) live in
// TodayViewDoneTodaySection.swift, beside the disclosure that shows them.

import SwiftUI
import CoreData
import OSLog

// MARK: - TodayView Agenda Section Extension

extension TodayView {

    // MARK: - Unified Agenda Section

    var agendaListSection: some View {
        // Decided once per draw: the lesson or meeting drawn as the Next card, if any.
        let nextLessonID: UUID? = nextAgendaItem.flatMap { item in
            switch item {
            case .lesson, .meeting: return item.id
            default: return nil
            }
        }
        #if os(macOS)
        // On the Mac the header is the section's first row, not a Section
        // header: an inset List pins headers, and this two-line one scrolled
        // underneath the pinned Needs you header. The ForEach with .onMove
        // stays its own ForEach, so its drag indexes into halfRows hold.
        return Section {
            lessonsSectionHeader
                .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 20))
                .listRowBackground(Color.clear)
                // Rows slide apart where a dragged lesson will land, instead
                // of the table's thin insertion line (`TableDropGapStyle`).
                .background(TableDropGapStyle().frame(width: 0, height: 0))
            agendaSectionRows(nextLessonID: nextLessonID)
        }
        #else
        return Section {
            agendaSectionRows(nextLessonID: nextLessonID)
        } header: {
            lessonsSectionHeader
        }
        #endif
    }

    @ViewBuilder
    private func agendaSectionRows(nextLessonID: UUID?) -> some View {
        nextCheckInCard
        TodayEventRows(day: viewModel.date)
        if viewModel.agendaItems.isEmpty {
            // The agenda never hides: on macOS it is a whole column, and
            // "nothing planned" is the answer the guide came for, once
            // the day has been read (not before the first load). Given
            // lessons and held meetings leave the list for Done so far today.
            if viewModel.hasLoaded {
                if isDayAhead {
                    if viewModel.dayAheadPreview.isEmpty { dayAheadEmptyState }
                } else {
                    emptyStateText(
                        viewModel.todaysLessons.contains(where: \.isPresented) || !viewModel.completedMeetings.isEmpty
                            ? "Everything on today's list is done."
                            : "Nothing scheduled for today."
                    )
                }
            }
        } else {
            // One list with a heading row per half, so a lesson can be
            // dragged from one half to the other (`TodayDayHalves`).
            ForEach(halfRows) { row in
                switch row.row {
                case .heading(let half):
                    halfHeading(half)
                        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 20))
                        .moveDisabled(true)
                case .item(let item):
                    // Inside the teacher's time with the other class: teal (TodayViewMergedClassBlock).
                    agendaRowInBlock(for: item, isNext: item.id == nextLessonID)
                        .id(item.id)
                        .listRowBackground(agendaRowBackground(for: item))
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        // A set time places a lesson; a meeting already held stays put.
                        .moveDisabled(TodayAgendaBuilder.setTime(of: item) != nil || isGiven(item)
                            || mergedClassBlock(for: item) != nil)
                }
            }
            .onMove { source, destination in
                viewModel.moveLessonRow(from: source, to: destination)
            }
        }
        dayAheadPreviewRows
    }

    @ViewBuilder
    func agendaRow(for item: AgendaItem, isNext: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // A lesson row leads with its time column, a meeting row with its
            // own mark, instead of this one.
            switch item {
            case .lesson, .meeting, .metMeeting: EmptyView()
            default: agendaTypeIndicator(for: item)
            }
            agendaRowContent(for: item, isNext: isNext)
        }
        .todayNextHighlight(isNext)
    }

    @ViewBuilder
    func agendaTypeIndicator(for item: AgendaItem) -> some View {
        let (icon, color): (String, Color) = {
            switch item {
            case .lesson:
                return ("book.fill", .blue)
            case .meeting:
                return ("person.crop.circle.badge.clock", .teal)
            case .metMeeting:
                return ("person.crop.circle.badge.checkmark", .teal)
            case .scheduledWork:
                return ("clock.fill", .orange)
            case .followUp:
                return ("arrow.uturn.left.circle.fill", .purple)
            case .groupedFollowUp:
                return ("person.3.fill", .purple)
            }
        }()

        Image(systemName: icon)
            .font(.scaled(.caption, mac: 12))
            .foregroundStyle(color.opacity(UIConstants.OpacityConstants.heavy))
            .frame(width: 20)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    func agendaRowContent(for item: AgendaItem, isNext: Bool) -> some View {
        switch item {
        case .lesson(let sl): agendaLessonRow(sl, isNext: isNext)
        case .meeting(let meeting): meetingRow(meeting, isNext: isNext)
        case .metMeeting(let met): metMeetingRow(met)
        case .scheduledWork(let scheduled): agendaScheduledWorkRow(scheduled)
        case .followUp, .groupedFollowUp: goneQuietRow(for: item, checkInDay: nextSchoolDaySync(after: Date()))
        }
    }

    @ViewBuilder
    private func agendaScheduledWorkRow(_ scheduled: ScheduledWorkItem) -> some View {
        ScheduledWorkListRow(
            item: scheduled,
            studentName: resolveStudentName(for: scheduled.work),
            lessonName: resolveLessonName(for: scheduled.work),
            onTap: { selectedWorkID = scheduled.work.id }
        )
        .contextMenu {
            Button {
                selectedWorkID = scheduled.work.id
            } label: {
                Label("Open Detail", systemImage: "doc.text.magnifyingglass")
            }
            Button {
                bumpCheckInToTomorrow(scheduled.checkIn)
            } label: {
                Label("Bump to \(bumpTargetTitle)", systemImage: "calendar.badge.plus")
            }
            Button {
                quickNoteAboutWork(scheduled.work)
            } label: {
                Label("Add Note", systemImage: "square.and.pencil")
            }
            Divider()
            WorkLogStatusMenu(targets: [scheduled.work]) { rows, status in
                logWorkStatus(rows, as: status)
            }
        }
    }

    @ViewBuilder
    private func agendaLessonRow(_ sl: CDLessonAssignment, isNext: Bool) -> some View {
        // Decided once per reload (TodayLessonsLoader.lessonIDsWithPlan).
        let hasPlan = viewModel.lessonIDsWithPlan.contains(sl.resolvedLessonID)
        // No pages, but an album link: the Album page button opens it beside the day.
        let albumPage = hasPlan ? nil : lessonForPresentation(sl).flatMap(AlbumPanelPage.init(lesson:))
        let attendance = TodayLessonAttendance(
            studentIDs: sl.resolvedStudentIDs,
            absent: viewModel.absentStudentIDs,
            here: viewModel.hereStudentIDs
        )
        let movesAbsent = attendance.hasAbsent && !sl.isPresented
        let startTime = TodayAgendaBuilder.setTime(of: .lesson(sl))
        let actions = lessonRowActions(sl, movesAbsent: movesAbsent)
        let isPassed = isTimePassed(sl)
        LessonListRow(
            lessonName: nameForLesson(sl.resolvedLessonID),
            startTime: startTime,
            children: lessonChips(for: sl, absent: viewModel.absentStudentIDs),
            hereText: attendance.hereText(attendanceTaken: viewModel.attendanceTaken),
            isPresented: sl.isPresented,
            trailingAccessorySystemName: hasPlan ? "doc.richtext" : nil,
            trailingAccessoryLabel: "Open pages",
            onTrailingAccessoryTap: hasPlan ? {
                openPages(for: sl)
            } : nil,
            onOpenAlbumPage: albumPage.map { page in { openAlbumPage(page) } },
            onMoveAbsent: movesAbsent ? { moveAbsentToTomorrow(from: [sl]) } : nil,
            moveAbsentTitle: "Move absent to \(bumpTargetName)",
            form: isNext ? .open : .compact,
            upNext: lessonRowUpNext(sl, hasSetTime: startTime != nil, isPassed: isPassed),
            checkFirst: sl.isPresented ? [:] : viewModel.checkFirst(for: sl),
            earlierPractice: sl.isPresented ? [:] : viewModel.earlierPractice(for: sl),
            onPractice: { practice, answer in settlePractice(practice, answer) },
            onGiven: sl.isPresented ? nil : { openGiven(sl) },
            onStart: sl.isPresented ? nil : { openStart(sl) },
            startedAt: sl.isPresented ? nil : startedAt(sl),
            onUndoStart: { undoStart(sl) },
            givenShortcut: isNext ? nextCardShortcut : nil,
            menuActions: actions,
            band: isNext ? nil : lessonTimeBand(sl, isPassed: isPassed)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            // A lesson not yet given opens the lesson page on its ready check
            // (plan "Giving a lesson", step 3); one given opens the
            // presentation window, to edit it (plan "Lessons essentials").
            if sl.isPresented { selectedLessonAssignment = sl } else { openLessonPage(sl) }
        }
        .contextMenu {
            ForEach(actions) { item in
                Button(action: item.action) {
                    Label(item.title, systemImage: item.systemImage)
                }
            }
        }
    }

    /// The Up next parts of a row: from its pick when Up next picked it
    /// today, else the lesson's subject and strand place when it is in the
    /// line's library. A lesson with no set time shows where the running
    /// list expects it to start ("~2:10"), "No room today", or its pick's
    /// half (`lessonColumn`). Nil while the line is off.
    func lessonRowUpNext(_ sl: CDLessonAssignment, hasSetTime: Bool, isPassed: Bool = false) -> LessonRowUpNext? {
        let model = viewModel.upNext
        let card = model.card(for: sl)
        var parts = LessonRowUpNext(
            subject: card?.pick.subject ?? model.subject(lessonID: sl.lessonID),
            strandPosition: model.strandPosition(lessonID: card?.pick.lessonID ?? sl.lessonID)
        )
        if let pick = card?.pick {
            if pick.isTarget { parts.tags.append("Target") }
            if pick.isWholeClass { parts.tags.append("Whole class for now") }
            parts.notes = pick.notes
        }
        if !hasSetTime, let column = lessonColumn(sl, pickHalf: card?.pick.half, isPassed: isPassed) {
            parts.halfTag = column.text
            parts.halfTagWarns = column.warns
        }
        return parts.isEmpty ? nil : parts
    }

    /// A lesson row's … menu and context menu: Given (the Given sheet), Open
    /// Lesson (the plan's own window),
    /// Not ready and Not today (a row with an Up next pick), bump it, move the
    /// absent children, add a note.
    func lessonRowActions(_ sl: CDLessonAssignment, movesAbsent: Bool) -> [LessonRowAction] {
        var actions: [LessonRowAction] = []
        if !sl.isPresented {
            actions.append(LessonRowAction(title: "Finish…", systemImage: "checkmark.circle") {
                openGiven(sl)
            })
            // The row's tap opens Given now, so the plan's own window is here.
            actions.append(LessonRowAction(title: "Open Lesson…", systemImage: "doc.text.magnifyingglass") {
                selectedLessonAssignment = sl
            })
            if let card = viewModel.upNext.card(for: sl), !card.pick.isGiven {
                actions.append(LessonRowAction(title: "Not Ready…", systemImage: "hand.raised") {
                    openTakeOff(card, notReady: true)
                })
                actions.append(LessonRowAction(title: "Not Today…", systemImage: "moon.zzz") {
                    openTakeOff(card, notReady: false)
                })
            }
        } else if let id = sl.id {
            actions.append(LessonRowAction(title: "Quick Note…", systemImage: "text.bubble") {
                openLessonQuickNote(for: id)
            })
        }
        actions.append(LessonRowAction(title: "Bump to \(bumpTargetTitle)", systemImage: "calendar.badge.plus") {
            bumpLessonToTomorrow(sl)
        })
        if movesAbsent {
            actions.append(LessonRowAction(
                title: "Move Absent Children to \(bumpTargetTitle)", systemImage: "person.badge.clock"
            ) {
                moveAbsentToTomorrow(from: [sl])
            })
        }
        actions.append(LessonRowAction(title: "Add Note About This Lesson", systemImage: "square.and.pencil") {
            quickNoteAboutLesson(sl)
        })
        return actions
    }

    /// Next up's Add to Today: the lesson goes on today, in the morning.
    func addNextUpToToday(_ row: NextUpList.Row) {
        do {
            try NextUpList.addToToday(row, context: viewContext, saveCoordinator: saveCoordinator)
            viewModel.reload()
            toast("\(row.lessonName) added to today")
        } catch {
            dependencies.toastService.showError(
                (error as? LocalizedError)?.errorDescription ?? "Couldn't add the lesson to today. Try again."
            )
        }
    }

    /// Still going / Done / Mastered on a piece of earlier practice under a
    /// child on a lesson row, saved at once (`LessonRecorder.settle`).
    func settlePractice(_ practice: UpNextEarlierPractice, _ answer: PracticeAnswer) {
        do {
            try LessonRecorder.settle(
                [practice.workObjectID: answer], context: viewContext, saveCoordinator: saveCoordinator
            )
            viewModel.reload()
            switch answer {
            case .stillGoing: toast("\(practice.title): keep practicing")
            case .done: toast("\(practice.title): done")
            case .setAside: toast("\(practice.title): set aside")
            case .mastered: toast("\(practice.title): mastered")
            }
        } catch {
            dependencies.toastService.showError("Couldn't save that. Try again.")
        }
    }

    func bumpLessonToTomorrow(_ sl: CDLessonAssignment) {
        // The next school day after the day shown (`bumpTargetDay`), not after
        // the item's own date — adding a day to an overdue item's old date
        // would leave it overdue.
        guard let tomorrow = bumpTargetDay() else { return }
        // A bump expresses a day: a lesson with a set time keeps it there, and
        // one without lands at the start of the morning.
        sl.schedule(onDay: tomorrow, keepingTimeUsing: AppCalendar.shared)
        let name = bumpTargetName
        if saveCoordinator.save(viewContext, reason: "Bump lesson to tomorrow") {
            viewModel.reload()
            toast("Bumped to \(name)")
        }
    }

    func quickNoteAboutLesson(_ sl: CDLessonAssignment) {
        activeSheet = .quickNote(
            studentIDs: sl.resolvedStudentIDs.isEmpty ? nil : Set(sl.resolvedStudentIDs)
        )
    }

    func bumpCheckInToTomorrow(_ checkIn: CDWorkCheckIn) {
        // The next school day after the day shown (`bumpTargetDay`), not after
        // the check-in's own date — adding a day to a 5-day-old check-in moved
        // it to 4 days ago, still overdue. Keep the original time of day so
        // intra-day ordering stays stable.
        let base = checkIn.date ?? viewModel.date
        guard let startOfTomorrow = bumpTargetDay() else { return }
        let name = bumpTargetName
        let time = calendar.dateComponents([.hour, .minute, .second], from: base)
        checkIn.date = calendar.date(
            bySettingHour: time.hour ?? 0,
            minute: time.minute ?? 0,
            second: time.second ?? 0,
            of: startOfTomorrow
        ) ?? startOfTomorrow
        if saveCoordinator.save(viewContext, reason: "Bump check-in to tomorrow") {
            viewModel.reload()
            toast("Bumped to \(name)")
        }
    }

    /// The same write as the Scheduled strip's menu: today's check-in is
    /// marked done and the row leaves the agenda on reload.
    func logWorkStatus(_ rows: [CDWorkModel], as status: WorkStatus) {
        do {
            try WorkLogService.log(
                rows.map { WorkLogService.Entry(work: $0, status: status) },
                context: viewContext
            )
        } catch {
            toast(PresentationFailureMessage.message(for: error, fallback: "Couldn't log that work. Try again."))
            return
        }
        viewModel.reload()
        toast("Logged as \(status.displayName)")
    }

    func quickNoteAboutWork(_ work: CDWorkModel) {
        let studentIDs: Set<UUID>? = UUID(uuidString: work.studentID).map { [$0] }
        activeSheet = .quickNote(studentIDs: studentIDs)
    }

    // MARK: - Helper Views

    @ViewBuilder
    func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(AppTheme.ScaledFont.caption)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.8)
    }

    @ViewBuilder
    func emptyStateText(_ text: String) -> some View {
        Self.emptyStateLabel(text)
    }

    static func emptyStateLabel(_ text: String) -> some View {
        Text(text)
            .font(AppTheme.ScaledFont.callout)
            .italic()
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
    }
}
