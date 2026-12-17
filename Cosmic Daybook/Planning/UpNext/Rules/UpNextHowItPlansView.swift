//
//  UpNextHowItPlansView.swift
//  Cosmic Daybook
//
//  Settings › Up next as one page (plan "Up next in three layers", step 6;
//  mockups "Main", "Mini" and "Blocks"), in four parts:
//  1 The basics, which every teacher sets once; 2 More rules, plain
//  sentences with their switches and numbers, and Meetings; 3 Special cases;
//  + the AI assistant, shown only while one is connected through the app's
//  connector. The basics and More rules edit one draft, which changes
//  nothing until "When should this start?" (UpNextRulesApplyBar). Every
//  setting shows "changed · reset" while it isn't its standard value.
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
    @State var modes: [UpNextSubject: UpNextMode] = [:]
    /// Moves when the assistant part adds a special case, so the list reads again.
    @State var specialCasesToken = 0
    @State var assistantConnected = false

    let standard = UpNextSettings.standard

    var ledger: UpNextLedger {
        (isSampleClassroom ? UpNextLedger.sampleClass : .synced).withRecords(in: viewContext)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            basics
                .settingsAnchor(.upNext)
            moreRules
                .settingsAnchor(.upNextMoreRules)
            if model.hasChanges || model.appliedLine != nil {
                UpNextRulesApplyBar(model: model, ledger: ledger)
            }
            // The other class's time is the Merged classes add-on's (it writes
            // these values for older builds), so it never counts as a change here.
            if model.draft.keepingOtherClassTime(of: standard) != standard {
                Button("Put everything back to standard") {
                    model.draft = standard.keepingOtherClassTime(of: model.draft)
                }
                    .buttonStyle(.bordered)
            }
            specialCases
                .settingsAnchor(.upNextExceptions)
            if assistantConnected {
                assistant
            }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .syncedPreferencesDidChange)) { _ in
            assistantConnected = UpNextAssistant.isConnected
            modes = UpNextSettingsStore.current.modes
        }
    }

    private func load() {
        model.load(context: viewContext)
        dayTimes = ledger.standardDayTimes
        lessonLength = ledger.standardLength
        modes = UpNextSettingsStore.current.modes
        assistantConnected = UpNextAssistant.isConnected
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

    // MARK: - 1 The basics

    private var basics: some View {
        UpNextRulesStep(number: 1, title: "The basics", detail: "Every teacher sets these once.") {
            UpNextRuleRow {
                Text("Lessons fill the free time from \(UpNextRulesWords.clock(dayTimes.start)); the last one "
                    + "Up next's last lesson starts before \(UpNextRulesWords.clock(dayTimes.cleanUp)), clean-up")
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
            UpNextRuleRow {
                Text("Groups of up to")
                UpNextNumberPill(value: binding(\.largestGroup), range: 1...12, label: "Groups of up to") {
                    $0 == 1 ? "1 child" : "\($0) children"
                }
                Text("· bigger splits evenly (6 is 3 and 3)").foregroundStyle(.secondary)
                tag(\.largestGroup)
            }
            UpNextRuleRow {
                Toggle("Each child gets at most one lesson a morning and one an afternoon",
                       isOn: binding(\.onePerHalf))
                tag(\.onePerHalf)
            }
            Text("Her next lesson is the next one in her strand, in album order.").font(.callout)
            Text("Each child works in up to 3 strands at once.").font(.callout)
            subjectModes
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

    /// Each subject's mode as a chip; a tap switches it (saved at once, as
    /// Subjects always was). My Class's setting: the Sample Class shows it.
    private var subjectModes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Subjects").font(.subheadline.weight(.semibold))
            FlowLayout(spacing: 6) {
                ForEach(UpNextSubject.allCases, id: \.self) { subject in
                    let mode = currentMode(subject)
                    chip("\(subject.title) · \(mode.title)", isOn: mode == .whenReady) {
                        setMode(mode == .whenReady ? .inOrder : .whenReady, for: subject)
                    }
                    .disabled(isSampleClassroom)
                    .accessibilityLabel(subject.title)
                    .accessibilityValue(mode.title)
                    .accessibilityHint("Switches between In order and When ready")
                }
            }
            Text("Tap a subject to switch it. In order: \(UpNextMode.inOrder.explanation) "
                + "When ready: \(UpNextMode.whenReady.explanation)")
                .font(.caption).foregroundStyle(.secondary)
            Text("A lesson for the whole class is one big group: Biology, Geography and History groups aren't split.")
                .font(.caption).foregroundStyle(.secondary)
            if isSampleClassroom {
                Text("These are My Class's settings. Change them in My Class.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func currentMode(_ subject: UpNextSubject) -> UpNextMode {
        let saved = modes[subject] ?? .standard(for: subject)
        return saved == .wholeClass ? .inOrder : saved
    }

    private func setMode(_ mode: UpNextMode, for subject: UpNextSubject) {
        guard !isSampleClassroom else { return }
        modes[subject] = mode
        UpNextSettingsStore.setMode(mode, for: subject)
    }

    /// A choice in a capsule, filled while it's on.
    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isOn ? Garden.accent.opacity(0.18) : Garden.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(isOn ? Garden.accent : Color.secondary.opacity(0.3)))
                .upNextHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - 3 Special cases

    private var specialCases: some View {
        UpNextRulesStep(
            number: 3, title: "Special cases",
            detail: "One child, one pair or one subject, for a while. They beat More rules until they end, "
                + "but never the basics, and never the lessons you plan yourself."
        ) {
            UpNextExceptionsView(reloadToken: specialCasesToken)
        }
    }

    // MARK: - + AI assistant

    private var assistant: some View {
        UpNextRulesStep(badge: "+", title: "AI assistant") {
            UpNextAssistantSection(model: model) { specialCasesToken += 1 }
        }
    }
}
