//
//  GivenSheetRows.swift
//  Cosmic Daybook
//
//  The Given sheet's rows (`GivenSheet`), apart from its form so they can be
//  drawn on their own: the Everyone row, one child's row and the follow-up
//  work's "What to do" line. A child's row reads like the old Up next record
//  sheet: her outcome on one line (Had it, Not ready, Absent), and when she
//  had it, what comes next on a second: Practice, Follow-up (either or
//  both) and Mastered, and with Follow-up whether you set it or she chose it.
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
        }
    }
}

/// One child: her outcome, then, when she had it, Practice, Follow-up and
/// Mastered, and You set it / She chose under a follow-up; any earlier open
/// practice on the strand below.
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
                if answers.followUp.contains(child.id) {
                    Picker("Who chose the follow-up", selection: Binding(
                        get: { answers.childChose.contains(child.id) },
                        set: { answers.setChildChose($0, for: child.id) }
                    )) {
                        Text("You set it").tag(false)
                        Text("She chose").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(minHeight: 44)
                }
            } else {
                Text(outcome == .absent
                     ? "Absent: stays planned, first in line for it."
                     : "Not ready: stays planned, undated.")
                    .font(.scaled(.caption, mac: 12))
                    .foregroundStyle(.secondary)
            }
            ForEach(child.earlierPractice) { practice in
                earlierPracticeRow(practice)
            }
        }
        .padding(.vertical, 4)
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
