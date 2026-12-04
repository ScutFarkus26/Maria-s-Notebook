import Foundation
import Observation
import SwiftUI
import UIKit
import Testing
@testable import Daybook_Assistant

@Suite("Assistant Restock tile")
@MainActor
struct AssistantRestockTileTests {

    @Test("A Restock tile's redraws don't work out its menu header")
    func restockHeaderNotWorkedOutOnRedraw() throws {
        let state = RestockTileState()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let host = UIHostingController(rootView: RestockTileHost(state: state))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        for count in 1...5 {
            state.markedBy = "You · 8:1\(count) AM"
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        #expect(state.redraws > 1, "the tile redrew")
        #expect(state.headerCalls == 0, "the header was worked out on \(state.headerCalls) redraws")
    }
}

@MainActor
@Observable
private final class RestockTileState {
    var markedBy = "You · 8:10 AM"
    @ObservationIgnored var headerCalls = 0
    @ObservationIgnored var redraws = 0
}

/// One tile whose "who set it" line changes, so it redraws.
private struct RestockTileHost: View {
    let state: RestockTileState

    var body: some View {
        tile()
    }

    private func tile() -> some View {
        state.redraws += 1
        return AssistantRestockTile(
            name: "Paper towels", level: .low, markedBy: state.markedBy, hasNote: false,
            menuHeader: {
                state.headerCalls += 1
                return "Set by you at 8:10 AM"
            },
            onTap: { true }, onSetLevel: { _ in }, onNote: {}, onHistory: {}
        )
    }
}
