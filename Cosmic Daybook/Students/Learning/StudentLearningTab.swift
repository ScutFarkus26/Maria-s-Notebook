// StudentLearningTab.swift
// The Learning tab of a child's page (students essentials 2026-12-03, item
// 17): This year / All 3 years, her strands and her recent lessons. A strand
// opens her lessons in it (`StudentTrackDetailView`, where a lesson is marked
// mastered or planned); a lesson opens its presentation; Year Plan opens her
// year plan, the only place its entries are added and moved.

import CoreData
import SwiftUI

struct StudentLearningTab: View {
    let student: CDStudent
    /// Her Up next pick from the line, read by the page (`StudentUpNext`);
    /// nil when the line has none for her (or for the Sample Class).
    let upNextLessonID: UUID?

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    @State private var model = StudentLearningModel()
    @State private var scope: LearningScope = .thisYear
    @State private var width: CGFloat = 0
    @State private var openStanding: SequenceStanding?
    @State private var openPresentation: CDLessonAssignment?
    @State private var showsPastLessons = false
    @State private var showsYearPlan = false

    /// Wide enough for the strands beside Recent lessons.
    static let wideWidth: CGFloat = 760

    private var schoolYear: SchoolYearStore { dependencies.schoolYearStore }

    /// What a load depends on besides the store.
    private struct LoadKey: Hashable {
        let studentID: UUID?
        let upNextLessonID: UUID?
        let startMonth: Int
        let startDay: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            if let summary = model.summary {
                ScrollView {
                    StudentLearningContent(
                        summary: summary,
                        scope: scope,
                        isWide: width >= Self.wideWidth,
                        onOpenStrand: open(strand:),
                        onOpenLesson: open(lesson:),
                        onShowAllPast: { showsPastLessons = true }
                    )
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: LoadKey(
            studentID: student.id, upNextLessonID: upNextLessonID,
            startMonth: schoolYear.startMonth, startDay: schoolYear.startDay
        )) {
            await reload()
        }
        // A lesson given, work closed or a mark made anywhere moves a square.
        .onPresentationDataChangeWhenVisible(
            of: ["Lesson", "LessonAssignment", "LessonPresentation", "WorkModel", "WorkCheckIn"],
            in: viewContext,
            catchUpOnAppear: false
        ) {
            Task { await reload() }
        }
        .sheet(item: $openStanding) { standing in
            StudentTrackDetailView(student: student, standing: standing)
                .studentDetailSheetSizing()
        }
        #if os(iOS)
        .sheet(item: $openPresentation) { assignment in
            PresentationDetailView(lessonAssignment: assignment) {
                openPresentation = nil
            }
            .studentDetailSheetSizing()
        }
        #endif
        .sheet(isPresented: $showsPastLessons) {
            StudentPastLessonsSheet(lessons: model.summary?.given ?? [])
                .studentDetailSheetSizing()
        }
        .sheet(isPresented: $showsYearPlan) {
            yearPlanSheet
        }
    }

    // MARK: - Controls

    private var controls: some View {
        StudentLearningControls(scope: $scope) { showsYearPlan = true }
    }

    private var yearPlanSheet: some View {
        NavigationStack {
            StudentYearPlanTab(student: student)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .navigationTitle("Year Plan")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showsYearPlan = false }
                    }
                }
        }
        .studentDetailSheetSizing()
    }

    // MARK: - Actions

    private func reload() async {
        guard let studentID = student.id else { return }
        await model.load(
            studentID: studentID, upNextLessonID: upNextLessonID, from: viewContext,
            startMonth: schoolYear.startMonth, startDay: schoolYear.startDay
        )
    }

    /// Her lessons in the strand, read fresh from the store.
    private func open(strand: LearningStrand) {
        guard let studentID = student.id?.uuidString else { return }
        openStanding = SequenceStandingLoader.standing(
            forStudentID: studentID, area: strand.area, sequence: strand.sequence, in: viewContext
        )
    }

    private func open(lesson: LearningGivenLesson) {
        #if os(macOS)
        openWindow(id: "PresentationDetailWindow", value: lesson.id)
        #else
        openPresentation = StudentPastLessonsSheet.presentation(lesson.id, in: viewContext)
        #endif
    }
}

/// The row above the tab: Year Plan on the left, This year / All 3 years on
/// the right.
struct StudentLearningControls: View {
    @Binding var scope: LearningScope
    let onOpenYearPlan: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpenYearPlan) {
                Label("Year Plan", systemImage: "calendar")
            }
            .help("Her year plan: add a sequence, or move its lessons")
            Spacer(minLength: 0)
            Picker("Show", selection: $scope) {
                ForEach(LearningScope.allCases) { scope in
                    Text(scope.label).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 240)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
    }
}
