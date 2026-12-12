// UpNextStartSheet.swift
// Start on the lesson page (plan "Up next running list", step 3): before a
// lesson begins, the guide checks earlier work ("Done" / "Keep practicing"),
// says who is here, and, when someone isn't, either moves the whole group to
// the next school day or gives it without her (she goes onto the same lesson
// the next school day). Start lesson stamps the start time; the running list
// times everything after it from there, and holds it until Given.

import CoreData
import SwiftUI

/// What the sheet asks for, worked out apart from the view so it is tested.
struct UpNextStartAnswers: Equatable {
    /// Child ids (strings) who are here.
    var here: Set<String>
    /// Earlier practice id → Done or Keep practicing.
    var practice: [String: PracticeAnswer] = [:]
    var choice: Choice = .giveWithout

    enum Choice: String, CaseIterable, Identifiable {
        case moveGroup, giveWithout
        var id: String { rawValue }
    }

    init(children: [UpNextRecordChild]) {
        here = Set(children.filter { !$0.isAbsent }.map(\.id))
    }

    /// The children not here, in the sheet's order.
    func away(_ children: [UpNextRecordChild]) -> [UpNextRecordChild] {
        children.filter { !here.contains($0.id) }
    }

    /// What Start does.
    enum Outcome: Equatable {
        /// Start now, after taking `without` off the lesson (empty: everyone is here).
        case start(without: Set<UUID>)
        /// The whole group goes to the next school day; nothing starts.
        case moveGroup
    }

    func outcome(_ children: [UpNextRecordChild]) -> Outcome {
        let away = away(children)
        if away.isEmpty { return .start(without: []) }
        if choice == .moveGroup || away.count == children.count { return .moveGroup }
        return .start(without: Set(away.compactMap { UUID(uuidString: $0.id) }))
    }

    /// "Maya S isn't here" / "Maya S and Theo R aren't here".
    static func awayTitle(_ away: [UpNextRecordChild]) -> String {
        "\(PresentationSessionSummary.list(away.map(\.name))) \(away.count == 1 ? "isn't" : "aren't") here"
    }

    /// "Give it without Maya S" / "Give it without Maya S and Theo R".
    static func withoutTitle(_ away: [UpNextRecordChild]) -> String {
        "Give it without \(PresentationSessionSummary.list(away.map(\.name)))"
    }
}

struct UpNextStartSheet: View {
    let given: UpNextGiven
    /// Saves the answers to earlier practice; false when the save failed.
    let onSettle: ([NSManagedObjectID: PracticeAnswer]) -> Bool
    let onOutcome: (UpNextStartAnswers.Outcome) -> Void
    /// Not today: the lesson moves to the next school day.
    let onNotToday: () -> Void
    let onCancel: () -> Void
    /// "Check Naomi is ready for Long Division." (Up next's card notes).
    let readyChecks: [String]

    @State private var answers: UpNextStartAnswers
    @State private var message: String?

    init(
        given: UpNextGiven,
        onSettle: @escaping ([NSManagedObjectID: PracticeAnswer]) -> Bool,
        onOutcome: @escaping (UpNextStartAnswers.Outcome) -> Void,
        onNotToday: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        readyChecks: [String] = []
    ) {
        self.given = given
        self.readyChecks = readyChecks
        self.onSettle = onSettle
        self.onOutcome = onOutcome
        self.onNotToday = onNotToday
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
                    }
                }
                let away = answers.away(given.children)
                if !away.isEmpty, away.count < given.children.count {
                    Section {
                        Picker("Someone isn't here", selection: $answers.choice) {
                            Text("Move the group to tomorrow").tag(UpNextStartAnswers.Choice.moveGroup)
                            Text(UpNextStartAnswers.withoutTitle(away)).tag(UpNextStartAnswers.Choice.giveWithout)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text(UpNextStartAnswers.awayTitle(away))
                    } footer: {
                        Text(away.count == 1
                            ? "Given without her, she goes onto this lesson on the next school day."
                            : "Given without them, they go onto this lesson on the next school day.")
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
                ToolbarItem(placement: .secondaryAction) {
                    Button("Not today", action: onNotToday)
                        .help("Moves this lesson to the next school day")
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
