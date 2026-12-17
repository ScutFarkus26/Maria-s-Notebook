// LessonFlowLaterMenu.swift
// The lesson sheet's one "Later" menu beside Start or Finish (Danny,
// 2026-12-16: "too many buttons"). It holds every choice that isn't
// starting or finishing now: move the lesson to This Afternoon, Tomorrow,
// In 2 Days or a day picked; give it without the children who aren't ready;
// record it as already given (Finish without starting); and take back a
// start. The moves are `LessonFlowLater`.

import SwiftUI

struct LessonFlowLaterMenu: View {
    /// The children who aren't ready, when giving it without them is on offer.
    var without: [String] = []
    /// Whether the lesson has been started (no "Already Gave It" then, and
    /// Undo Start instead).
    var isStarted = false
    let onLater: (LessonFlowLater) -> Void
    var onGiveWithout: (() -> Void)?
    var onFinishNow: (() -> Void)?
    var onUndoStart: (() -> Void)?

    @State private var picksDay = false
    @State private var pickedDay = AppCalendar.startOfDay(Date())

    var body: some View {
        Menu {
            Section("Move It") {
                if LessonFlowLater.offersThisAfternoon() {
                    Button("This Afternoon") { onLater(.thisAfternoon) }
                }
                Button("Tomorrow") { onLater(.tomorrow) }
                Button("In 2 Days") { onLater(.inTwoDays) }
                Button("Pick a Day…") { picksDay = true }
            }
            if let onGiveWithout, !without.isEmpty {
                Button("Give It Without \(PresentationSessionSummary.list(without))", action: onGiveWithout)
            }
            if !isStarted, let onFinishNow {
                Button("Already Gave It: Finish Now", action: onFinishNow)
            }
            if isStarted, let onUndoStart {
                Button("Undo Start", role: .destructive, action: onUndoStart)
            }
        } label: {
            Text("Later").frame(minHeight: 32)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.large)
        .fixedSize()
        .frame(minHeight: 44)
        .help("Moves the lesson to another time, or records it as already given")
        .sheet(isPresented: $picksDay) { dayPicker }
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
                            onLater(.day(pickedDay))
                        }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 420)
        #endif
    }
}
