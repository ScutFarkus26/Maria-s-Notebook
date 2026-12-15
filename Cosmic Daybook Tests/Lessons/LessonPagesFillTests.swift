import CoreGraphics
import Testing
@testable import CosmicDaybook

/// Pages fill the screen (`LessonPagesFill.swift`): when reading a lesson's
/// pages folds the header, and when it comes back. The PDF view and the
/// header themselves aren't driven here.
@Suite("Lesson pages fill the screen")
@MainActor
struct LessonPagesFillTests {

    @Test("At the top, or barely moved, the header stays")
    func staysAtTop() {
        #expect(!PagesScrollFold.isScrolledDown(offset: 0, wasScrolledDown: false))
        #expect(!PagesScrollFold.isScrolledDown(offset: 30, wasScrolledDown: false))
        #expect(!PagesScrollFold.isScrolledDown(offset: PagesScrollFold.foldAfter, wasScrolledDown: false))
    }

    @Test("Reading down past the mark folds it")
    func foldsWhenReadDown() {
        #expect(PagesScrollFold.isScrolledDown(offset: PagesScrollFold.foldAfter + 1, wasScrolledDown: false))
        #expect(PagesScrollFold.isScrolledDown(offset: 2_000, wasScrolledDown: false))
    }

    @Test("Folded, it stays folded until the pages are back at the top")
    func unfoldsOnlyAtTop() {
        #expect(PagesScrollFold.isScrolledDown(offset: 30, wasScrolledDown: true))
        #expect(PagesScrollFold.isScrolledDown(offset: PagesScrollFold.unfoldBefore + 1, wasScrolledDown: true))
        #expect(!PagesScrollFold.isScrolledDown(offset: PagesScrollFold.unfoldBefore, wasScrolledDown: true))
        #expect(!PagesScrollFold.isScrolledDown(offset: -20, wasScrolledDown: true))
    }
}
