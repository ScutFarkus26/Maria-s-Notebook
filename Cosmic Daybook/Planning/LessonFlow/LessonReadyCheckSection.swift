// LessonReadyCheckSection.swift
// The top of the lesson page (plan "Giving a lesson", step 3, mockups M1 and
// M2): "Who's in it, and are they ready?". One row per child (Got it / Shaky
// / didn't have it on the lesson before, her practice and follow-up on the
// strand, and Ready / Almost / Not yet); 9 or more children fold the ready
// ones into one line with Show all. Along the bottom, within reach of a
// thumb on the iPad mini: "2 of 4 ready" and why, then Give it now, Give it
// without <child>, and Later (This afternoon, Tomorrow, In 2 days, Pick a
// day…). The rules are `LessonReadyCheck`; the moves `LessonFlowLater`.

import SwiftUI

struct LessonReadyCheckSection: View {
    let check: LessonReadyCheck
    /// Nil hides the buttons (a lesson already given, or no plan).
    var onGiveNow: (() -> Void)?
    var onGiveWithout: (([ReadyCheckChild]) -> Void)?
    var onLater: ((LessonFlowLater) -> Void)?

    @State private var showsAll = false
    @State private var picksDay = false
    @State private var pickedDay = AppCalendar.startOfDay(Date())

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Who's in it, and are they ready?")
                .font(AppTheme.ScaledFont.bodySemibold)
            if check.folds && !showsAll {
                foldedLine
                ForEach(check.exceptions) { childRow($0) }
            } else {
                ForEach(check.children) { childRow($0) }
            }
            summary
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .sheet(isPresented: $picksDay) { dayPicker }
    }

    // MARK: - Rows

    /// "7 of 9 are ready" with their names and Show all.
    private var foldedLine: some View {
        let ready = check.children.filter { $0.readiness(exempt: check.exempt) == .ready }
        return VStack(alignment: .leading, spacing: 4) {
            Label("\(ready.count) of \(check.children.count) are ready", systemImage: "checkmark.circle.fill")
                .font(AppTheme.ScaledFont.calloutSemibold)
                .foregroundStyle(.green)
            Text(ready.map(\.name).joined(separator: ", "))
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
            Button("Show all \(check.children.count)") { showsAll = true }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        }
    }

    private func childRow(_ child: ReadyCheckChild) -> some View {
        let readiness = child.readiness(exempt: check.exempt)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(child.name).font(AppTheme.ScaledFont.calloutSemibold)
                Spacer(minLength: 8)
                Text(readiness.title)
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(color(readiness))
                    .background(color(readiness).opacity(0.15), in: Capsule())
            }
            if let previous = child.previousLesson {
                if let day = child.previousGivenOn {
                    fact(
                        child.shaky ? "Shaky" : "Got it",
                        detail: "\(previous), \(Self.day(day))",
                        warns: child.shaky && !check.exempt
                    )
                } else {
                    fact("Didn't have it", detail: "\(previous) (the lesson before)", warns: !check.exempt)
                }
            }
            ForEach(child.work) { work in
                if work.isOpen {
                    fact(
                        "\(work.kindTitle) open",
                        detail: work.title + (work.isNeededFirst ? " · needed first" : " · not needed first"),
                        warns: !check.exempt
                    )
                } else {
                    fact("\(work.kindTitle) done", detail: work.doneOn.map(Self.day) ?? work.title, warns: false)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ title: String, detail: String, warns: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: warns ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(warns ? .orange : .green)
                .accessibilityHidden(true)
            Text(title).font(AppTheme.ScaledFont.captionSemibold)
            Text(detail)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func color(_ readiness: LessonReadiness) -> Color {
        switch readiness {
        case .ready: .green
        case .almost: .orange
        case .notYet: .red
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: - Summary and choices

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text(check.summary).font(AppTheme.ScaledFont.bodySemibold)
            if !check.reasons.isEmpty {
                Text(check.reasons)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if onGiveNow != nil || onLater != nil {
                FlowLayout(spacing: 8) {
                    if let onGiveNow {
                        Button(action: onGiveNow) {
                            Text("Give It Now").font(AppTheme.ScaledFont.bodySemibold).frame(minHeight: 32)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                    }
                    let without = check.notYet
                    if let onGiveWithout, !without.isEmpty, without.count < check.children.count {
                        Button("Give It Without \(PresentationSessionSummary.list(without.map(\.name)))") {
                            onGiveWithout(without)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                    if let onLater { laterMenu(onLater) }
                }
            }
        }
    }

    private func laterMenu(_ onLater: @escaping (LessonFlowLater) -> Void) -> some View {
        Menu {
            if LessonFlowLater.offersThisAfternoon() {
                Button("This Afternoon") { onLater(.thisAfternoon) }
            }
            Button("Tomorrow") { onLater(.tomorrow) }
            Button("In 2 Days") { onLater(.inTwoDays) }
            Button("Pick a Day…") { picksDay = true }
        } label: {
            Text("Or Later").frame(minHeight: 32)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .fixedSize()
        .frame(minHeight: 44)
    }

    private var dayPicker: some View {
        NavigationStack {
            DatePicker("Day", selection: $pickedDay, in: AppCalendar.startOfDay(Date())..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Pick a day")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picksDay = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Move") {
                            picksDay = false
                            onLater?(.day(pickedDay))
                        }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 420)
        #endif
    }
}
