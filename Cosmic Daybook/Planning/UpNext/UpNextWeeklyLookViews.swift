//
//  UpNextWeeklyLookViews.swift
//  Cosmic Daybook
//
//  The weekly look's pieces in the week grid (`UpNextWeeklyLook`): a Days
//  since cell, and the two practice lists under the grid.
//

import CoreData
import SwiftUI

/// "3" school days since her last lesson in the subject; orange from a
/// week, red from two.
struct UpNextDaysSinceCell: View {
    let days: Int?
    /// How many school days back the line can see.
    let window: Int

    var body: some View {
        Text(text)
            .font(.scaled(.caption2, mac: 12, weight: .semibold))
            .monospacedDigit()
            .padding(.vertical, 6)
            .frame(minWidth: 104)
            .foregroundStyle(tint)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var text: String {
        guard let days else { return "Over \(window) days" }
        return days == 0 ? "Today" : (days == 1 ? "1 day" : "\(days) days")
    }

    private var tint: Color {
        switch days {
        case .none: .red
        case .some(let days) where days >= 10: .red
        case .some(let days) where days >= 5: .orange
        default: .green
        }
    }
}

/// "Practice older than 3 weeks" and "Mastered?", each row answered in one tap.
struct UpNextWeeklyPracticeLists: View {
    let lists: UpNextWeeklyLook.PracticeLists
    let onAnswer: (UpNextWeeklyLook.Practice, PracticeAnswer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !lists.old.isEmpty {
                section("Practice older than 3 weeks") {
                    ForEach(lists.old) { item in
                        row(item.line, item: item, answers: PracticeAnswer.allCases.map { ($0.title, $0) })
                    }
                }
            }
            if !lists.masteredQuestions.isEmpty {
                section("Mastered?") {
                    ForEach(lists.masteredQuestions) { item in
                        row(item.masteredLine, item: item, answers: [("Not yet", .stillGoing), ("Mastered", .mastered)])
                    }
                }
            }
            if lists.old.isEmpty && lists.masteredQuestions.isEmpty {
                Text("No practice waiting on you this week.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }

    private func row(
        _ text: String, item: UpNextWeeklyLook.Practice, answers: [(String, PracticeAnswer)]
    ) -> some View {
        HStack(spacing: 8) {
            Text(text).font(.callout)
            Spacer(minLength: 8)
            ForEach(answers, id: \.0) { title, answer in
                Button(title) { onAnswer(item, answer) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 44)
                    .accessibilityLabel("\(text): \(title)")
            }
        }
    }
}
