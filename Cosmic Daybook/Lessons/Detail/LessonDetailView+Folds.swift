import SwiftUI
import CoreData

// MARK: - Folded Sections

// Below the pages, everything else is folded (plan "Library essentials",
// Step 5): materials, notes and follow-up work, who has had it, history and
// files. The rows that repeated the title (Name, Area, Sequence, Source) are
// gone; the path line above says where the lesson is filed.

extension LessonDetailView {
    @ViewBuilder
    var folds: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
            if !lesson.materialsItems.isEmpty {
                LessonFold("Materials") { bulletList(lesson.materialsItems) }
            }
            LessonFold("Notes and follow-up work") { notesAndFollowUp }
            if let standing, !lesson.isTeacherNote {
                LessonFold("Who has had it · \(standing.had.count)") { hadList(standing.had) }
            }
            if !lesson.isTeacherNote {
                LessonFold("History") {
                    LessonJourneyTimeline(lesson: lesson, viewContext: viewContext)
                        .frame(height: 350)
                }
            }
            // The Jewish school add-on's lesson links (Settings › Add-ons).
            if judaicAddOn.lessonLinks, !lesson.isTeacherNote {
                LessonFold("Through a Jewish lens") { LessonJewishLensSection(lesson: lesson, onOpen: onOpen) }
            }
            LessonFold("Files") {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
                    LessonAlbumLinkSection(lesson: lesson)
                    LessonAttachmentsSection(lesson: lesson)
                }
            }
        }
    }

    // MARK: - Notes and follow-up work

    @ViewBuilder
    private var notesAndFollowUp: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
            if !detailsLine.isEmpty {
                Text(detailsLine)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
            if !lesson.purpose.trimmed().isEmpty {
                labeled("Purpose") { Text(lesson.purpose) }
            }
            labeled("Presentation notes") {
                Text(lesson.writeUp.trimmed().isEmpty ? "No notes yet." : lesson.writeUp)
                    .foregroundStyle(lesson.writeUp.trimmed().isEmpty ? .secondary : .primary)
            }
            if !lesson.teacherNotes.trimmed().isEmpty {
                labeled("Teacher notes") { Text(lesson.teacherNotes) }
            }
            if !lesson.isTeacherNote {
                followUpWork
            }
            relationships
        }
    }

    /// Section, kind, format, age and Great Lesson in one line.
    private var detailsLine: String {
        var parts: [String] = []
        if !lesson.section.trimmed().isEmpty { parts.append("Section: \(lesson.section)") }
        if lesson.source == .personal { parts.append(lesson.personalKind?.label ?? "Personal") }
        if lesson.isStory { parts.append("Story") }
        if !lesson.ageRange.isEmpty { parts.append("Ages \(lesson.ageRange)") }
        if let greatLesson = lesson.greatLesson { parts.append(greatLesson.shortName) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var followUpWork: some View {
        let textItems = lesson.suggestedFollowUpWorkItems
        let sampleWorks = lesson.orderedSampleWorks
        labeled("Suggested follow-up work") {
            if textItems.isEmpty && sampleWorks.isEmpty {
                Text("No suggestions yet.").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
                    bulletList(textItems)
                    ForEach(sampleWorks) { SampleWorkRow(sampleWork: $0) }
                }
            }
        }
    }

    @ViewBuilder
    private var relationships: some View {
        if !lesson.prerequisiteLessonUUIDs.isEmpty {
            LessonRelationshipsSection(
                title: "Prerequisites", icon: "arrow.backward.circle",
                lessonIDs: lesson.prerequisiteLessonUUIDs, viewContext: viewContext
            )
        }
        if !lesson.relatedLessonUUIDs.isEmpty {
            LessonRelationshipsSection(
                title: "Related Lessons", icon: "link",
                lessonIDs: lesson.relatedLessonUUIDs, viewContext: viewContext
            )
        }
        if let parentID = lesson.parentStoryUUID {
            LessonRelationshipsSection(
                title: "Parent Story", icon: "arrow.up.circle", lessonIDs: [parentID], viewContext: viewContext
            )
        }
        if lesson.isStory, let lessonID = lesson.id {
            let children = repository.fetchChildStories(parentID: lessonID)
            if !children.isEmpty {
                LessonRelationshipsSection(
                    title: "Story Branches", icon: "arrow.triangle.branch",
                    lessonIDs: children.compactMap(\.id), viewContext: viewContext
                )
            }
        }
    }

    // MARK: - Who has had it

    private func hadList(_ had: [LibraryModel.HadChild]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if had.isEmpty {
                Text("No child has had it yet.").foregroundStyle(.secondary)
            }
            ForEach(had) { child in
                HStack {
                    Text(child.name)
                    Spacer()
                    Text(child.lastDay.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "No date")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Pieces

    private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.verySmall) {
            Text(title)
                .font(AppTheme.ScaledFont.calloutSemibold)
                .foregroundStyle(.secondary)
            content()
                .font(AppTheme.ScaledFont.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bulletList(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xsmall) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: AppTheme.Spacing.small) {
                    Text("\u{2022}")
                    Text(item).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// One folded section below the pages.
struct LessonFold<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var isExpanded = false

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            content()
                .padding(.top, AppTheme.Spacing.small)
        } label: {
            Text(title).font(AppTheme.ScaledFont.bodySemibold)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12)))
    }
}
