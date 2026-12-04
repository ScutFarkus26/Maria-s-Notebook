import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Jewish school add-on's Kodesh teacher (docs/Plans/Plan - Jewish
/// school add-on.md, section 10): finding her lane, her week in This week,
/// and her lane leaving Schedules and the Assistant's Schedule tab while
/// the Kodesh part is off.
@Suite("Jewish school add-on: Kodesh teacher")
@MainActor
struct JewishSchoolKodeshTests {

    /// The Sample Class as the app seeds it, on Wednesday, December 17, 2025.
    private func sampleClass() throws -> (context: NSManagedObjectContext, today: Date) {
        let source = try CoreDataTestHelpers.makeContext()
        _ = CoreDataTestHelpers.seedLesson(in: source, name: "Rivers and their work", area: "Geography")
        #expect(CoreDataTestHelpers.save(source))
        let sample = try CoreDataTestHelpers.makeContext()
        let today = try #require(
            HebrewParshaService.gregorian.date(from: DateComponents(year: 2025, month: 12, day: 17, hour: 9))
        )
        try SampleClassroomSeeder.prepare(lessonsFrom: source, sampleContext: sample, now: today)
        return (sample, today)
    }

    @Test("The Kodesh teacher is found by the Kodesh blocks she teaches, or picked by lane")
    func kodeshTeacherFound() throws {
        let (context, _) = try sampleClass()
        #expect(KodeshTeacher.lane(picked: nil, in: context)?.name == "Morah Rivka")
        // A pick from another notebook (Danny's own Morah Devora) isn't in the Sample Class.
        #expect(KodeshTeacher.lane(picked: UUID().uuidString, in: context)?.name == "Morah Rivka")
        let other = TimetableService.addPerson(named: "Mr. Levi", in: context, now: Date())
        #expect(KodeshTeacher.lane(picked: other.id?.uuidString, in: context)?.name == "Mr. Levi")
        #expect(KodeshTeacher.candidates(in: context).allSatisfy { !$0.isGuide })
    }

    @Test("A person lane named Morah Devora is found when no block is called Kodesh")
    func kodeshTeacherByName() throws {
        let context = try CoreDataTestHelpers.makeContext()
        _ = TimetableService.addPerson(named: "Art teacher", in: context, now: Date())
        _ = TimetableService.addPerson(named: "Morah Devora", in: context, now: Date())
        #expect(KodeshTeacher.lane(picked: nil, in: context)?.name == "Morah Devora")
    }

    @Test("This week's Kodesh section lists her groups by day, with who is in each")
    func kodeshWeek() throws {
        let (context, today) = try sampleClass()
        let week = try #require(KodeshWeek.load(week: JewishWeek(containing: today), picked: nil, in: context))
        #expect(week.teacherName == "Morah Rivka")
        #expect(!week.days.isEmpty)
        let monday = try #require(week.days.first)
        #expect(monday.groups.contains { $0.title == "Kodesh" })
        #expect(week.days.allSatisfy { !$0.groups.isEmpty || $0.teacherIsOut })
    }

    @Test("With the Kodesh part off her lane leaves the Schedules page; its warnings stay")
    func kodeshLaneHidden() throws {
        let (context, today) = try sampleClass()
        let rivka = try #require(KodeshTeacher.lane(picked: nil, in: context)?.id)
        let model = SchedulesPageModel(context: context, saveCoordinator: SaveCoordinator(), day: today)
        model.reload()
        #expect(model.resolved.lane(rivka) != nil)
        let warnings = model.resolved.warnings
        model.hiddenLaneIDs = [rivka]
        #expect(model.resolved.lane(rivka) == nil)
        #expect(!model.shownLanes.contains { $0.id == rivka })
        #expect(model.lanes.contains { $0.id == rivka }, "her lane is kept")
        #expect(model.resolved.warnings == warnings)
        model.hiddenLaneIDs = []
        #expect(model.resolved.lane(rivka) != nil)
    }

    @Test("The Assistant's Schedule tab leaves her lane off only while the Kodesh part is off")
    func kodeshLaneRuleForTheAssistant() {
        let guide = TimetableLaneSnapshot(name: "Guide", kind: .person, isGuide: true)
        let devora = TimetableLaneSnapshot(name: "Morah Devora", kind: .person)
        let rivka = TimetableLaneSnapshot(name: "Morah Rivka", kind: .person)
        let room = TimetableLaneSnapshot(name: "Kodesh room", kind: .room)
        let lanes = [guide, devora, rivka, room]
        let teaches = Set([rivka.id.uuidString.uppercased()])
        // Nothing stored (an assistant's own iCloud): nothing hidden.
        #expect(KodeshLaneRule.hiddenLaneIDs(among: lanes, kodeshTeacherIDs: teaches, stored: { _ in nil }, picked: nil)
            .isEmpty)
        let off: (String) -> Bool? = { $0 == JudaicAddOnFlags.Part.kodesh.key ? false : nil }
        #expect(KodeshLaneRule.hiddenLaneIDs(among: lanes, kodeshTeacherIDs: teaches, stored: off, picked: nil)
            == [rivka.id])
        #expect(KodeshLaneRule.hiddenLaneIDs(among: lanes, kodeshTeacherIDs: [], stored: off, picked: nil)
            == [devora.id])
        #expect(KodeshLaneRule.hiddenLaneIDs(
            among: lanes, kodeshTeacherIDs: teaches, stored: off, picked: devora.id.uuidString
        ) == [devora.id])
        // The guide is never hers, even when picked.
        #expect(KodeshLaneRule.lane(among: [guide], picked: guide.id.uuidString, kodeshTeacherIDs: []) == nil)
    }
}
