import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// The front-desk email as the assistant sends it: a child who came late and
// then left is listed once, and the guide's settings and the day's sends come
// from the classroom share only.
@Suite("Assistant front-desk email")
@MainActor
struct AssistantFrontDeskEmailTests {

    private let today = Calendar.current.startOfDay(for: Date())

    private static let settings = AttendanceEmailLog.Settings(
        isEnabled: true, toAddresses: "office@school.org", nameOrder: .firstLast, groupByLevel: false
    )

    @Test("A child who arrived late and then left early is under Left Early, marked as late, and not under Tardy")
    func lateThenLeftEarly() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        let bo = AssistantTestSupport.student("Bo", "Adams", in: context)
        let ada = AssistantTestSupport.student("Ada", "Zeller", in: context)
        AttendanceEmailLog.saveSettings(Self.settings, role: .leadGuide, in: context)
        let store = CDAttendanceStore(context: context, role: .assistant)
        let late = try #require(try store.ensureRecord(for: bo, on: today))
        store.updateStatus(late, to: .tardy)
        store.updateStatus(late, to: .leftEarly)
        let onTime = try #require(try store.ensureRecord(for: ada, on: today))
        store.updateStatus(onTime, to: .present)
        store.updateStatus(onTime, to: .leftEarly)
        let here = try #require(try store.ensureRecord(for: maya, on: today))
        store.updateStatus(here, to: .present)
        #expect(context.safeSave())

        let model = AssistantTestSupport.viewModel(stack)
        let body = try #require(model.frontDesk.draft(for: model.rows)).body
        let lines = body.components(separatedBy: "\n")

        #expect(lines.contains("    • Bo Adams (arrived late)"))
        #expect(lines.contains("    • Ada Zeller"))
        #expect(lines.contains("LEFT EARLY (2)"))
        #expect(lines.contains("TARDY (0)"))
    }

    // MARK: - Two stores

    @Test("The guide's settings and the day's sends come from the classroom share, not her own notebook")
    func readsTheShareOnly() throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        let privateStore = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)

        let guides = CDAttendanceEmailSettings(context: context)
        context.assign(guides, to: shared)
        guides.isEnabled = true
        guides.toAddresses = "office@school.org"
        guides.modifiedAt = today.addingTimeInterval(-86_400)
        // A notebook of her own on the same Apple Account, set up more recently.
        let own = CDAttendanceEmailSettings(context: context)
        context.assign(own, to: privateStore)
        own.isEnabled = true
        own.toAddresses = "me@home.org"
        own.modifiedAt = today
        let ownSend = CDAttendanceEmailSend(context: context)
        context.assign(ownSend, to: privateStore)
        ownSend.date = today
        ownSend.sentAt = today.addingTimeInterval(8 * 3600)
        #expect(context.safeSave())

        #expect(AttendanceEmailLog.settings(in: context)?.toAddresses == "office@school.org")
        #expect(AttendanceEmailLog.latestSend(on: today, in: context) == nil)
        #expect(AttendanceEmailLog.sends(on: today, in: context).isEmpty)

        let classSend = CDAttendanceEmailSend(context: context)
        context.assign(classSend, to: shared)
        classSend.date = today
        classSend.sentAt = today.addingTimeInterval(7 * 3600)
        #expect(context.safeSave())
        #expect(AttendanceEmailLog.latestSend(on: today, in: context)?.sentAt == classSend.sentAt)
    }

    // MARK: - Siri

    @Test("A child Siri resolves by id is named as the grid names her, never in full")
    func entitiesByIDUseGridNames() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let ettyG = AssistantTestSupport.student("Etty", "Green", in: context)
        AssistantTestSupport.student("Etty", "Ross", in: context)
        let ari = AssistantTestSupport.student("Ari", "Cedar", in: context)
        #expect(context.safeSave())

        let ids = try [#require(ettyG.id), #require(ari.id)]
        let entities = StudentEntityQuery.entities(for: ids, in: context)
        let names = Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0.displayName) })

        #expect(names[ids[0]] == "Etty G")
        #expect(names[ids[1]] == "Ari")
    }

    @Test("Siri's keep-alive waits for a successful upload of the classroom share, not any export")
    func exportWatchNeedsTheShareUploaded() {
        let shared = CoreDataStack.sharedConfiguration
        func ends(_ type: NSPersistentCloudKitContainer.EventType = .export, ended: Bool = true,
                  succeeded: Bool = true, inTime: Bool = true, store: String? = shared) -> Bool {
            SiriExportWatch.ends(
                type: type, ended: ended, succeeded: succeeded, startedSinceWatching: inTime, storeConfiguration: store
            )
        }
        #expect(ends())
        #expect(!ends(succeeded: false))
        #expect(!ends(store: CoreDataStack.privateConfiguration))
        #expect(!ends(store: nil))
        #expect(!ends(ended: false))
        #expect(!ends(inTime: false))
        #expect(!ends(.import))
    }
}

/// The grid's half of #11 and #12: no Siri or app-wide memories, so these
/// run beside the rest.
@Suite("Assistant grid: who Close Arrival marks and the email")
@MainActor
struct AssistantCloseEmailRuleTests {

    // MARK: - #11 One rule for who Close Arrival marks

    @Test("#11: a child with a newer build's status isn't counted unmarked, and the email follows the close")
    func newerStatusDoesNotBlockTheEmail() throws {
        let fixture = try AssistantGridFixture()
        let students = fixture.classOf(["Ari", "Noa"])
        let guide = fixture.guide
        let record = try #require(try guide.ensureRecord(for: students[1], on: fixture.monday))
        record.statusRaw = "excusedByANewerBuild"
        #expect(fixture.context.safeSave())

        let model = fixture.model()
        #expect(model.unmarkedCount == 1)
        #expect(model.unmarkedNames.count == 1)
        #expect(try fixture.row("Noa", in: model).status == .unmarked, "her tile shows as it did")
        #expect(model.beginLate() == 1)
        #expect(model.emailCanFollowClose())
        #expect(model.errorMessage == nil)
    }

    @Test("#11: a child marked on another device just before the close doesn't stop the email")
    func markedElsewhereDoesNotBlockTheEmail() throws {
        let fixture = try AssistantGridFixture()
        let students = fixture.classOf(["Ari", "Maya"])
        let model = fixture.model()
        #expect(model.unmarkedCount == 2)
        // Another device's mark, in before her yes but not yet on the grid.
        let guide = fixture.guide
        let record = try #require(try guide.ensureRecord(for: students[0], on: fixture.monday))
        #expect(guide.updateStatus(record, to: .present))
        #expect(fixture.context.safeSave())

        #expect(model.beginLate() == 1)
        #expect(model.emailCanFollowClose())
        #expect(model.errorMessage == nil)
        #expect(try fixture.row("Ari", in: model).status == .present, "the tile caught up")
    }

    @Test("#11: a close that left someone unmarked still keeps the email back")
    func unmarkedStillBlocksTheEmail() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        #expect(!model.emailCanFollowClose(), "arrival is still open")
        #expect(model.errorMessage != nil)
    }

    // MARK: - #12 The Sample Class shows Siri's marks

    @Test("#12: in the Sample Class a Siri mark loads the open grid")
    func sampleClassShowsSiriMarks() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let sample = AssistantAttendanceViewModel(
            context: fixture.context, container: nil, date: fixture.monday,
            defaults: AssistantTestSupport.makeDefaults(), isSampleClass: true,
            now: { fixture.monday.addingTimeInterval(9 * 3_600) }
        )
        sample.load()
        let loads = sample.loadGeneration
        sample.siriChanged()
        #expect(sample.loadGeneration == loads + 1)

        // The real class, with no import listener running (another tab): nothing, as before.
        let real = fixture.model()
        let realLoads = real.loadGeneration
        real.siriChanged()
        #expect(real.loadGeneration == realLoads)
    }
}

// The guide's settings as Classroom and setup read them (2026-11-03 hunt, #8 and #32).
@Suite("Assistant attendance sending reads")
@MainActor
struct AssistantAttendanceSendingTests {

    @Test("The guide's settings read as Classroom and setup read them, nothing set up first")
    func attendanceSendingReads() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let none = AssistantAttendanceSending(in: context)
        #expect(none.dueAt == nil)
        #expect(!none.sendsToParentLocker)
        #expect(AssistantAttendanceSending(in: nil) == none)

        let settings = CDAttendanceEmailSettings(context: context)
        settings.isEnabled = false
        settings.toAddresses = "office@school.org"
        settings.deadlineMinutes = 540
        #expect(context.safeSave())
        #expect(AssistantAttendanceSending(in: context).dueAt == nil)

        settings.isEnabled = true
        #expect(context.safeSave())
        let email = AssistantAttendanceSending(in: context)
        #expect(email.dueAt == FrontDeskEmailReminder.timeString(540))
        #expect(!email.sendsToParentLocker)

        settings.isEnabled = false
        settings.sendMethodRaw = AttendanceSendMethod.parentLocker.rawValue
        settings.deadlineMinutes = 510
        #expect(context.safeSave())
        let parentLocker = AssistantAttendanceSending(in: context)
        #expect(parentLocker.dueAt == FrontDeskEmailReminder.timeString(510))
        #expect(parentLocker.sendsToParentLocker)

        let facts = AssistantClassroomFacts(in: context)
        #expect(facts.sending == parentLocker)
        #expect(facts.joined == nil)
        #expect(facts.classroomID == nil)
    }
}
