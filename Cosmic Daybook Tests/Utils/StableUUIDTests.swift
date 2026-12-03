import Foundation
import Testing
@testable import CosmicDaybook

/// The four stable ids (note links, timetable splits, a to-do's next
/// occurrence, meeting note rows) now share `UUID(stableFrom:)`. The values
/// below were worked out with the old inline code, so a change to the helper
/// that would give a synced row a new id fails here.
@Suite("UUID: stable ids keep their values")
struct StableUUIDTests {
    private static let one = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private static let two = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    @Test func nextOccurrenceKeepsItsID() {
        #expect(
            TodoCompletionService.nextOccurrenceID(of: Self.one)
                == UUID(uuidString: "21AD0451-6B77-8BE1-8FD1-5FA45EB98299")
        )
    }

    @Test func noteStudentLinkKeepsItsID() {
        #expect(
            CDNoteStudentLink.stableID(noteID: Self.one, studentID: Self.two)
                == UUID(uuidString: "E5022663-7EA9-864E-85FB-26C907E29A22")
        )
    }

    @Test func timetableSplitKeepsItsID() {
        let day = Date(timeIntervalSinceReferenceDate: 86_400)
        #expect(
            TimetableService.splitCopyID(of: Self.one, from: day)
                == UUID(uuidString: "BFB65900-9832-88A1-B871-ECEC8F4755A2")
        )
    }
}
