import SwiftUI

struct NextLessonRow: View {
    let snapshot: LessonAssignmentSnapshot
    let lesson: CDLesson?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "book")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.blue)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(lesson?.name ?? "Lesson")
                    .font(AppTheme.ScaledFont.titleSmall)
                if let area = lesson?.area, !area.isEmpty {
                    Text(area)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 8)
    }
}

/// Her next lesson by the one rule the roster's column reads
/// (`StudentUpNext`): "Up next: Fraction Circles", then "Math · today".
struct UpNextLessonRow: View {
    let next: StudentUpNext.NextLesson

    private var when: String? {
        guard let day = next.upNextDay ?? next.scheduledFor else { return nil }
        if AppCalendar.shared.isDateInToday(day) { return "today" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.forward.circle")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.blue)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text("Up next: \(next.lessonName)")
                    .font(AppTheme.ScaledFont.titleSmall)
                Text(([next.subject] + [when].compactMap(\.self)).filter { !$0.isEmpty }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct NextLessonsSection: View {
    let upNext: StudentUpNext.NextLesson?
    let snapshots: [LessonAssignmentSnapshot]
    let lessonsByID: [UUID: CDLesson]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Next Lessons")
                    .font(AppTheme.ScaledFont.header)
                Spacer()
                Text("\(snapshots.count)")
                    .font(AppTheme.ScaledFont.calloutSemibold)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            if let upNext {
                UpNextLessonRow(next: upNext)
            }

            if snapshots.isEmpty, upNext == nil {
                Text("No lessons scheduled yet.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            } else {
                VStack(spacing: 10) {
                    ForEach(snapshots, id: \.id) { sl in
                        NextLessonRow(snapshot: sl, lesson: lessonsByID[sl.lessonID])
                    }
                }
            }
        }
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct NextLessonsSectionPreview: View {
    var body: some View {
        Text("NextLessonsSection requires real data")
    }
}

#Preview {
    NextLessonsSectionPreview()
}
