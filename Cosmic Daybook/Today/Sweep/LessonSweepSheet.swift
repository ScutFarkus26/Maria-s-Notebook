//
//  LessonSweepSheet.swift
//  Cosmic Daybook
//
//  "Before you go": the end-of-day sweep (`LessonSweep`, board 3). Every
//  unanswered plan, grouped by day; each needs one answer. Given… opens the
//  Given sheet set to that day (`onGiven`), since someone was absent.
//  Before 3 PM it lists earlier days only: today's lessons are still to come.
//

import SwiftUI

struct LessonSweepSheet: View {
    let today: Date
    let name: (UUID) -> String
    /// Opens the Given sheet on the plan, set to its day.
    let onGiven: (LessonSweep.Row) -> Void
    /// Closes the sheet; the line to show, if any.
    let onClose: (String?) -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var days: [LessonSweep.Day] = []
    @State private var lastLine: String?
    @State private var failure: String?
    /// False before 3 PM: today's lessons are still to come and stay off
    /// the list (`TodaySweepCount.countsToday`).
    @State private var includesToday = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Every lesson needs one answer. Nothing is recorded or closed for you.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if !includesToday {
                        Text("Today's lessons join this list at 3 PM.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if let lastLine {
                        Text(lastLine).font(.callout)
                    }
                    if let failure {
                        Text(failure).font(.callout).foregroundStyle(.red)
                    }
                }
                if days.isEmpty {
                    Section {
                        Text("Every lesson is answered.").foregroundStyle(.secondary)
                    }
                }
                ForEach(days) { day in
                    Section(header: Text(dayTitle(day.day))) {
                        ForEach(day.rows) { row in rowView(row) }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onClose(lastLine) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 440)
        #endif
        .onAppear(perform: reload)
    }

    private var title: String { LessonSweep.title(count: LessonSweep.count(days)) }

    private func dayTitle(_ day: Date) -> String {
        AppCalendar.shared.isDate(day, inSameDayAs: today)
            ? "Today"
            : day.formatted(.dateTime.weekday(.wide).month().day())
    }

    private func rowView(_ row: LessonSweep.Row) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                label(row)
                Spacer(minLength: 8)
                buttons(row)
            }
            VStack(alignment: .leading, spacing: 8) {
                label(row)
                buttons(row)
            }
        }
        .padding(.vertical, 2)
    }

    private func label(_ row: LessonSweep.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.lessonName).font(.scaled(.subheadline, mac: 14, weight: .semibold))
            Text("\(row.childNames) · \(row.attendanceLine)")
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func buttons(_ row: LessonSweep.Row) -> some View {
        HStack(spacing: 8) {
            Button("Not given") { back(row) }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityLabel("\(row.lessonName) wasn't given")
                .accessibilityHint("Goes back to Up next, with no day")
            Button(row.givesInOneTap ? "Finish, all took part" : "Finish…") { given(row) }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .accessibilityLabel(row.givesInOneTap
                    ? "\(row.lessonName) was given, and everyone took part"
                    : "\(row.lessonName) was given: choose who took part")
        }
        .fixedSize()
    }

    private func reload() {
        includesToday = TodaySweepCount.countsToday(at: Date())
        days = LessonSweep.days(today: today, includesToday: includesToday, name: name, context: viewContext)
    }

    private func given(_ row: LessonSweep.Row) {
        failure = nil
        guard row.givesInOneTap else {
            onGiven(row)
            return
        }
        do {
            let receipt = try LessonSweep.givenAllHadIt(
                row, context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            lastLine = LessonSweep.givenLine(row, receipt: receipt)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
        reload()
    }

    private func back(_ row: LessonSweep.Row) {
        failure = nil
        do {
            try LessonSweep.backToNextUp(row, context: viewContext, saveCoordinator: dependencies.saveCoordinator)
            lastLine = LessonSweep.backLine(row)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the change. Try again."
        }
        reload()
    }
}
