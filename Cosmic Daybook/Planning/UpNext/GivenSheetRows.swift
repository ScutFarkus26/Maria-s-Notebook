//
//  GivenSheetRows.swift
//  Cosmic Daybook
//
//  The Given sheet's rows (`GivenSheet`), apart from its form so they can be
//  drawn on their own: the Everyone row, one child's row, her Not ready
//  reason and each piece of work's "What to do" line (plan "Giving a
//  lesson", step 4).
//

import SwiftUI

/// "Everyone": Had it or Not ready for every child here, and Practice or
/// Follow-up for everyone who had it.
struct GivenEveryoneRow: View {
    let children: [UpNextRecordChild]
    @Binding var answers: GivenAnswers

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Everyone").font(.scaled(.subheadline, mac: 14, weight: .semibold))
                Spacer(minLength: 8)
                ForEach([LessonOutcome.hadIt, .notReady]) { outcome in
                    Button(outcome.title) { answers.setEveryone(outcome, children) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(minHeight: 44)
                }
            }
            HStack(spacing: 8) {
                GivenChip(title: "Practice", isOn: answers.everyonePractising(children)) {
                    answers.setEveryonePractising(!answers.everyonePractising(children), children)
                }
                GivenChip(title: "Follow-up", isOn: answers.everyoneFollowUp(children)) {
                    answers.setEveryoneFollowUp(!answers.everyoneFollowUp(children), children)
                }
            }
            .disabled(!answers.anyoneHadIt(children))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("For everyone here")
            if answers.anyoneFollowUp(children) {
                GivenEveryoneFollowUpLine(children: children, answers: $answers)
            }
        }
    }
}

/// One child: her outcome (Took part, Not ready, Away). Took part: Got it or
/// Shaky, then Practice, Follow-up and Mastered, each piece of work with its
/// own "What to do" line and Needed first, a follow-up She chose or You set
/// it. Not ready: why not. A note about her, and any earlier open practice
/// on the strand below.
struct GivenChildRow: View {
    let child: UpNextRecordChild
    @Binding var answers: GivenAnswers

    var body: some View {
        let outcome = answers.outcome(of: child)
        VStack(alignment: .leading, spacing: 8) {
            Text(child.name).font(.scaled(.subheadline, mac: 14, weight: .semibold))
            Picker(child.name, selection: Binding(
                get: { answers.outcome(of: child) },
                set: { answers.outcomes[child.id] = $0 }
            )) {
                ForEach([LessonOutcome.hadIt, .notReady, .absent]) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(minHeight: 44)
            if outcome.isRecorded {
                tookPart
            } else if outcome == .notReady {
                GivenNotReadyWhy(child: child, answers: $answers)
            } else {
                Text("Away: stays planned, first in line for it.")
                    .font(.scaled(.caption, mac: 12))
                    .foregroundStyle(.secondary)
            }
            ForEach(child.earlierPractice) { practice in
                earlierPracticeRow(practice)
            }
            if outcome != .absent {
                TextField("Note about \(child.name) (optional)", text: text(\.childNotes), axis: .vertical)
                .lineLimit(1...3)
                .font(.scaled(.callout, mac: 13))
                .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var tookPart: some View {
        Picker("How well \(child.name) understood it", selection: Binding(
            get: { answers.understanding(of: child.id) },
            set: { answers.understanding[child.id] = $0 }
        )) {
            ForEach(LessonUnderstanding.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(minHeight: 44)
        HStack(spacing: 6) {
            GivenChip(title: "Practice", isOn: answers.practising.contains(child.id)) {
                answers.setPractice(!answers.practising.contains(child.id), for: child.id)
            }
            GivenChip(title: "Follow-up", isOn: answers.followUp.contains(child.id)) {
                answers.setFollowUp(!answers.followUp.contains(child.id), for: child.id)
            }
            GivenChip(title: "Mastered", isOn: answers.mastered.contains(child.id)) {
                answers.mastered.formSymmetricDifference([child.id])
            }
        }
        if answers.practising.contains(child.id) {
            GivenWorkLine(
                kind: "Practice", title: text(\.practiceTitles), neededFirst: flag(\.neededFirstPractice)
            )
        }
        if answers.followUp.contains(child.id) {
            Picker("Who chose the follow-up", selection: Binding(
                get: { answers.childChose.contains(child.id) },
                set: { answers.setChildChose($0, for: child.id) }
            )) {
                Text("She chose").tag(true)
                Text("You set it").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(minHeight: 44)
            GivenWorkLine(
                kind: "Follow-up", title: text(\.followUpTitles), neededFirst: flag(\.neededFirstFollowUp)
            )
        }
    }

    /// Her entry in one of the answers' lines, blank when unset.
    private func text(_ lines: WritableKeyPath<GivenAnswers, [String: String]>) -> Binding<String> {
        Binding(
            get: { answers[keyPath: lines][child.id] ?? "" },
            set: { answers[keyPath: lines][child.id] = $0 }
        )
    }

    /// Whether she is in one of the answers' sets.
    private func flag(_ set: WritableKeyPath<GivenAnswers, Set<String>>) -> Binding<Bool> {
        Binding(
            get: { answers[keyPath: set].contains(child.id) },
            set: { on in
                if on { answers[keyPath: set].insert(child.id) } else { answers[keyPath: set].remove(child.id) }
            }
        )
    }

    private func earlierPracticeRow(_ practice: UpNextEarlierPractice) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Earlier practice: \(practice.title)")
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.orange)
            Picker(practice.title, selection: Binding(
                get: { answers.earlierPractice[practice.id] },
                set: { answers.earlierPractice[practice.id] = $0 }
            )) {
                Text("Not now").tag(PracticeAnswer?.none)
                ForEach(PracticeAnswer.allCases) { Text($0.title).tag(PracticeAnswer?.some($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(minHeight: 44)
        }
    }
}

/// "Why not?" under a child who wasn't ready, and what that choice does.
struct GivenNotReadyWhy: View {
    let child: UpNextRecordChild
    @Binding var answers: GivenAnswers

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Why not?", selection: Binding(
                get: { answers.notReadyWhy[child.id] },
                set: { answers.notReadyWhy[child.id] = $0 }
            )) {
                Text("Why not?").tag(NotReadyReason?.none)
                ForEach(NotReadyReason.allCases, id: \.self) { Text($0.title).tag(NotReadyReason?.some($0)) }
            }
            .pickerStyle(.menu)
            .frame(minHeight: 44)
            Text(answers.notReadyWhy[child.id]?.line ?? "Not ready: stays planned, undated.")
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.secondary)
        }
    }
}

/// One piece of work's "What to do" line and its Needed first switch.
struct GivenWorkLine: View {
    let kind: String
    @Binding var title: String
    @Binding var neededFirst: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("\(kind): what to do (optional)", text: $title, axis: .vertical)
                .lineLimit(1...3)
                .frame(minHeight: 44)
            Toggle("Needed first", isOn: $neededFirst)
                .font(.scaled(.callout, mac: 13))
                .frame(minHeight: 44)
        }
    }
}

/// The Everyone row's follow-up line: typed once, it fills each child's
/// follow-up line, and any child's own line can still be changed to differ.
struct GivenEveryoneFollowUpLine: View {
    let children: [UpNextRecordChild]
    @Binding var answers: GivenAnswers

    var body: some View {
        TextField("Follow-up for everyone: what to do (optional)", text: Binding(
            get: { answers.followUpTitle },
            set: { answers.setEveryoneFollowUpTitle($0, children) }
        ), axis: .vertical)
            .lineLimit(1...3)
            .frame(minHeight: 44)
    }
}

/// The follow-up work's "What to do" line, one for every child with Follow-up.
struct GivenFollowUpField: View {
    @Binding var title: String

    var body: some View {
        TextField("What to do (optional)", text: $title, axis: .vertical)
            .lineLimit(1...3)
            .frame(minHeight: 44)
    }
}

/// A chip that turns on and off, 44 points tall, sharing the row's width
/// with its neighbors so three fit on an iPhone.
struct GivenChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        // A plain button on a tight rounded fill: the bordered capsule's padding
        // cut "Follow-up" and "Mastered" short three to a row on an iPhone.
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button(action: action) {
            Label(title, systemImage: isOn ? "checkmark.circle.fill" : "circle")
                .font(.scaled(.caption, mac: 12, weight: isOn ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isOn ? Color.accentColor : Color.primary)
                .background(shape.fill(isOn ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12)))
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
