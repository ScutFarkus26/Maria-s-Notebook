//
//  UpNextExceptionBuilder.swift
//  Cosmic Daybook
//
//  The exception builder (mockups "MacExceptions" and "MiniExceptions"):
//  the sentence built from chips (who, what, when, how long), what it does
//  this week, and Add. Nothing is saved until Add. The type-or-say box opens
//  it already filled in.
//

import SwiftUI

struct UpNextExceptionBuilder: View {
    @State var exception: UpNextException
    let roster: [UpNextExceptionChild]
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
                Section("Who") {
                    childPicker(exception.kind.isPair ? "First child" : "Child", index: 0)
                    if exception.kind.isPair { childPicker("Second child", index: 1) }
                }
                Section("What") {
                    Picker("What", selection: $exception.kind) {
                        ForEach(UpNextException.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if exception.kind == .unavailable || exception.kind == .twoInHalf {
                        Picker("Part of the day", selection: $exception.part) {
                            ForEach(parts, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    if exception.kind == .pauseSubject {
                        Picker("Subject", selection: $exception.subject) {
                            Text("Choose").tag(UpNextSubject?.none)
                            ForEach(UpNextSubject.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                        }
                    }
                    TextField("Why (optional), such as \"dentist\"", text: noteBinding)
                }
                Section("How long") {
                    Picker("How long", selection: $exception.span) {
                        ForEach(UpNextException.Span.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    switch exception.span {
                    case .oneDay:
                        DatePicker("Day", selection: $oneDay, displayedComponents: .date)
                    case .everyWeek, .untilDate:
                        if exception.kind == .unavailable || exception.kind == .twoInHalf {
                            Picker("On", selection: $exception.weekday) {
                                Text("Every school day").tag(Int?.none)
                                ForEach(2...6, id: \.self) { Text(UpNextException.weekdayName($0)).tag(Optional($0)) }
                            }
                        }
                        if exception.span == .untilDate {
                            Toggle("Starts on a later day", isOn: $startsLater)
                            if startsLater {
                                DatePicker("From", selection: $from, displayedComponents: .date)
                            }
                            DatePicker("Last day", selection: $until, displayedComponents: .date)
                        }
                    }
                }
                Section("This week") {
                    Text(finished.sentence(names: name, today: Date())).font(.callout)
                    Text(thisWeek).font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Exception")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { done(finished) }.disabled(!finished.isComplete)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 520)
        .onAppear {
            if let day = exception.day.flatMap({ UpNextLedger.day(from: $0) }) { oneDay = day }
            if let last = exception.until.flatMap({ UpNextLedger.day(from: $0) }) { until = last }
            if let first = exception.from.flatMap({ UpNextLedger.day(from: $0) }) {
                from = first
                startsLater = true
            }
        }
    }

    private var parts: [UpNextException.Part] {
        exception.kind == .twoInHalf ? [.morning, .afternoon] : UpNextException.Part.allCases
    }

    /// The exception as Add would save it: the dates written in, the fields
    /// the kind doesn't use cleared.
    var finished: UpNextException {
        var copy = exception
        copy.day = UpNextLedger.dayString(oneDay)
        copy.until = UpNextLedger.dayString(until)
        copy.from = startsLater ? UpNextLedger.dayString(from) : nil
        return copy.normalized()
    }

    private var thisWeek: String { finished.thisWeek(today: Date(), calendar: calendar) }

    private func name(_ id: String) -> String {
        roster.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? "A child"
    }

    private var noteBinding: Binding<String> {
        Binding(get: { exception.note ?? "" }, set: { exception.note = $0.isEmpty ? nil : $0 })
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
}
