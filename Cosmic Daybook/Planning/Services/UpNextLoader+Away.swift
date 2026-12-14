//
//  UpNextLoader+Away.swift
//  Cosmic Daybook
//
//  What Schedules says about the days for Up next: who is absent or away
//  for a half, which days have the guide's turn in the adolescent room, and
//  (Merged classes add-on) the teacher's times with the other class, the
//  only days and times one of them is picked.
//

import CoreData
import Foundation

extension UpNextLoader {

    /// The line's children as the engine reads them: the upper children,
    /// then the other class (`isAdolescent`: of `otherLevel`), each by name.
    static func lineChildren(_ students: [CDStudent], otherLevel: CDStudent.Level = .adolescent) -> [UpNextChild] {
        students.compactMap { student in
            student.id.map {
                UpNextChild(id: $0.uuidString, name: student.shortName, isAdolescent: student.level == otherLevel)
            }
        }
        .sorted { ($0.isAdolescent ? 1 : 0, $0.name) < ($1.isAdolescent ? 1 : 0, $1.name) }
    }

    /// Absences, early pickups and co-teacher groups from Schedules. A half
    /// the guide has a turn in is away for everyone. Returns the days read.
    @discardableResult
    func fillAway(_ input: inout UpNextInput, from first: Date, through last: Date) -> [Date: AwayDay] {
        let days = AwayTimes.days(from: first, through: last, in: context, calendar: calendar)
        let children = input.children.map(\.id)
        for (day, fullDay) in days {
            // The adolescents' turn is their lesson time, not a stretch that
            // takes a half from the others: lessons around it are timed by
            // the running list.
            if fullDay.turns.contains(where: \.holdsAdolescentLessons) {
                input.adolescentTurnDays.insert(calendar.startOfDay(for: day))
            }
            let away = AwayDay(
                blocks: fullDay.blocks, turns: fullDay.turns.filter { !$0.holdsAdolescentLessons },
                guideIsOut: fullDay.guideIsOut, adolescentIDs: fullDay.adolescentIDs
            )
            var absent = Set<String>()
            var halves: [UpNextHalf: Set<String>] = [:]
            for clash in away.away(children: children) where clash.block.reason == .absent {
                absent.formUnion(clash.studentIDs)
            }
            for child in children where !absent.contains(child.uppercased()) {
                let free = Set(away.freeHalves(children: [child]))
                if !free.contains(.morning) { halves[.morning, default: []].insert(child) }
                if !free.contains(.afternoon) { halves[.afternoon, default: []].insert(child) }
            }
            let key = calendar.startOfDay(for: day)
            let byID = Dictionary(uniqueKeysWithValues: children.map { ($0.uppercased(), $0) })
            input.absent[key] = Set(absent.compactMap { byID[$0] })
            input.away[key] = halves
        }
        return days
    }

    /// The Merged classes add-on's rules for the engine: on each of `days`
    /// with one of the teacher's times with the other class, how many small
    /// groups the time holds and the half it starts in.
    func otherClass(
        _ settings: MergedClassesSettings, days: [Date], away: [Date: AwayDay],
        weeklyTurns: [MergedClassesLegacy.Turn] = []
    ) -> UpNextOtherClass {
        var result = UpNextOtherClass(
            subjects: settings.subjects, groupSize: settings.groupSize, capacity: [:], half: [:],
            joinsSometimes: settings.joinsSometimes
        )
        for day in days {
            let key = calendar.startOfDay(for: day)
            let windows = MergedClassesWindows.windows(
                on: key, settings: settings, turns: away[key]?.turns ?? [], weeklyTurns: weeklyTurns,
                calendar: calendar
            )
            guard let first = windows.first else { continue }
            result.capacity[key] = MergedClassesWindows.capacity(windows)
            result.half[key] = first.half
        }
        return result
    }

    /// A lesson's name, for one of the other class's plans outside the line;
    /// nil when it has none, so the row says "A lesson".
    func lessonName(_ lessonID: String) -> String? {
        let name = SharedRecordReads.lessons(in: context).first { $0.id?.uuidString == lessonID }?.name ?? ""
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
