//
//  UpNextExceptionBuilder.swift
//  Cosmic Daybook
//
//  The special-case builder (plan "Up next in three layers", step 6;
//  mockups "Blocks" and "Ends"): what kind, who, the details the kind takes
//  (subject, days, part of the day, how many a week, why), when it ends,
//  and what it does this week. Ten kinds, in plain words. A special case
//  ends on one day, stays every week until turned off, ends on a date, or
//  ends on its own when the app can see the goal is met. Nothing is saved
//  until Add. The type-or-say box opens it already filled in.
//

import SwiftUI

struct UpNextExceptionBuilder: View {
    @State var exception: UpNextException
    let roster: [UpNextExceptionChild]
    /// Adding a new one (Add), or changing one already saved (Save).
    var isNew = true
    let done: (UpNextException) -> Void
    let cancel: () -> Void

    @State private var oneDay = Date()
    @State private var until = Date()
    /// Until a date: whether it starts later than today, and when.
    @State private var startsLater = false
    @State private var from = Date()

    private let calendar = AppCalendar.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("What") {
                    Picker("What", selection: $exception.kind) {
                        ForEach(UpNextException.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                whoSection
                detailsSection
                endsSection
                Section("This week") {
                    Text(finished.sentence(names: name, today: Date())).font(.callout)
                    Text(thisWeek).font(.callout).foregroundStyle(.secondary)
                    if !finished.isComplete {
                        Text(missing).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Add a special case" : "Special case")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") { done(finished) }.disabled(!finished.isComplete)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 560)
        .onAppear {
            if let day = exception.day.flatMap({ UpNextLedger.day(from: $0) }) { oneDay = day }
            if let last = exception.until.flatMap({ UpNextLedger.day(from: $0) }) { until = last }
            if let first = exception.from.flatMap({ UpNextLedger.day(from: $0) }) {
                from = first
                startsLater = true
            }
        }
        .onChange(of: exception.kind) { _, kind in
            // An end of its own the new kind can't have goes back to staying.
            if let ends = exception.endsWhen, !UpNextException.EndsWhen.choices(for: kind).contains(ends) {
                exception.endsWhen = nil
            }
            if kind == .twoInHalf, exception.part == .allDay { exception.part = .morning }
        }
        .onChange(of: exception.subject) { _, _ in
            // A lesson chosen under the old subject would end it on the wrong
            // lesson (the chooser offers only the subject's lessons): choose again.
            exception.lessonID = nil
        }
    }

    // MARK: - Who

    @ViewBuilder private var whoSection: some View {
        Section("Who") {
            if exception.kind.isPair {
                childPicker("First child", index: 0)
                childPicker("Second child", index: 1)
            } else if exception.kind.allowsSeveral {
                ForEach(roster) { child in
                    Toggle(child.name, isOn: memberBinding(child.id))
                }
            } else {
                childPicker("Child", index: 0)
            }
        }
    }

    private func childPicker(_ title: String, index: Int) -> some View {
        Picker(title, selection: Binding(
            get: { exception.children.indices.contains(index) ? exception.children[index] : "" },
            set: { id in
                while exception.children.count <= index { exception.children.append("") }
                exception.children[index] = id
            }
        )) {
            Text("Choose").tag("")
            ForEach(roster) { Text($0.name).tag($0.id) }
        }
    }

    /// Only in: one child more or less.
    private func memberBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { exception.children.contains { $0.caseInsensitiveCompare(id) == .orderedSame } },
            set: { isOn in
                exception.children.removeAll { $0.isEmpty || $0.caseInsensitiveCompare(id) == .orderedSame }
                if isOn { exception.children.append(id) }
            }
        )
    }

    // MARK: - Details

    @ViewBuilder private var detailsSection: some View {
        Section("Details") {
            if exception.kind.takesSubject {
                Picker("Subject", selection: $exception.subject) {
                    Text(exception.kind.needsSubject ? "Choose" : "Any subject").tag(UpNextSubject?.none)
                    ForEach(UpNextSubject.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
            if exception.kind == .atMostPerWeek {
                Stepper(value: perWeekBinding, in: 1...10) {
                    Text("At most \(perWeekBinding.wrappedValue) a week")
                }
            }
            if exception.kind == .onlyIn || exception.kind == .notOn {
                VStack(alignment: .leading, spacing: 6) {
                    Text(exception.kind == .onlyIn ? "Only on" : "Not on")
                    FlowLayout(spacing: 6) {
                        ForEach(2...6, id: \.self) { day in
                            let isOn = weekdayBinding(day)
                            // A chip, as More rules draws them: the 44 points to
                            // tap are inside the label, around the capsule.
                            Button { isOn.wrappedValue.toggle() } label: {
                                UpNextCapsuleLabel(
                                    title: String(UpNextException.weekdayName(day).prefix(3)),
                                    look: .choice(isOn: isOn.wrappedValue)
                                )
                            }
                            .accessibilityLabel(UpNextException.weekdayName(day))
                            .accessibilityAddTraits(isOn.wrappedValue ? [.isToggle, .isSelected] : .isToggle)
                        }
                    }
                    // Each its own button: a tap on the row mustn't press them all.
                    .buttonStyle(.plain)
                    Text("Choose days, a part of the day, or both.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if [.unavailable, .twoInHalf].contains(exception.kind), exception.span != .oneDay {
                Picker("On", selection: $exception.weekday) {
                    Text("Every school day").tag(Int?.none)
                    ForEach(2...6, id: \.self) { Text(UpNextException.weekdayName($0)).tag(Optional($0)) }
                }
            }
            if exception.kind.takesDays {
                Picker("Part of the day", selection: $exception.part) {
                    ForEach(parts, id: \.self) { Text($0.title).tag($0) }
                }
            }
            TextField("Why (optional), such as \"dentist\"", text: noteBinding)
        }
    }

    private var parts: [UpNextException.Part] {
        exception.kind == .twoInHalf ? [.morning, .afternoon] : UpNextException.Part.allCases
    }

    private var perWeekBinding: Binding<Int> {
        Binding(get: { exception.perWeek ?? 1 }, set: { exception.perWeek = min(max($0, 1), 10) })
    }

    /// Only in, not on: one weekday more or less.
    private func weekdayBinding(_ day: Int) -> Binding<Bool> {
        Binding(
            get: { exception.days?.contains(day) ?? false },
            set: { isOn in
                var days = Set(exception.days ?? [])
                if isOn { days.insert(day) } else { days.remove(day) }
                exception.weekdays = days.isEmpty ? nil : days.sorted()
                exception.weekday = nil
            }
        )
    }

    private var noteBinding: Binding<String> {
        Binding(get: { exception.note ?? "" }, set: { exception.note = $0.isEmpty ? nil : $0 })
    }

    // MARK: - Ends

    @ViewBuilder private var endsSection: some View {
        Section("Ends") {
            Picker("Ends", selection: endChoice) {
                ForEach(endChoices, id: \.self) { Text($0.title).tag($0) }
            }
            switch endChoice.wrappedValue {
            case .oneDay:
                DatePicker("Day", selection: $oneDay, displayedComponents: .date)
            case .everyWeek:
                EmptyView()
            case .untilDate:
                Toggle("Starts on a later day", isOn: $startsLater)
                if startsLater {
                    DatePicker("From", selection: $from, displayedComponents: .date)
                }
                DatePicker("Last day", selection: $until, displayedComponents: .date)
            case .onItsOwn:
                Picker("When", selection: endsWhenBinding) {
                    ForEach(UpNextException.EndsWhen.choices(for: exception.kind), id: \.self) {
                        Text($0.title).tag($0)
                    }
                }
                ownEndDetail
            }
        }
    }

    @ViewBuilder private var ownEndDetail: some View {
        switch exception.endsWhen {
        case .lessonGiven, .mastered:
            UpNextLessonChooser(selection: $exception.lessonID, subject: exception.subject)
        case .workFinished:
            UpNextWorkChooser(selection: $exception.workID, childID: exception.children.first { !$0.isEmpty })
        default:
            EmptyView()
        }
    }

    /// The ends this kind can have: "on its own" only when it has a goal to see.
    private var endChoices: [EndChoice] {
        UpNextException.EndsWhen.choices(for: exception.kind).isEmpty
            ? [.oneDay, .everyWeek, .untilDate] : EndChoice.allCases
    }

    private var endChoice: Binding<EndChoice> {
        Binding(
            get: {
                if exception.endsWhen != nil { return .onItsOwn }
                switch exception.span {
                case .oneDay: return .oneDay
                case .everyWeek: return .everyWeek
                case .untilDate: return .untilDate
                }
            },
            set: { choice in
                switch choice {
                case .oneDay: (exception.span, exception.endsWhen) = (.oneDay, nil)
                case .everyWeek: (exception.span, exception.endsWhen) = (.everyWeek, nil)
                case .untilDate: (exception.span, exception.endsWhen) = (.untilDate, nil)
                case .onItsOwn:
                    exception.span = .everyWeek
                    exception.endsWhen = UpNextException.EndsWhen.choices(for: exception.kind).first
                }
            }
        )
    }

    private var endsWhenBinding: Binding<UpNextException.EndsWhen> {
        Binding(
            get: { exception.endsWhen ?? UpNextException.EndsWhen.choices(for: exception.kind).first ?? .lessonGiven },
            set: { exception.endsWhen = $0 }
        )
    }

    // MARK: - The result

    /// The special case as Add would save it: the dates written in, the
    /// fields the kind doesn't use cleared.
    var finished: UpNextException {
        var copy = exception
        copy.day = UpNextLedger.dayString(oneDay)
        copy.until = UpNextLedger.dayString(until)
        copy.from = startsLater ? UpNextLedger.dayString(from) : nil
        // The stepper shows 1 before it is touched.
        if copy.kind == .atMostPerWeek, copy.perWeek == nil { copy.perWeek = 1 }
        return copy.normalized()
    }

    private var thisWeek: String { finished.thisWeek(today: Date(), calendar: calendar) }

    private func name(_ id: String) -> String {
        roster.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? "A child"
    }
}
