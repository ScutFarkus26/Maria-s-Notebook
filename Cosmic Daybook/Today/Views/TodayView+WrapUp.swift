// TodayView+WrapUp.swift
// Teaching / Wrap-up on Today (plan "Today in two halves", step 6,
// `TodayWrapUp`): the switch at the top, the clock that flips it at 3 PM,
// and the wrap-up page (`TodayWrapUpSections`, then "Before you leave").

import SwiftUI

extension TodayView {

    // MARK: - Mode

    private var showsToday: Bool { AppCalendar.shared.isDateInToday(viewModel.date) }

    private var isSchoolDayShown: Bool { !isNonSchoolDaySync(viewModel.date) }

    /// What Today would show by itself now.
    private var automaticWrapUpMode: TodayWrapUp.Mode {
        TodayWrapUp.automatic(now: wrapUpClock, isSchoolDay: isSchoolDayShown, showsToday: showsToday)
    }

    /// Teaching or Wrap-up, right now.
    var wrapUpMode: TodayWrapUp.Mode {
        _ = wrapUpChoiceToken // re-read the day's choice after the switch moves
        return TodayWrapUp.mode(
            now: wrapUpClock, isSchoolDay: isSchoolDayShown, showsToday: showsToday,
            choice: TodayWrapUp.choice(for: viewModel.date)
        )
    }

    var isWrappingUp: Bool { wrapUpMode == .wrapUp }

    private var wrapUpModeBinding: Binding<TodayWrapUp.Mode> {
        Binding(
            get: { wrapUpMode },
            set: { mode in
                adaptiveWithAnimation(.snappy(duration: 0.2)) {
                    TodayWrapUp.setChoice(mode, for: viewModel.date, automatic: automaticWrapUpMode)
                    wrapUpChoiceToken &+= 1
                }
            }
        )
    }

    /// The Wrap Up button and File › Wrap Up: on a school day, Today turns
    /// to today in Wrap-up (the switch at the top goes back to Teaching);
    /// on a day off, "Ready for <day>" opens on its own.
    func openWrapUp() {
        let now = Date()
        guard !isNonSchoolDaySync(now) else {
            activeSheet = .readyForNext
            return
        }
        if !AppCalendar.shared.isDateInToday(viewModel.date) {
            viewModel.date = AppCalendar.startOfDay(now)
        }
        wrapUpClock = now
        adaptiveWithAnimation(.snappy(duration: 0.2)) {
            TodayWrapUp.setChoice(
                .wrapUp, for: AppCalendar.startOfDay(now),
                automatic: TodayWrapUp.automatic(now: now, isSchoolDay: true, showsToday: true)
            )
            wrapUpChoiceToken &+= 1
        }
    }

    /// Keeps `wrapUpClock` current: looks again at 3 PM, so Today turns to
    /// Wrap-up by itself. Restarts when the day shown changes; returning to
    /// the app also moves the clock (`handleScenePhaseChange`).
    func followWrapUpClock() async {
        wrapUpClock = Date()
        while let next = TodayWrapUp.nextSwitch(after: wrapUpClock) {
            do {
                try await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 1)))
            } catch {
                return
            }
            wrapUpClock = Date()
        }
    }

    // MARK: - Sections

    /// Teaching | Wrap-up, on today when there is school.
    @ViewBuilder
    var wrapUpSwitchSection: some View {
        if TodayWrapUp.showsSwitch(isSchoolDay: isSchoolDayShown, showsToday: showsToday) {
            Section {
                Picker("Today", selection: wrapUpModeBinding) {
                    ForEach(TodayWrapUp.Mode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                .accessibilityHint("Wrap-up switches on by itself at 3 PM")
            }
        }
    }

    /// The wrap-up page: answers, today's open lessons, tomorrow, and before
    /// you leave. `includesTodos` is false on the Mac, whose right column
    /// already lists them.
    @ViewBuilder
    func wrapUpListSections(includesTodos: Bool) -> some View {
        TodayWrapUpSections(
            today: viewModel.date,
            reloadToken: wrapUpReloadToken,
            name: { displayNameForID($0) },
            upNext: viewModel.upNext,
            onGivenSheet: { plan, day in openGiven(plan, on: day) },
            onChange: {
                viewModel.reload()
                return wrapUpReloadToken
            }
        )
        Section {
            Button {
                activeSheet = .quickNote(studentIDs: nil)
            } label: {
                Label("Jot an observation", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        } header: {
            sectionHeader("Before you leave")
        }
        if includesTodos {
            todosListSection
        }
    }

    /// Moves whenever a reload could have answered a lesson somewhere else
    /// (the Given sheet, another device), so the wrap-up page reads again.
    private var wrapUpReloadToken: Int {
        var hasher = Hasher()
        hasher.combine(viewModel.sweep.earlier)
        hasher.combine(viewModel.sweep.today)
        hasher.combine(viewModel.todaysLessons.count(where: \.isPresented))
        hasher.combine(viewModel.agendaItems.count)
        return hasher.finalize()
    }
}
