import CoreData
import Foundation
import SwiftUI
import Testing
#if os(iOS)
import UIKit
#endif
@testable import CosmicDaybook

/// "Ready for <day>" reads from its section header (review 2026-12-13): once
/// when it appears, not once per row; once more when the caller's token
/// moves; and once after a lesson is saved elsewhere.
@Suite("Ready for tomorrow: when it reads")
@MainActor
struct ReadyForTomorrowLoadingTests {

    #if os(iOS)
    @Observable
    final class Host {
        var token = 0
        var ready: ReadyForTomorrow?
        var loads = 0
    }

    private struct HostView: View {
        let host: Host
        let context: NSManagedObjectContext

        var body: some View {
            List {
                ReadyForTomorrowSections(
                    ready: host.ready, reloadToken: host.token,
                    onLoad: {
                        host.loads += 1
                        var ready = ReadyForTomorrow(day: Date(), dayName: "Monday")
                        ready.reminders = ["To do: Call the library"]
                        host.ready = ready
                    },
                    onChange: {}
                )
            }
            .environment(\.managedObjectContext, context)
        }
    }

    private func show(_ view: some View) throws -> UIWindow {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// Waits until `host` has read `count` times (up to ten seconds), then a
    /// little longer, so an extra read would have shown.
    private func settle(_ host: Host, at count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while host.loads < count, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(900))
    }

    @Test("It reads once on appearing, once per token, and once after a lesson is saved")
    func readsOnce() async throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let host = Host()
        let window = try show(HostView(host: host, context: context))
        defer { window.isHidden = true }

        try await settle(host, at: 1)
        #expect(host.loads == 1)

        host.token = 1
        try await settle(host, at: 2)
        #expect(host.loads == 2)

        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Fractions", area: "Math", sequence: "F")
        lesson.materials = "Fraction circles"
        #expect(CoreDataTestHelpers.save(context))
        try await settle(host, at: 3)
        #expect(host.loads == 3)
    }
    #endif
}
