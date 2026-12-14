import Foundation
import Testing
@testable import CosmicDaybook

/// A Why line that names a special case opens Settings › Up next on it: the
/// landing names the real Up next category (so a narrow screen pushes its
/// pane), and a request not taken within a minute is let go.
@Suite("Up next special-case link")
@MainActor
struct UpNextSpecialCaseLinkTests {

    @Test("The Up next landing opens the Up next category")
    func landingNamesUpNext() {
        #expect(SettingsLanding.upNext.rawValue == "upNext")
        #expect(SettingsCategory(rawValue: SettingsLanding.upNext.rawValue) == .upNext)
    }

    @Test("A request asked for just now is taken")
    func freshRequestIsTaken() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let askedAt = now.timeIntervalSince1970 - 5
        #expect(UpNextSpecialCaseLink.request("abc", askedAt: askedAt, now: now) == "abc")
    }

    @Test("A request over a minute old is let go")
    func staleRequestIsLetGo() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(UpNextSpecialCaseLink.request("abc", askedAt: now.timeIntervalSince1970 - 61, now: now) == nil)
        // Days later, or never stamped (a request saved before the time was kept).
        #expect(UpNextSpecialCaseLink.request("abc", askedAt: now.timeIntervalSince1970 - 86_400 * 3, now: now) == nil)
        #expect(UpNextSpecialCaseLink.request("abc", askedAt: 0, now: now) == nil)
    }

    @Test("No id, or a time ahead of now, is no request")
    func emptyOrFutureIsNoRequest() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(UpNextSpecialCaseLink.request("", askedAt: now.timeIntervalSince1970, now: now) == nil)
        #expect(UpNextSpecialCaseLink.request("abc", askedAt: now.timeIntervalSince1970 + 600, now: now) == nil)
    }
}
