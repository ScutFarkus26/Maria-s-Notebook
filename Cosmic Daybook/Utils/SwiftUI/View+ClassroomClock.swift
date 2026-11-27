import SwiftUI

extension View {
    /// Shows the date and time pickers inside on the classroom's clock
    /// (`AppCalendar.onClassroomClock`), for a picker whose value the app
    /// builds or reads back through `AppCalendar.shared`. Until the guide picks
    /// a zone it is the device's, so nothing changes (domain logic review A4).
    func classroomClock() -> some View {
        modifier(ClassroomClockModifier())
    }
}

private struct ClassroomClockModifier: ViewModifier {
    @Environment(\.calendar) private var calendar

    func body(content: Content) -> some View {
        let clock = AppCalendar.onClassroomClock(calendar)
        content
            .environment(\.calendar, clock)
            .environment(\.timeZone, clock.timeZone)
    }
}
