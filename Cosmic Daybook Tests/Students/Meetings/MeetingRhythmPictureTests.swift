import SwiftUI
import Testing
@testable import CosmicDaybook

/// Pictures of the meeting rhythm (plan "Meeting rhythm and work chart"):
/// the rhythm choices with her standing, and Today's "Due for a meeting"
/// line, drawn from the real views with `ImageRenderer`, light and dark. With `RHYTHM_PICTURES` set (pass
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

    // MARK: - Views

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

    @Test("The rhythm choices and Today's due line draw, light and dark")
    func picturesDraw() throws {
        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .light ? "light" : "dark"
            let background: Color = scheme == .light ? .white : .black
            let pictures: [(String, Data?)] = [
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
