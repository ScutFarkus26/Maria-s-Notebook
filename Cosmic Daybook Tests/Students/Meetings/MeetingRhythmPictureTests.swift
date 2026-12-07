import CoreData
import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of the meeting rhythm (plan "Meeting rhythm and work chart"):
/// the roster's Met column and row line, the rhythm choices with her
/// standing, and Today's "Due for a meeting" line, drawn from the real views
/// with `ImageRenderer`, light and dark. With `RHYTHM_PICTURES` set (pass
/// `TEST_RUNNER_RHYTHM_PICTURES=<folder>`) each is saved there.
@Suite("Meeting rhythm pictures")
@MainActor
struct MeetingRhythmPictureTests {

    private var folder: URL? {
        let environment = ProcessInfo.processInfo.environment
        return (environment["RHYTHM_PICTURES"] ?? environment["TEST_RUNNER_RHYTHM_PICTURES"])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private let now = Date()

    private func status(_ since: Int?, choice: MeetingRhythmChoice = .standard, isNew: Bool = false)
        -> MeetingRhythmStatus {
        MeetingRhythm.status(
            lastHeld: since.map { AppCalendar.addingDays(-$0 - 2, to: now) }, schoolDaysSince: since,
            choice: choice, isNew: isNew, epoch: nil
        )
    }

    private struct Child {
        let student: CDStudent
        let signals: StudentSignals
    }

    private func seed(in context: NSManagedObjectContext) -> [Child] {
        func lesson(_ name: String, _ area: String, _ days: Int) -> StudentSignals.LastLesson {
            StudentSignals.LastLesson(
                name: name, area: area, date: AppCalendar.addingDays(-days, to: now), schoolDays: days
            )
        }
        let rows: [(name: String, signals: StudentSignals)] = [
            ("Maya Stern", StudentSignals(
                presence: .here, lastLesson: lesson("Clauses", "Language", 2), lastObserved: now,
                meeting: status(4)
            )),
            ("Noa Levi", StudentSignals(
                presence: .here, lastLesson: lesson("Ratios", "Math", 1), lastObserved: now,
                meeting: status(13)
            )),
            ("Talia Cohen", StudentSignals(
                presence: .here, lastLesson: lesson("Timeline of Life", "History", 3), lastObserved: now,
                meeting: status(nil)
            )),
            ("Eliana Rosen", StudentSignals(
                presence: .here, lastLesson: lesson("Bead frame", "Math", 2), lastObserved: now,
                meeting: status(6, choice: .weeks(1))
            )),
            ("Shira Katz", StudentSignals(
                presence: .here, lastLesson: lesson("Leaf parts", "Biology", 1), lastObserved: now,
                meeting: status(nil, choice: .off)
            ))
        ]
        return rows.map { row in
            let parts = row.name.split(separator: " ").map(String.init)
            return Child(
                student: CoreDataTestHelpers.seedStudent(
                    in: context, firstName: parts[0], lastName: parts[1], level: .upper
                ),
                signals: row.signals
            )
        }
    }

    // MARK: - Views

    /// The Mac table's Child and Met columns, as the table lays them out.
    private func metColumn(_ children: [Child]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Child").frame(width: 220, alignment: .leading)
                Text("Met").frame(width: 200, alignment: .leading)
            }
            .font(AppTheme.ScaledFont.captionSemibold)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            Divider()
            ForEach(Array(children.enumerated()), id: \.offset) { index, child in
                HStack(spacing: 0) {
                    RosterChildCell(student: child.student).frame(width: 220, alignment: .leading)
                    RosterMetCell(status: child.signals.meeting).frame(width: 200, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(index.isMultiple(of: 2) ? Color.clear : Color.secondary.opacity(0.06))
            }
        }
    }

    private func compactRows(_ children: [Child]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                StudentListRow(student: child.student, sortOrder: .alphabetical, signals: child.signals, now: now)
                    .padding(.vertical, 4)
                Divider()
            }
        }
        .padding(.horizontal, 8)
    }

    /// The picker's menu, drawn by hand (a `Picker` doesn't draw in
    /// `ImageRenderer`), with her standing under it as the Meetings page shows it.
    private func rhythmChoices(selected: MeetingRhythmChoice, standing: MeetingRhythmStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Meet Noa").font(.headline)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(MeetingRhythmChoice.allCases) { choice in
                    HStack {
                        Image(systemName: "checkmark")
                            .opacity(choice == selected ? 1 : 0)
                            .frame(width: 20)
                        Text(choice == .standard ? MeetingRhythm.defaultTitle(isNew: false) : choice.title)
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    if choice != .off { Divider().padding(.leading, 30) }
                }
            }
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            MeetingRhythmStatusLine(status: standing)
        }
        .padding(16)
    }

    private func dueLine() -> some View {
        TodayMeetingsDueLine(children: [
            TodayMeetingsDue.Child(id: UUID(), name: "Talia C", detail: "Not met yet this year"),
            TodayMeetingsDue.Child(id: UUID(), name: "Noa L", detail: "13 school days ago · every 2 weeks"),
            TodayMeetingsDue.Child(id: UUID(), name: "Eliana R", detail: "6 school days ago · every week")
        ]) { _ in }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
    }

    @Test("The roster's Met column and rows, the rhythm choices, and Today's due line draw, light and dark")
    func picturesDraw() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let children = seed(in: context)
        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .light ? "light" : "dark"
            let background: Color = scheme == .light ? .white : .black
            let pictures: [(String, Data?)] = [
                ("Meeting rhythm - roster Met column", LessonTimePictures.png(
                    metColumn(children), scheme: scheme, width: 450, background: background
                )),
                ("Meeting rhythm - iPhone roster rows", LessonTimePictures.png(
                    compactRows(children), scheme: scheme, width: 402, background: background
                )),
                ("Meeting rhythm - picker", LessonTimePictures.png(
                    rhythmChoices(selected: .standard, standing: status(13)),
                    scheme: scheme, width: 380, background: background
                )),
                ("Meeting rhythm - Today due line", LessonTimePictures.png(
                    dueLine(), scheme: scheme, width: 402, background: background
                ))
            ]
            for (title, png) in pictures {
                let data = try #require(png, "\(title) didn't draw")
                #expect(!data.isEmpty)
                if let folder {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try data.write(to: folder.appendingPathComponent("\(title) - \(name).png"))
                }
            }
        }
    }
}
