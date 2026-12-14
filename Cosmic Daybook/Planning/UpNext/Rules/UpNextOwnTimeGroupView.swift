//
//  UpNextOwnTimeGroupView.swift
//  Cosmic Daybook
//
//  More rules › the other class's own time (plan "Merged classes add-on"):
//  one summary line, shown only while the Merged classes add-on is on, with
//  a link to Settings › Add-ons, where its times, subjects and group size
//  are set. A teacher with one class sees nothing here. The `adolescent*`
//  Up next settings are no longer edited here: the add-on writes them for
//  older builds.
//

import SwiftUI

struct UpNextOwnTimeGroupView: View {
    @Environment(\.appRouter) private var appRouter
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        let current = MergedClassesAddOn.shared.current
        if current.isOn {
            VStack(alignment: .leading, spacing: 6) {
                Text(current.settings.blockTitle).font(.subheadline.weight(.semibold))
                Text(Self.summary(current.settings))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Change in Add-ons", systemImage: "puzzlepiece.extension") { openAddOns() }
                    .buttonStyle(.borderless)
            }
            Divider()
        }
    }

    /// "Tue, Thu 10:15–11:00 · Math, Geometry · groups of about 3".
    static func summary(_ settings: MergedClassesSettings) -> String {
        let times = settings.times.sorted {
            (MergedClassesSettings.order($0.weekday), $0.start) < (MergedClassesSettings.order($1.weekday), $1.start)
        }
        var parts: [String] = []
        if times.isEmpty {
            parts.append("No times yet")
        } else {
            // Times that share a start and length read as one: "Tue, Thu 10:15–11:00".
            var runs: [(range: String, days: [String])] = []
            for time in times {
                let range = MergedClassesSettings.rangeText(time)
                let day = MergedClassesSettings.shortName(time.weekday)
                if let index = runs.firstIndex(where: { $0.range == range }) {
                    if !runs[index].days.contains(day) { runs[index].days.append(day) }
                } else {
                    runs.append((range, [day]))
                }
            }
            parts.append(runs.map { $0.days.joined(separator: ", ") + " " + $0.range }.joined(separator: "; "))
        }
        parts.append(settings.subjects.sorted().map(\.title).joined(separator: ", "))
        parts.append("groups of about \(settings.groupSize)")
        return parts.joined(separator: " · ")
    }

    /// Settings › Add-ons: the category this page's Settings already shows
    /// follows the saved choice; on the Mac the Settings window comes forward.
    private func openAddOns() {
        appRouter.showAddOnsSettings()
        #if os(macOS)
        openSettings()
        #endif
    }
}

extension UpNextSettings {
    /// These settings with `other`'s time and subjects for the other class:
    /// the four values the Merged classes add-on owns and writes for older
    /// builds, so putting the rules back to standard leaves them alone.
    func keepingOtherClassTime(of other: UpNextSettings) -> UpNextSettings {
        var settings = self
        settings.adolescentSubjects = other.adolescentSubjects
        settings.adolescentDays = other.adolescentDays
        settings.adolescentStart = other.adolescentStart
        settings.adolescentLength = other.adolescentLength
        return settings
    }
}
