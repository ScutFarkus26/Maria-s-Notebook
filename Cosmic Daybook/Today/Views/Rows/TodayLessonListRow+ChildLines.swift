// TodayLessonListRow+ChildLines.swift
// The open lesson row's lines under its title: one per child, with what to
// check first (or that she's absent), and Still going / Done / Mastered on
// each piece of earlier practice (plan "Lessons essentials", step 3).

import SwiftUI

extension LessonListRow {

    /// One line per child: her name, and what to check first or that she's absent.
    var childLines: some View {
        let anyToCheck = hasSomethingToCheck
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(children) { child in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(child.name)
                        .font(AppTheme.ScaledFont.captionSemibold)
                        .strikethrough(child.isAbsent)
                        .foregroundStyle(child.isAbsent ? .tertiary : .primary)
                    if child.isAbsent {
                        Text(isPresented ? "absent" : "absent, stays planned")
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.tertiary)
                    } else if let check = checkFirst[child.id] {
                        Label(check, systemImage: WorkToShowFirst.glyph)
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.orange)
                    } else if anyToCheck {
                        Text("Nothing to check")
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                if !child.isAbsent, !isPresented, let onPractice {
                    ForEach(earlierPractice[child.id] ?? []) { practice in
                        practiceButtons(practice, onPractice: onPractice)
                    }
                }
            }
        }
    }

    /// "Bead Frame practice: Done · Keep practicing · Set aside · Mastered",
    /// one tap each. The one tapped today is filled, with a check. Done, Set
    /// aside and Mastered close the practice, so once one of those is chosen
    /// the others can't be tapped here.
    func practiceButtons(
        _ practice: UpNextEarlierPractice, onPractice: @escaping (UpNextEarlierPractice, PracticeAnswer) -> Void
    ) -> some View {
        let chosen = practiceChosen[practice.id]
        let closed = chosen.map { $0 != .stillGoing } ?? false
        return VStack(alignment: .leading, spacing: 4) {
            Text(practice.title)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .strikethrough(closed)
            // One row of answers when they fit; otherwise an even 2x2 grid.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(PracticeAnswer.allCases) { answer in
                        practiceButton(
                            practice, answer, isChosen: chosen == answer, isLocked: closed, onPractice: onPractice
                        )
                    }
                }
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(Self.practiceAnswerRows, id: \.self) { row in
                        GridRow {
                            ForEach(row) { answer in
                                practiceButton(
                                    practice, answer, isChosen: chosen == answer, isLocked: closed,
                                    fillsCell: true, onPractice: onPractice
                                )
                            }
                        }
                    }
                }
            }
        }
        .padding(.leading, 12)
    }

    /// The practice answers two to a row, for the grid fallback.
    static var practiceAnswerRows: [[PracticeAnswer]] {
        let answers = PracticeAnswer.allCases
        return stride(from: 0, to: answers.count, by: 2).map {
            Array(answers[$0..<min($0 + 2, answers.count)])
        }
    }

    @ViewBuilder
    private func practiceButton(
        _ practice: UpNextEarlierPractice, _ answer: PracticeAnswer, isChosen: Bool, isLocked: Bool,
        fillsCell: Bool = false, onPractice: @escaping (UpNextEarlierPractice, PracticeAnswer) -> Void
    ) -> some View {
        let button = Button { onPractice(practice, answer) } label: {
            Group {
                if isChosen {
                    Label(answer.title, systemImage: "checkmark")
                        .fontWeight(.semibold)
                } else {
                    Text(answer.title)
                }
            }
            .frame(maxWidth: fillsCell ? .infinity : nil)
        }
        .controlSize(.small)
        .frame(minHeight: Self.tapSide)
        .accessibilityLabel("\(practice.title): \(answer.title)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        if isChosen {
            button.buttonStyle(.borderedProminent)
                .help("Chosen")
        } else {
            button.buttonStyle(.bordered)
                .disabled(isLocked)
                .opacity(isLocked ? 0.45 : 1)
        }
    }
}
