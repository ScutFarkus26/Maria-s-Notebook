//
//  UpNextWeekGridView.swift
//  Cosmic Daybook
//
//  The week grid: each upper elementary child against the five subjects
//  over the last five school days, showing when she was given one, today,
//  the preview day she is due, a plan nobody recorded, or Pick strand. Tap a
//  cell to pick her strand in an "In order" subject (one, two or three; the app
//  never picks) or mark a lesson ready in a "When ready" one. "Whole class"
//  subjects aren't planned per child, so their cells only show when given.
//
//  The weekly look (plan "Lessons essentials", step 6, `UpNextWeeklyLook`):
//  Days since swaps the cells for the school days since each child's last
//  lesson in the subject, and under the grid are the practice older than
//  three weeks and the "Mastered?" questions, answered in one tap.
//

import SwiftUI

struct UpNextWeekGridView: View {
    let model: UpNextTodayModel
    let onClose: () -> Void

    @State private var picking: UpNextStrandPick?
    @State private var markingReady: UpNextStrandPick?
    @State private var showsDaysSince = false
    @State private var practice = UpNextWeeklyLook.PracticeLists()
    @State private var schoolDays: [Date] = []
    @State private var failure: String?
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        NavigationStack {
            // Only the grid scrolls sideways: the whole sheet scrolling both
            // ways left the practice rows unwrapped, so the content grew wider
            // than the window and the grid sat centered in it, cut off (Mac).
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    Picker("Show", selection: $showsDaysSince) {
                        Text("This week").tag(false)
                        Text("Days since").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                    .padding([.horizontal, .top])
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 0) {
                            grid.padding()
                            legend.padding(.horizontal)
                        }
                    }
                    if let failure {
                        Text(failure).font(.callout).foregroundStyle(.red).padding(.horizontal)
                    }
                    UpNextWeeklyPracticeLists(lists: practice, onAnswer: answer)
                        .padding([.horizontal, .bottom])
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear(perform: loadPractice)
            // Up next may finish loading after the grid opens.
            .onChange(of: model.loaded?.input.today) { loadPractice() }
            .navigationTitle("Week grid")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Back to Up next", action: onClose) }
            }
            .sheet(item: $picking) { pick in
                UpNextStrandPicker(model: model, pick: pick) { picking = nil }
            }
            .sheet(item: $markingReady) { pick in
                UpNextMarkReadySheet(model: model, child: pick.child, subject: pick.subject) { markingReady = nil }
            }
        }
        #if os(macOS)
        .frame(minWidth: 820, minHeight: 520)
        #endif
    }

    /// Each child against the five subjects.
    private var grid: some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                Text("Child").font(.caption.weight(.semibold)).frame(width: 120, alignment: .leading)
                ForEach(UpNextSubject.allCases, id: \.self) { subject in
                    Text(subject.title).font(.caption.weight(.semibold)).frame(width: 104)
                }
            }
            ForEach(model.lineChildren, id: \.id) { child in
                GridRow {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(child.name).font(.caption)
                        if child.isAdolescent {
                            Text("Adolescent").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 120, alignment: .leading)
                    ForEach(UpNextSubject.allCases, id: \.self) { subject in
                        let mode = model.mode(subject)
                        let cell = model.result?.grid[child.id]?[subject] ?? .pickStrand
                        Button {
                            let pick = UpNextStrandPick(child: child, subject: subject)
                            if mode == .whenReady { markingReady = pick } else { picking = pick }
                        } label: {
                            if showsDaysSince, let input = model.loaded?.input {
                                UpNextDaysSinceCell(
                                    days: UpNextWeeklyLook.daysSince(
                                        child: child.id, subject: subject, input: input,
                                        schoolDays: schoolDays
                                    ),
                                    window: schoolDays.count
                                )
                            } else {
                                UpNextGridCellView(cell: cell)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(mode == .wholeClass || cell == .notPlanned)
                        .accessibilityLabel("\(child.name), \(subject.title)")
                    }
                }
            }
        }
    }

    private func loadPractice() {
        guard let input = model.loaded?.input else { return }
        practice = UpNextWeeklyLook.practice(input: input, context: viewContext)
        schoolDays = UpNextWeeklyLook.schoolDays(before: input.today, context: viewContext)
    }

    /// Still going / Not yet, Done, Mastered on a practice row, saved at once.
    private func answer(_ item: UpNextWeeklyLook.Practice, _ answer: PracticeAnswer) {
        do {
            try LessonRecorder.settle(
                [item.workObjectID: answer], context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            failure = nil
            loadPractice()
        } catch {
            failure = "Couldn't save that. Try again."
        }
    }

    private var legend: some View {
        HStack(spacing: 10) {
            UpNextGridCellView(cell: .given(Date.distantPast), label: "Given")
            UpNextGridCellView(cell: .today, label: "Today")
            UpNextGridCellView(cell: .preview(Date.distantPast), label: "Preview day")
            UpNextGridCellView(cell: .notRecorded(Date.distantPast), label: "Planned, not recorded")
            UpNextGridCellView(cell: .pickStrand, label: "No strand: tap to pick")
            UpNextGridCellView(cell: .nothingReady, label: "Nothing ready: tap to mark one")
        }
        .padding(.bottom)
    }
}

/// Which child and subject the strand picker is for.
struct UpNextStrandPick: Identifiable {
    var id: String { child.id + "|" + subject.rawValue }
    let child: UpNextChild
    let subject: UpNextSubject
}

struct UpNextGridCellView: View {
    let cell: UpNextGridCell
    var label: String?

    var body: some View {
        Text(label ?? text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.vertical, 6)
            .padding(.horizontal, 6)
            .frame(minWidth: label == nil ? 104 : nil)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(border, style: stroke))
    }

    private var text: String {
        switch cell {
        case .given(let day): "Given \(day.formatted(.dateTime.month(.abbreviated).day()))"
        case .today: "Today"
        case .preview(let day): day.formatted(.dateTime.weekday(.abbreviated))
        case .notRecorded(let day): "Not recorded \(day.formatted(.dateTime.month(.abbreviated).day()))"
        case .pickStrand: "Pick strand"
        case .waiting: "Waiting"
        case .nothingReady: "Nothing ready"
        case .wholeClass: "Whole class"
        case .notPlanned: "Not planned"
        }
    }

    private var foreground: Color {
        switch cell {
        case .given: .green
        case .today: .white
        case .preview: .blue
        case .notRecorded: .orange
        case .pickStrand, .waiting, .nothingReady, .wholeClass, .notPlanned: .secondary
        }
    }

    private var background: Color {
        switch cell {
        case .given: .green.opacity(0.12)
        case .today: .blue
        case .notRecorded: .orange.opacity(0.12)
        default: .clear
        }
    }

    private var border: Color {
        switch cell {
        case .given: .green.opacity(0.4)
        case .today: .blue
        case .preview: .blue.opacity(0.35)
        case .notRecorded: .orange.opacity(0.5)
        case .pickStrand, .waiting, .nothingReady: .secondary.opacity(0.5)
        case .wholeClass, .notPlanned: .clear
        }
    }

    private var stroke: StrokeStyle {
        cell == .pickStrand ? StrokeStyle(lineWidth: 1, dash: [3, 2]) : StrokeStyle(lineWidth: 1)
    }
}

/// Pick a child's strand in a subject (one, or up to three at once), or none.
/// Ticking a third asks first; nothing already ticked is dropped.
struct UpNextStrandPicker: View {
    let model: UpNextTodayModel
    let pick: UpNextStrandPick
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var chosen: [UpNextStrand] = []
    @State private var everyoneWithout = false
    /// A strand ticked past two, waiting on "Follow all three".
    @State private var extra: UpNextStrand?
    @State private var showsLimit = false

    /// Finished strands left out; ones needing a prerequisite greyed, last.
    private var options: [UpNextStrandOption] {
        model.strandOptions(child: pick.child.id, subject: pick.subject)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(options) { option in
                        Button {
                            toggle(option.strand)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(option.strand.sequence)
                                    if UpNextSubject.isHistory(option.strand.area) {
                                        Text("History").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let needs = option.needsLine {
                                        Text(needs).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if chosen.contains(option.strand) { Image(systemName: "checkmark") }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!option.isAvailable)
                        .foregroundStyle(option.isAvailable ? .primary : .secondary)
                    }
                } header: {
                    Text("\(pick.child.name) · \(pick.subject.title)")
                } footer: {
                    Text("Keep one strand, or two at once (three if you need to). "
                         + "Her next lesson is the next one in each she hasn't had.")
                }
                let without = model.childrenWithoutStrand(pick.subject).filter { $0 != pick.child.id }
                if !without.isEmpty {
                    Toggle("Also for the \(without.count) others with no \(pick.subject.title) strand",
                           isOn: $everyoneWithout)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Pick a strand")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 440)
        #endif
        .alert(extraTitle, isPresented: extraBinding, presenting: extra) { strand in
            Button("Follow all three") { chosen.append(strand) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(extraMessage)
        }
        .alert("\(pick.child.name) already follows three \(pick.subject.title) strands", isPresented: $showsLimit) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Three is the most at once. Untick one of them first, then tick the new one.")
        }
        .onAppear {
            let offered = Set(options.filter(\.isAvailable).map(\.strand))
            chosen = model.currentStrands(child: pick.child.id, subject: pick.subject).filter(offered.contains)
        }
    }

    /// Ticks or unticks a strand. A third asks first and a fourth is
    /// refused; neither drops one already ticked.
    private func toggle(_ strand: UpNextStrand) {
        if let index = chosen.firstIndex(of: strand) {
            chosen.remove(at: index)
        } else if chosen.count >= StrandPickStore.maxPerSubject {
            showsLimit = true
        } else if chosen.count == 2 {
            extra = strand
        } else {
            chosen.append(strand)
        }
    }

    private var extraBinding: Binding<Bool> {
        Binding(get: { extra != nil }, set: { if !$0 { extra = nil } })
    }

    private var extraTitle: String { "Follow three \(pick.subject.title) strands?" }

    /// "Zahava W already follows two Math strands: Fractions and Long
    /// Division. With a third, …"
    private var extraMessage: String {
        let both = chosen.map(\.sequence).joined(separator: " and ")
        return "\(pick.child.name) already follows two \(pick.subject.title) strands: \(both). "
            + "With a third, Up next gives her lessons from each in turn, so each strand moves more slowly."
    }

    private func save() {
        var children = [pick.child.id]
        if everyoneWithout {
            children += model.childrenWithoutStrand(pick.subject).filter { $0 != pick.child.id }
        }
        model.pickStrands(chosen, subject: pick.subject, for: children, context: viewContext)
        onClose()
    }
}
