// LessonWhatsNextView.swift
// "What comes next", shown in the "How did it go?" sheet after Done (plan
// "Giving a lesson", step 5): each child's next lesson and when, the work
// due before it, and the children who weren't ready with why. A lesson not
// on a day yet shows the day Up next proposes (`LessonWhatsNext.suggestDays`),
// marked as a suggestion; Looks Good puts it on that day and closes the
// sheet. Change a day… moves a child's next lesson (and so the day her work
// is due), or leaves it with no day.

import CoreData
import SwiftUI

struct LessonWhatsNextView: View {
    let lines: [WhatsNextChild]
    let onDone: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var shown: [WhatsNextChild] = []
    /// What went wrong moving a lesson, in plain words.
    @State private var failure: String?
    @State private var changing: WhatsNextChild?
    @State private var newDay = Date()

    var body: some View {
        Form {
            Section {
                ForEach(shown.filter { !$0.isNotReady }) { child in row(child) }
            } header: {
                Text("What comes next")
            }
            let notReady = shown.filter(\.isNotReady)
            if !notReady.isEmpty {
                Section("Not ready") {
                    ForEach(notReady) { child in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(child.name).font(.scaled(.subheadline, mac: 14, weight: .semibold))
                            Text(child.notReady?.line ?? "Stays planned, with no date.")
                                .font(.scaled(.caption, mac: 12))
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
            if let failure {
                Text(failure).foregroundStyle(.red).font(.scaled(.caption, mac: 12))
            }
        }
        .formStyle(.grouped)
        .navigationTitle("What comes next")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Looks Good", action: accept).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { shown = lines }
        .sheet(item: $changing) { child in dayPicker(child) }
    }

    private func row(_ child: WhatsNextChild) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(child.name).font(.scaled(.subheadline, mac: 14, weight: .semibold))
                Text(child.nextLesson.map { "\($0) · \(LessonWhatsNext.dayLine(child.shownDay))" }
                     ?? "End of the strand")
                    .font(.scaled(.callout, mac: 13))
                if child.isSuggested {
                    Text("Suggested by Up next")
                        .font(.scaled(.caption, mac: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                if let work = LessonWhatsNext.workLine(child) {
                    Text(work).font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if child.planObjectID != nil {
                Button("Change a Day…") {
                    newDay = child.shownDay ?? Date()
                    changing = child
                }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
            }
        }
    }

    private func dayPicker(_ child: WhatsNextChild) -> some View {
        NavigationStack {
            VStack(spacing: 12) {
                DatePicker("Day", selection: $newDay, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                if child.isSuggested {
                    Button("Leave Without a Day") { dropSuggestion(child) }
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                }
            }
                .padding()
                .navigationTitle(child.nextLesson ?? "Next lesson")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { changing = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Move") { move(child, to: newDay) }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 340, minHeight: 380)
        #endif
    }

    /// Looks Good: each proposed day still showing goes on the calendar,
    /// in the half of the day Up next had it; then the sheet closes.
    private func accept() {
        var seen = Set<NSManagedObjectID>()
        var plans: [CDLessonAssignment] = []
        let transaction = ContextMutationTransaction(context: viewContext)
        for child in shown where child.isSuggested {
            guard let objectID = child.planObjectID, let day = child.suggestedDay, seen.insert(objectID).inserted,
                  let plan = (try? viewContext.existingObject(with: objectID)) as? CDLessonAssignment,
                  plan.scheduledFor == nil, !plan.isPresented else { continue }
            let period: DayPeriod = child.suggestedHalf == .afternoon ? .afternoon : .morning
            plan.schedule(
                for: DayHalfPlanner.slot(DayHalfPlanner.lastSlotRank, in: period, on: day, using: AppCalendar.shared),
                using: AppCalendar.shared
            )
            plans.append(plan)
        }
        guard !plans.isEmpty else { onDone(); return }
        PracticeCheckInTiming.followPlannedLessons(plans, in: viewContext)
        guard dependencies.saveCoordinator.save(
            viewContext, reason: "Put next lessons on Up next's suggested days", alertOnFailure: false
        ) else {
            transaction.rollback()
            failure = "Couldn't put the lessons on those days. Nothing was changed. Try again, or Change a Day…."
            return
        }
        transaction.commit()
        onDone()
    }

    /// Leave Without a Day: the suggestion goes, the plan stays undated.
    private func dropSuggestion(_ child: WhatsNextChild) {
        changing = nil
        for index in shown.indices where shown[index].planObjectID == child.planObjectID {
            shown[index].suggestedDay = nil
            shown[index].suggestedHalf = nil
            shown[index].dueDay = nil
        }
    }

    /// Moves her next lesson's plan to `day`; her work's due day follows.
    private func move(_ child: WhatsNextChild, to day: Date) {
        defer { changing = nil }
        guard let objectID = child.planObjectID,
              let plan = (try? viewContext.existingObject(with: objectID)) as? CDLessonAssignment else { return }
        let start = AppCalendar.startOfDay(day)
        let transaction = ContextMutationTransaction(context: viewContext)
        plan.schedule(onDay: start, keepingTimeUsing: AppCalendar.shared)
        // Moved to a new day: earlier practice's check-in comes before it.
        PracticeCheckInTiming.followPlannedLessons([plan], in: viewContext)
        guard dependencies.saveCoordinator.save(
            viewContext, reason: "Change the day of a next lesson", alertOnFailure: false
        ) else {
            transaction.rollback()
            failure = "Couldn't move the lesson. Nothing was changed. Try again."
            return
        }
        transaction.commit()
        failure = nil
        for index in shown.indices where shown[index].planObjectID == objectID {
            shown[index].day = start
            shown[index].suggestedDay = nil
            shown[index].suggestedHalf = nil
            shown[index].dueDay = PracticeCheckInTiming.schoolDay(before: start, in: viewContext)
        }
    }
}
