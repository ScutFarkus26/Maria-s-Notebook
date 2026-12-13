// UpNextStartSheet.swift
// The slim Start sheet (plan "Giving a lesson", step 2). Start only opens it
// when there is a question (`UpNextStartAnswers.asks`): earlier practice to
// check (Done / Keep practicing / Set aside), Up next's ready checks, or a
// child attendance marks away. Who is here; for a child who isn't, move the
// whole group, give it without her and give it to her later today, or give
// it without her and give it to her next school day. Cancel, and Start
// Lesson (or Move to Tomorrow). "Not today" went: moving the group does the
// same. The flow around it is `LessonFlowHost`.

import CoreData
import SwiftUI

/// What the sheet asks for, worked out apart from the view so it is tested.
struct UpNextStartAnswers: Equatable {
    /// Child ids (strings) who are here.
    var here: Set<String>
    /// Earlier practice id → Done, Keep practicing or Set aside.
    var practice: [String: PracticeAnswer] = [:]
    var choice: Choice = .laterToday

    /// What happens when someone isn't here (Danny, 2026-12-12).
    enum Choice: String, CaseIterable, Identifiable {
        /// The whole group moves to the next school day.
        case moveGroup
        /// Given without her now; she gets it later today, on a plan of her own.
        case laterToday
        /// Given without her now; she gets it on the next school day.
        case nextSchoolDay
        var id: String { rawValue }
    }

    init(children: [UpNextRecordChild]) {
        here = Set(children.filter { !$0.isAbsent }.map(\.id))
    }

    /// Whether Start has anything to ask: someone away by attendance,
    /// earlier practice to look at, or Up next's ready checks. With none,
    /// Start is a single tap.
    static func asks(_ given: UpNextGiven, readyChecks: [String]) -> Bool {
        !readyChecks.isEmpty
            || given.children.contains { $0.isAbsent || !$0.earlierPractice.isEmpty }
    }

    /// The children not here, in the sheet's order.
    func away(_ children: [UpNextRecordChild]) -> [UpNextRecordChild] {
        children.filter { !here.contains($0.id) }
    }

    /// What Start does.
    enum Outcome: Equatable {
        /// Start now, after taking `without` off the lesson (empty: everyone
        /// is here). `laterToday` puts them on it again later today, else on
        /// the next school day.
        case start(without: Set<UUID>, laterToday: Bool)
        /// The whole group goes to the next school day; nothing starts.
        case moveGroup
    }

    func outcome(_ children: [UpNextRecordChild]) -> Outcome {
        let away = away(children)
        if away.isEmpty { return .start(without: [], laterToday: false) }
        if choice == .moveGroup || away.count == children.count { return .moveGroup }
        return .start(without: Set(away.compactMap { UUID(uuidString: $0.id) }), laterToday: choice == .laterToday)
    }

    /// "Avital isn't available" / "Maya S and Theo R aren't available".
    static func awayTitle(_ away: [UpNextRecordChild]) -> String {
        "\(PresentationSessionSummary.list(away.map(\.name))) \(away.count == 1 ? "isn't" : "aren't") available"
    }

    /// The three choices' words, for one child or several.
    static func title(_ choice: Choice, away: [UpNextRecordChild]) -> String {
        let her = away.count == 1 ? "her" : "them"
        return switch choice {
        case .moveGroup: "Move the whole group"
        case .laterToday: "Give it without \(her), and give it to \(her) later today"
        case .nextSchoolDay: "Give it without \(her), and give it to \(her) next school day"
        }
    }
}

struct UpNextStartSheet: View {
    let given: UpNextGiven
    /// Saves the answers to earlier practice; false when the save failed.
    let onSettle: ([NSManagedObjectID: PracticeAnswer]) -> Bool
    let onOutcome: (UpNextStartAnswers.Outcome) -> Void
    let onCancel: () -> Void
    /// "Check Naomi is ready for Long Division." (Up next's card notes).
    let readyChecks: [String]

    @State private var answers: UpNextStartAnswers
    @State private var message: String?

    init(
        given: UpNextGiven,
        onSettle: @escaping ([NSManagedObjectID: PracticeAnswer]) -> Bool,
        onOutcome: @escaping (UpNextStartAnswers.Outcome) -> Void,
        onCancel: @escaping () -> Void,
        readyChecks: [String] = []
    ) {
        self.given = given
        self.readyChecks = readyChecks
        self.onSettle = onSettle
        self.onOutcome = onOutcome
        self.onCancel = onCancel
        _answers = State(initialValue: UpNextStartAnswers(children: given.children))
    }

    private var practiceRows: [(child: UpNextRecordChild, practice: UpNextEarlierPractice)] {
        given.children.flatMap { child in child.earlierPractice.map { (child, $0) } }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !practiceRows.isEmpty || !readyChecks.isEmpty {
                    Section("Check before you start") {
                        ForEach(readyChecks, id: \.self) { check in
                            Label(check, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                        }
                        ForEach(practiceRows, id: \.practice.id) { row in
                            practiceRow(row.child, row.practice)
                        }
                    }
                }
                Section("Who is here?") {
                    ForEach(given.children) { child in
                        Toggle(isOn: hereBinding(child.id)) {
                            Text(child.name)
                        }
                        .frame(minHeight: 44)
                    }
                }
                let away = answers.away(given.children)
                if !away.isEmpty, away.count < given.children.count {
                    Section {
                        Picker(UpNextStartAnswers.awayTitle(away), selection: $answers.choice) {
                            ForEach([UpNextStartAnswers.Choice.moveGroup, .laterToday, .nextSchoolDay]) { choice in
                                Text(UpNextStartAnswers.title(choice, away: away)).tag(choice)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text(UpNextStartAnswers.awayTitle(away))
                    }
                }
                if let message {
                    Text(message).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(given.lessonName)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(startTitle) { start() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private var startTitle: String {
        answers.outcome(given.children) == .moveGroup ? "Move to Tomorrow" : "Start Lesson"
    }

    private func practiceRow(_ child: UpNextRecordChild, _ practice: UpNextEarlierPractice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(child.name) · \(practice.title)")
            Picker("\(child.name), \(practice.title)", selection: practiceBinding(practice.id)) {
                Text("Done").tag(PracticeAnswer?.some(.done))
                Text("Keep practicing").tag(PracticeAnswer?.some(.stillGoing))
                Text("Set aside").tag(PracticeAnswer?.some(.setAside))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func hereBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { answers.here.contains(id) },
            set: { isOn in
                if isOn { answers.here.insert(id) } else { answers.here.remove(id) }
            }
        )
    }

    private func practiceBinding(_ id: String) -> Binding<PracticeAnswer?> {
        Binding(get: { answers.practice[id] }, set: { answers.practice[id] = $0 })
    }

    private func start() {
        let byObject = Dictionary(
            practiceRows.compactMap { row in
                answers.practice[row.practice.id].map { (row.practice.workObjectID, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        if !byObject.isEmpty, !onSettle(byObject) {
            message = "Couldn't save the earlier work. Try again."
            return
        }
        onOutcome(answers.outcome(given.children))
    }
}
