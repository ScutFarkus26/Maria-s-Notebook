import CoreData
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of the redesigned roster, drawn from the real cells with
/// `ImageRenderer` on the simulator. The Mac `Table` can't be drawn that way
/// (and doesn't build for iOS), so the Mac picture lays the same cells out in
/// the table's columns. With `ROSTER_PICTURES` set (pass
/// `TEST_RUNNER_ROSTER_PICTURES=<folder>` to the run) each is saved there.
@Suite("Students roster pictures")
@MainActor
struct StudentsRosterPictureTests {

    private var folder: URL? {
        let environment = ProcessInfo.processInfo.environment
        return (environment["ROSTER_PICTURES"] ?? environment["TEST_RUNNER_ROSTER_PICTURES"])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private struct Child {
        let student: CDStudent
        let signals: StudentSignals
    }

    /// One seeded child: her name, level, birth year and signals.
    private struct Row {
        let first: String, last: String, level: CDStudent.Level, born: Int, signals: StudentSignals

        init(_ first: String, _ last: String, _ level: CDStudent.Level, _ born: Int, _ signals: StudentSignals) {
            self.first = first
            self.last = last
            self.level = level
            self.born = born
            self.signals = signals
        }
    }

    private static let columns: [(title: String, width: CGFloat)] = [
        ("Child", 230), ("Today", 90), ("Last lesson", 180), ("Up next", 180), ("Observed", 130), ("Work", 70)
    ]

    /// `context` must outlive the drawing: its objects lose their values once it goes.
    private func seed(in context: NSManagedObjectContext, now: Date) -> [Child] {
        let calendar = AppCalendar.shared
        func birthday(_ year: Int) -> Date? { calendar.date(from: DateComponents(year: year, month: 3, day: 2)) }
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? now }
        func ahead(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: now) ?? now }
        func next(_ name: String, _ subject: String, _ day: Date?) -> StudentUpNext.NextLesson {
            StudentUpNext.NextLesson(
                studentID: UUID(), lessonID: UUID(), lessonName: name, subject: subject,
                scheduledFor: nil, upNextDay: day
            )
        }
        func lesson(_ name: String, _ area: String, _ days: Int) -> StudentSignals.LastLesson {
            StudentSignals.LastLesson(name: name, area: area, date: ago(days == 0 ? 0 : days + 2), schoolDays: days)
        }
        let arrived = calendar.date(bySettingHour: 9, minute: 20, second: 0, of: now)
        let rows: [Row] = [
            Row("Maya", "Stern", .upper, 2016, StudentSignals(
                presence: .here, lastLesson: lesson("Clauses", "Language", 7), lastObserved: ago(6),
                nextLesson: next("Bead chains", "Math", ahead(6)), openWorkCount: 2
            )),
            Row("Noa", "Levi", .upper, 2015, StudentSignals(
                presence: .late(arrived: arrived), lastLesson: lesson("Long division", "Math", 0),
                lastObserved: ago(2), nextLesson: next("Biomes", "Geography", now), openWorkCount: 1
            )),
            Row("Talia", "Cohen", .upper, 2017, StudentSignals(
                presence: .absent, lastLesson: lesson("Timeline of life", "History", 2), lastObserved: ago(25),
                nextLesson: next("Parts of the flower", "Biology", ahead(1))
            )),
            Row("Eliana", "Rosen", .adolescent, 2013, StudentSignals(
                presence: .here, lastLesson: nil, lastObserved: nil, nextLesson: nil, openWorkCount: 0
            )),
            Row("Shira", "Katz", .adolescent, 2012, StudentSignals(
                presence: .unmarked, lastLesson: lesson("Ratios", "Math", 3), lastObserved: ago(1),
                nextLesson: next("Persuasive essay", "Language", ahead(10)), openWorkCount: 3
            ))
        ]
        return rows.map { row in
            let student = CoreDataTestHelpers.seedStudent(
                in: context, firstName: row.first, lastName: row.last, level: row.level
            )
            student.birthday = birthday(row.born)
            return Child(student: student, signals: row.signals)
        }
    }

    // MARK: - The Mac table, as cells in its columns

    private func macRoster(_ children: [Child], now: Date) -> some View {
        let counts = RosterCounts(
            inClass: 24, hereToday: 21, upper: 18, adolescent: 6, attendanceTaken: true, isSchoolDay: true
        )
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Students").font(AppTheme.ScaledFont.titleLarge)
                Text(RosterSignalText.subtitle(counts)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            levelSegments(counts)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            Divider()
            HStack(spacing: 0) {
                ForEach(Self.columns, id: \.title) { column in
                    Text(column.title)
                        .font(AppTheme.ScaledFont.captionSemibold)
                        .foregroundStyle(.secondary)
                        .frame(width: column.width, alignment: .leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            Divider()
            ForEach(Array(children.enumerated()), id: \.offset) { index, child in
                macRow(child, now: now)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(index.isMultiple(of: 2) ? Color.clear : Color.secondary.opacity(0.06))
            }
            Divider()
            RosterFooter(formerCount: 16, hint: "Click a child to open.", onShowFormer: {})
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
    }

    private func macRow(_ child: Child, now: Date) -> some View {
        let calendar = AppCalendar.shared
        return HStack(spacing: 0) {
            RosterChildCell(student: child.student)
                .frame(width: Self.columns[0].width, alignment: .leading)
            RosterTodayCell(presence: child.signals.presence)
                .frame(width: Self.columns[1].width, alignment: .leading)
            RosterLessonCell.lastLesson(child.signals, now: now, calendar: calendar)
                .frame(width: Self.columns[2].width, alignment: .leading)
            RosterLessonCell.upNext(child.signals, now: now, calendar: calendar)
                .frame(width: Self.columns[3].width, alignment: .leading)
            RosterObservedCell(
                lastObserved: child.signals.lastObserved,
                overdue: child.signals.isObservationOverdue(now: now, calendar: calendar),
                now: now, calendar: calendar
            )
            .frame(width: Self.columns[4].width, alignment: .leading)
            RosterWorkCell(openCount: child.signals.openWorkCount)
                .frame(width: Self.columns[5].width, alignment: .leading)
        }
    }

    /// The segmented control's look, drawn by hand: a UIKit-backed `Picker`
    /// doesn't draw in `ImageRenderer`.
    private func levelSegments(_ counts: RosterCounts) -> some View {
        HStack(spacing: 2) {
            ForEach(StudentsFilter.allCases, id: \.self) { filter in
                Text("\(filter.title) \(counts.count(for: filter))")
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(
                        filter == .all ? Color.primary.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
            }
        }
        .padding(2)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - The compact rows

    private func compactRows(_ children: [Child], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                StudentListRow(student: child.student, sortOrder: .alphabetical, signals: child.signals, now: now)
                    .padding(.vertical, 4)
                Divider()
            }
            RosterFooter(formerCount: 16, onShowFormer: {})
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
        }
        .padding(.horizontal, 8)
    }

    @Test("The roster draws: the Mac columns and the compact rows, light and dark")
    func rosterDraws() throws {
        let now = Date()
        let context = try CoreDataTestHelpers.makeContext()
        let children = seed(in: context, now: now)
        let width = Self.columns.reduce(28) { $0 + $1.width }
        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .light ? "light" : "dark"
            let mac = try #require(LessonTimePictures.png(
                macRoster(children, now: now), scheme: scheme, width: width,
                background: scheme == .light ? .white : Color(white: 0.12)
            ))
            let phone = try #require(LessonTimePictures.png(
                compactRows(children, now: now), scheme: scheme, width: 402,
                background: scheme == .light ? .white : .black
            ))
            if let folder {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try mac.write(to: folder.appendingPathComponent("Roster - Mac columns - \(name).png"))
                try phone.write(to: folder.appendingPathComponent("Roster - iPhone rows - \(name).png"))
            }
            #expect(!mac.isEmpty)
            #expect(!phone.isEmpty)
        }
    }
}
