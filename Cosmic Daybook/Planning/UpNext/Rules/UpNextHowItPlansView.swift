//
//  UpNextHowItPlansView.swift
//  Cosmic Daybook
//
//  Settings › Up next › How Up next plans a day (plan "Up next rules in
//  Settings"; mockup "Main" and "Mini"): the planner's rules as seven
//  numbered steps of plain sentences with their numbers and switches inline.
//  Changes are a draft until "When should this start?" (UpNextRulesApplyBar).
//  Every setting shows "changed · reset" while it isn't its standard value.
//

import CoreData
import SwiftUI

struct UpNextHowItPlansView: View {
    @Environment(\.managedObjectContext) var viewContext
    @Environment(SaveCoordinator.self) var saveCoordinator
    @Environment(\.isSampleClassroom) var isSampleClassroom
    @State var model = UpNextRulesModel()
    @State var dayTimes = UpNextLedger.DayTimes.standard
    @State var lessonLength = UpNextLedger.standardLength

    let standard = UpNextSettings.standard

    var ledger: UpNextLedger {
        (isSampleClassroom ? UpNextLedger.sampleClass : .synced).withRecords(in: viewContext)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Up next follows these steps, in this order, every morning. Change a number or a switch, "
                + "then try it on \(model.nextDayName) and choose when it starts.")
                .font(.subheadline).foregroundStyle(.secondary)
            fillTheDay
            whoGoesFirst
            herLesson
            buildTheGroup
            howManyADay
            whenThingsChange
            adolescents
            UpNextRulesApplyBar(model: model, ledger: ledger)
            if model.draft != standard {
                Button("Put everything back to standard") { model.draft = standard }
                    .buttonStyle(.bordered)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        model.load(context: viewContext)
        dayTimes = ledger.standardDayTimes
        lessonLength = ledger.standardLength
    }

    // MARK: - Bindings

    /// The draft's value at `path`.
    func binding<Value>(_ path: WritableKeyPath<UpNextSettings, Value>) -> Binding<Value> {
        Binding(get: { model.draft[keyPath: path] }, set: { model.draft[keyPath: path] = $0 })
    }

    /// "changed · reset" for the draft's value at `path`.
    func tag<Value: Equatable>(_ path: WritableKeyPath<UpNextSettings, Value>) -> some View {
        UpNextChangedTag(isChanged: model.draft[keyPath: path] != standard[keyPath: path]) {
            model.draft[keyPath: path] = standard[keyPath: path]
        }
    }

    // MARK: - 1 Fill the day

    private var fillTheDay: some View {
        UpNextRulesStep(
            number: 1, title: "Fill the day",
            detail: "Lessons fill the time between your fixed blocks (lunch, recess, quiet time, Kodesh). "
                + "Whatever doesn't fit goes first the next school day."
        ) {
            UpNextRuleRow {
                Text("Day starts \(UpNextRulesWords.clock(dayTimes.start)) · last lesson starts by "
                    + UpNextRulesWords.clock(dayTimes.cleanUp))
                Text("set in Settings › Schedules").font(.caption).foregroundStyle(.secondary)
            }
            UpNextRuleRow {
                Text("A lesson takes")
                UpNextNumberPill(value: lengthBinding, range: 5...180, step: 5, label: "A lesson takes") { "\($0) min" }
                Text("unless the lesson has its own length")
                UpNextChangedTag(isChanged: lessonLength != UpNextLedger.standardLength) {
                    lengthBinding.wrappedValue = UpNextLedger.standardLength
                }
            }
        }
    }

    /// The standing lesson length, the same one Settings › Schedules sets: saved at once.
    private var lengthBinding: Binding<Int> {
        Binding(
            get: { lessonLength },
            set: { minutes in
                lessonLength = minutes
                ledger.setStandardLength(minutes)
                saveCoordinator.save(viewContext, reason: "Change the lesson length")
            }
        )
    }

    // MARK: - 3 Her lesson

    private var herLesson: some View {
        UpNextRulesStep(
            number: 3, title: "Her lesson",
            detail: "The next lesson in her longest-waiting strand. Lessons in a When ready subject come once "
                + "you mark them ready."
        ) {
            UpNextRuleRow {
                Toggle("Practice comes before the next lesson", isOn: binding(\.practiceFirst))
                    .fixedSize()
                tag(\.practiceFirst)
            }
            if model.draft.practiceFirst {
                UpNextRuleRow {
                    Text("Practice untouched")
                    UpNextNumberPill(value: binding(\.practiceStaleDays), range: 1...30,
                                     label: "Practice untouched for", words: UpNextRulesWords.days)
                    Text("asks \"Check she's ready\"")
                    tag(\.practiceStaleDays)
                }
            }
            UpNextRuleRow {
                Toggle("Wait for the lessons a lesson needs first", isOn: binding(\.usePrerequisites)).fixedSize()
                tag(\.usePrerequisites)
            }
            Text("How each subject is planned, and each strand's Whole class for now, are under Subjects and "
                + "strands below.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - 4 Build the group

    private var buildTheGroup: some View {
        UpNextRulesStep(
            number: 4, title: "Build the group",
            detail: "Other children ready for the same lesson join her, longest-waiting first."
        ) {
            UpNextRuleRow {
                Text("Best size")
                UpNextNumberPill(value: binding(\.bestGroupFrom), range: 1...max(1, model.draft.largestGroup),
                                 label: "Best group size from") {
                    "\($0) to \(model.draft.largestGroup)"
                }
                tag(\.bestGroupFrom)
            }
            UpNextRuleRow {
                Text("Largest")
                UpNextNumberPill(value: binding(\.largestGroup), range: 1...12, label: "Largest group") { "\($0)" }
                Text("· bigger splits evenly (6 is 3 and 3)").foregroundStyle(.secondary)
                tag(\.largestGroup)
            }
            UpNextRuleRow {
                Text("Hold a lone child up to")
                UpNextNumberPill(value: binding(\.waitForGroupDays), range: 0...5,
                                 label: "Hold a lone child up to", words: UpNextRulesWords.schoolDays)
                Text("so others can catch up")
                tag(\.waitForGroupDays)
            }
            UpNextRuleRow {
                Text("Biology, Geography and History: one big group when")
                UpNextNumberPill(value: binding(\.bigGroupShare), range: 25...100, step: 25,
                                 label: "One big group when this share of the class is due",
                                 words: UpNextRulesWords.share)
                Text("of the class is due")
                tag(\.bigGroupShare)
            }
            Text("Who's kept apart or together, who's out when, and one-off allowances are under Exceptions.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - 5 How many a day

    private var howManyADay: some View {
        UpNextRulesStep(number: 5, title: "How many a day") {
            UpNextRuleRow {
                Toggle("At most one lesson in the morning and one in the afternoon for each child",
                       isOn: binding(\.onePerHalf))
                tag(\.onePerHalf)
            }
            UpNextRuleRow {
                Toggle("A second lesson only in a different subject", isOn: binding(\.secondOtherSubject))
                tag(\.secondOtherSubject)
            }
            UpNextRuleRow {
                Toggle("Warn me and ask when I put two in one half day myself", isOn: binding(\.warnTwoInHalf))
                tag(\.warnTwoInHalf)
            }
        }
    }

    // MARK: - 6 When things change

    private var whenThingsChange: some View {
        UpNextRulesStep(number: 6, title: "When things change") {
            UpNextRuleRow {
                Text("Half the group or more is out: the lesson waits up to")
                UpNextNumberPill(value: binding(\.postpones), range: 0...3,
                                 label: "Half the group out: the lesson waits up to",
                                 words: UpNextRulesWords.schoolDays)
                tag(\.postpones)
            }
            UpNextRuleRow {
                Text("Not ready: the group waits with her up to")
                UpNextNumberPill(value: binding(\.groupWaitsDays), range: 0...5,
                                 label: "Not ready: the group waits up to", words: UpNextRulesWords.days)
                Text("then the others go ahead")
                tag(\.groupWaitsDays)
            }
            UpNextRuleRow {
                Text("After")
                UpNextNumberPill(value: binding(\.notReadyFlag), range: 1...5,
                                 label: "Not ready this many times asks you", words: UpNextRulesWords.times)
                Text("not ready on one lesson, ask me")
                tag(\.notReadyFlag)
            }
        }
    }
}
