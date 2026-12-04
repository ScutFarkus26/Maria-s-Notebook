// ThisWeekSheet.swift
// The This week sheet (plan "Jewish school add-on", step 5; mockup board 4):
// the parsha in English and Hebrew, its passage and topics, Danny's lessons
// that connect with Plan and Pages, what comes up, Hebrew birthdays, and
// ‹ › to step through the weeks. The Parsha year map opens from here.
// It replaces the This Week's Parsha screen.

import CoreData
import SwiftUI

struct ThisWeekSheet: View {
    /// The week it opens on (any day of it); nil is this week.
    var startingDate: Date?
    /// Whether it opens straight on the year map (the retired Parsha Calendar row).
    var opensYearMap = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.judaicAddOn) private var addOn

    @State private var week = JewishWeek(containing: Date())
    @State private var model: ThisWeekModel?
    @State private var kodesh: KodeshWeek?
    @State private var path = NavigationPath()
    @State private var lessonToPlan: CDLesson?
    @State private var didStart = false

    private var isThisWeek: Bool { week.contains(Date()) }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let model {
                    ThisWeekSheetSections(
                        model: model, includesBirthdays: addOn.hebrewBirthdays, kodesh: kodesh,
                        onPages: { path.append(LessonPage(lesson: $0)) },
                        onPlan: { lessonToPlan = $0 },
                        onYearMap: { path.append(YearMapPage()) }
                    )
                } else {
                    ProgressView()
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .navigationTitle("This week")
            .navigationSubtitle(subtitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbar }
            .navigationDestination(for: LessonPage.self) { page in
                LessonDetailView(lesson: page.lesson)
            }
            .navigationDestination(for: YearMapPage.self) { _ in
                ParshaYearMapView(onOpen: { path.append(LessonPage(lesson: $0)) })
            }
        }
        .sheet(item: $lessonToPlan) { lesson in
            SchedulePresentationSheet(
                lesson: lesson,
                onPlan: { studentIDs, purpose in plan(lesson, for: studentIDs, purpose: purpose) },
                onCancel: { lessonToPlan = nil }
            )
        }
        .task(id: week) { reload() }
        .onAppear {
            guard !didStart else { return }
            didStart = true
            if let startingDate { week = JewishWeek(containing: startingDate) }
            if opensYearMap { path.append(YearMapPage()) }
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 640, minHeight: 620, idealHeight: 760)
        #endif
    }

    private var subtitle: String {
        [week.dateRange, week.hebrewRange].compactMap { $0 }.joined(separator: " · ")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Previous week", systemImage: "chevron.left") { week = week.stepped(by: -1) }
            if !isThisWeek {
                Button("This week") { week = JewishWeek(containing: Date()) }
            }
            Button("Next week", systemImage: "chevron.right") { week = week.stepped(by: 1) }
        }
    }

    private func reload() {
        model = ThisWeekModel.load(week: week, includesBirthdays: addOn.hebrewBirthdays, in: viewContext)
        kodesh = addOn.kodesh
            ? KodeshWeek.load(week: week, picked: JudaicAddOnSettings.shared.kodeshLaneID, in: viewContext)
            : nil
    }

    /// Plan: the normal planning path, an Inbox plan for the children chosen
    /// (or the plan they're already on), so Up next still decides whose turn
    /// it is and no child jumps the line.
    private func plan(_ lesson: CDLesson, for studentIDs: Set<UUID>, purpose: RepeatPurpose?) {
        defer { lessonToPlan = nil }
        guard let result = PresentationPlanner.planOrReuse(
            lesson: lesson, studentIDs: studentIDs, purpose: purpose, in: viewContext
        ) else { return }
        guard result.isNew else {
            ToastService.shared.show(
                PresentationPlanner.alreadyPlannedMessage(purpose: purpose), type: .info, duration: 4
            )
            return
        }
        saveCoordinator.save(viewContext, reason: "Plan a lesson from This week")
        reload()
    }

    /// The lesson page, pushed inside the sheet.
    struct LessonPage: Hashable {
        let lesson: CDLesson
    }

    /// The Parsha year map, pushed inside the sheet.
    struct YearMapPage: Hashable {}
}

/// The sheet's sections, drawn from the model; plain views so a picture can draw them.
struct ThisWeekSheetSections: View {
    let model: ThisWeekModel
    var includesBirthdays = true
    /// The Kodesh teacher's week, with the add-on's Kodesh part on.
    var kodesh: KodeshWeek?
    var onPages: ((CDLesson) -> Void)?
    var onPlan: ((CDLesson) -> Void)?
    var onYearMap: (() -> Void)?

    var body: some View {
        Section("Parsha") { parsha }
        Section {
            if model.linked.isEmpty {
                Text("None of your lessons are linked to this week yet. Link one from its page, under "
                    + "Through a Jewish lens, or ask Claude to suggest some from your albums.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.linked) { linked in
                ThisWeekLinkedRow(linked: linked, onPages: onPages, onPlan: onPlan)
            }
            if let onYearMap {
                Button("Parsha year map", systemImage: "tablecells", action: onYearMap)
            }
        } header: {
            Text("Your lessons that connect")
        } footer: {
            Text("Plan files a plan for the children you choose, as planning always does. Up next still "
                + "decides whose turn it is; a link never jumps the line.")
        }
        if let kodesh, !kodesh.days.isEmpty {
            KodeshWeekSection(kodesh: kodesh)
        }
        if !model.coming.isEmpty {
            Section("Coming up") {
                ForEach(model.coming) { item in
                    LabeledContent(item.when) { Text(item.what) }
                }
            }
        }
        if includesBirthdays, !model.birthdays.isEmpty {
            Section("Hebrew birthdays") {
                ForEach(model.birthdays) { birthday in
                    LabeledContent(birthday.day.formatted(.dateTime.weekday(.wide))) {
                        Text("\(birthday.name) · \(birthday.hebrewDay)"
                            + (birthday.bornAfterSunset ? " (born after sunset)" : ""))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var parsha: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.week.title).font(AppTheme.ScaledFont.titleMedium)
                if let key = model.week.parshaKey, let hebrew = HebrewParshaService.hebrewName(forKey: key) {
                    Text(hebrew).font(AppTheme.ScaledFont.titleMedium).foregroundStyle(.secondary)
                }
            }
            if let metadata = model.metadata {
                Text(metadata.passageRange + shabbatNote)
                    .font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                ForEach(metadata.topics, id: \.self) { topic in
                    Label(topic, systemImage: "circle.fill")
                        .labelStyle(TopicBulletStyle())
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var shabbatNote: String {
        if let special = SpecialShabbatService.specialShabbat(forShabbat: model.week.shabbat) {
            return " · read on \(special.displayName)"
        }
        let shabbat = model.week.shabbat
        if let chag = model.week.chagim.first(where: { $0.start <= shabbat && $0.end >= shabbat }) {
            return " · read on Shabbat \(chag.chag.name)"
        }
        return ""
    }
}

/// A small dot before each topic, as the old parsha screen had.
private struct TopicBulletStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: 5)).foregroundStyle(.secondary)
            configuration.title
        }
    }
}

/// One linked lesson: its name, what it is about that week, where it stands,
/// and Plan or Pages.
struct ThisWeekLinkedRow: View {
    let linked: ThisWeekModel.Linked
    var onPages: ((CDLesson) -> Void)?
    var onPlan: ((CDLesson) -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.small) {
            VStack(alignment: .leading, spacing: 2) {
                Text(linked.lesson.name)
                Text(linked.detail)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if case .notPlanned = linked.standing, let onPlan {
                Button("Plan") { onPlan(linked.lesson) }.buttonStyle(.borderedProminent)
            } else if let onPages {
                Button("Pages") { onPages(linked.lesson) }.buttonStyle(.bordered)
            }
        }
    }
}
