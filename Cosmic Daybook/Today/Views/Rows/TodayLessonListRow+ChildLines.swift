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

    /// "Bead Frame practice: Still going · Done · Mastered", one tap each.
    func practiceButtons(
        _ practice: UpNextEarlierPractice, onPractice: @escaping (UpNextEarlierPractice, PracticeAnswer) -> Void
    ) -> some View {
        FlowLayout(spacing: 6) {
            Text(practice.title)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
            ForEach(PracticeAnswer.allCases) { answer in
                Button(answer.title) { onPractice(practice, answer) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: Self.tapSide)
                    .accessibilityLabel("\(practice.title): \(answer.title)")
            }
        }
        .padding(.leading, 12)
    }
}
