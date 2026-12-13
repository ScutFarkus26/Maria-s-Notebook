// WorkGettingReadyList.swift
// The Work page's "Getting ready" list (plan "Giving a lesson", step 6):
// one child's open practice and follow-up under the lesson each leads to,
// soonest first, each lesson with its due day and On track or Behind, and
// Done on each piece of work. The grouping is `WorkGettingReady`; it is
// worked out when the child or her work changes, not on every redraw.

import CoreData
import SwiftUI

struct WorkGettingReadyList: View {
    let items: [ChildrenWorkBoard.Item]
    let childID: UUID
    let lessons: [CDLesson]
    let onOpen: (CDWorkModel) -> Void
    let onDone: (CDWorkModel) -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var groups: [WorkGettingReady.Group] = []

    private var key: [String] { [childID.uuidString] + items.map(\.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if groups.isEmpty {
                Text("No practice or follow-up open.").foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                section(group)
            }
        }
        .task(id: key) {
            groups = WorkGettingReady.groups(items, childID: childID, lessons: lessons, context: viewContext)
        }
    }

    private func section(_ group: WorkGettingReady.Group) -> some View {
        let behind = group.isBehind(today: Date())
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(group.lessonName).font(.scaled(.headline, mac: 15))
                Spacer(minLength: 8)
                if group.due != nil {
                    Text(behind ? "Behind" : "On track")
                        .font(.scaled(.caption, mac: 12, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(behind ? Color.orange : Color.green)
                        .background(Capsule().fill((behind ? Color.orange : Color.green).opacity(0.14)))
                }
            }
            Text(dueLine(group))
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.secondary)
            ForEach(group.items) { item in
                row(item)
            }
        }
    }

    private func dueLine(_ group: WorkGettingReady.Group) -> String {
        guard let day = group.day, let due = group.due else {
            return group.lessonName == WorkGettingReady.noLesson ? "No lesson after it yet." : "Not on a day yet."
        }
        return "Lesson \(LessonWhatsNext.dayLine(day)) · due \(LessonWhatsNext.dayLine(due))"
    }

    private func row(_ item: ChildrenWorkBoard.Item) -> some View {
        HStack(spacing: 10) {
            Button { onOpen(item.work) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.work.title).font(.scaled(.body, mac: 14)).foregroundStyle(.primary)
                    Text(item.work.isNeededFirst ? "\(kind(item)) · needed first" : kind(item))
                        .font(.scaled(.caption, mac: 12))
                        .foregroundStyle(item.work.isNeededFirst ? Color.orange : Color.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if item.isHersAlone {
                Button("Done") { onDone(item.work) }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func kind(_ item: ChildrenWorkBoard.Item) -> String {
        item.work.kind == .followUpAssignment ? "Follow-up" : "Practice"
    }
}
