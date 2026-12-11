import AppIntents
import CoreData

/// What Siri offers in Daybook Assistant with no setup. Phrases must name the
/// app; for a bare "Mark Maya here", make a personal shortcut with that name
/// in the Shortcuts app.
struct AssistantAppShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MarkHereIntent(),
            phrases: [
                "Mark a student here in \(.applicationName)",
                "Mark \(\.$student) here in \(.applicationName)",
                "Mark \(\.$student) present in \(.applicationName)",
                "\(\.$student) is here in \(.applicationName)"
            ],
            shortTitle: "Mark Here",
            systemImageName: "person.fill.checkmark"
        )
        AppShortcut(
            intent: MarkLateIntent(),
            phrases: [
                "Mark a student late in \(.applicationName)",
                "Mark \(\.$student) late in \(.applicationName)",
                "Mark \(\.$student) tardy in \(.applicationName)",
                "\(\.$student) is late in \(.applicationName)"
            ],
            shortTitle: "Mark Late",
            systemImageName: "clock.badge.exclamationmark"
        )
        AppShortcut(
            intent: MarkAbsentIntent(),
            phrases: [
                "Mark a student absent in \(.applicationName)",
                "Mark \(\.$student) absent in \(.applicationName)",
                "\(\.$student) is absent in \(.applicationName)"
            ],
            shortTitle: "Mark Absent",
            systemImageName: "person.fill.xmark"
        )
        AppShortcut(
            intent: UndoAttendanceIntent(),
            phrases: [
                "Undo attendance in \(.applicationName)",
                "Undo my last attendance mark in \(.applicationName)"
            ],
            shortTitle: "Undo",
            systemImageName: "arrow.uturn.backward"
        )
        AppShortcut(
            intent: CloseArrivalIntent(),
            phrases: [
                "Close arrival in \(.applicationName)",
                "Start late arrivals in \(.applicationName)"
            ],
            shortTitle: "Close Arrival",
            systemImageName: "door.left.hand.closed"
        )
        AppShortcut(
            intent: WhoIsAbsentIntent(),
            phrases: [
                "Who's absent in \(.applicationName)",
                "Who's absent today in \(.applicationName)",
                "Who is absent in \(.applicationName)"
            ],
            shortTitle: "Who's Absent",
            systemImageName: "person.crop.circle.badge.xmark"
        )
    }
}

/// Keeps Siri's list of names in step with the class. The names come from
/// `StudentEntityQuery.suggestedEntities()`; this only tells the system to
/// read them again, and only when the roster has changed since it last did.
/// Not for the join screen's Sample Class: Siri reads the real class under
/// it, and the made-up roster set it off for nothing, then again on leaving.
/// Returns whether it told the system.
@MainActor
enum AssistantSiriVocabulary {
    private static var registered: [String]?

    @discardableResult
    static func refresh(for students: [CDStudent], sampleChosen: Bool = AssistantSampleClass.isChosen) -> Bool {
        guard !sampleChosen else { return false }
        let names = students.map { "\($0.id?.uuidString ?? "")|\($0.firstName)|\($0.lastName)|\($0.nickname ?? "")" }
        guard names != registered else { return false }
        registered = names
        AssistantAppShortcuts.updateAppShortcutParameters()
        return true
    }
}
