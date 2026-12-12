//
//  UpNextClassDay+Adolescents.swift
//  Cosmic Daybook
//
//  The adolescents' default lesson time (plan "Adolescents in Up next";
//  Danny, 2026-12-11: "the default time should be 10:15-11 Tuesdays and
//  Thursdays"): one weekly block in the adolescent room that the guide
//  teaches, naming the adolescents. It is his turn there, so Up next picks
//  the adolescents on those days and puts their lessons in it first.
//  Settings › Schedules adds it on a tap, only while the room has no turn
//  of his, so two devices can't add two. He moves or edits it on the
//  Schedules page like any block.
//

import CoreData
import Foundation

extension UpNextClassDay {

    static let adolescentTurnTitle = "Adolescent math & geometry"
    static let adolescentTurnStart = 10 * 60 + 15
    static let adolescentTurnLength = 45
    static let adolescentTurnDays: [Weekday] = [.tuesday, .thursday]

    /// The room stored or named as the adolescent room, if there is one.
    static func adolescentRoom(in context: NSManagedObjectContext) -> CDTimetableLane? {
        TimetableService.lanes(in: context).first { lane in
            guard let snapshot = TimetableLaneSnapshot(lane), snapshot.kind == .room else { return false }
            return snapshot.isAdolescentRoom || ScheduleDayResolver.isAdolescentRoom(snapshot)
        }
    }

    /// The guide's own lane.
    static func guideLane(in context: NSManagedObjectContext) -> CDTimetableLane? {
        TimetableService.lanes(in: context).first { lane in
            TimetableLaneSnapshot(lane).map { $0.isGuide && $0.kind == .person } ?? false
        }
    }

    /// Whether to offer the default time: there are adolescents, an
    /// adolescent room and a guide lane, and the room has no weekly block
    /// the guide teaches.
    static func offersAdolescentTurn(adolescentIDs: [String], in context: NSManagedObjectContext) -> Bool {
        guard !adolescentIDs.isEmpty, let room = adolescentRoom(in: context),
              let guide = guideLane(in: context)?.id?.uuidString else { return false }
        return !TimetableService.blocks(of: room, in: context).contains { block in
            block.onDay == nil && (block.teacherLaneID ?? "").caseInsensitiveCompare(guide) == .orderedSame
        }
    }

    /// Adds the adolescents' math and geometry time, Tuesday and Thursday
    /// 10:15–11:00, when `offersAdolescentTurn`. The caller saves. Returns
    /// how many blocks it added.
    @discardableResult
    static func addAdolescentTurn(
        adolescentIDs: [String], in context: NSManagedObjectContext, now: Date = Date()
    ) -> Int {
        guard offersAdolescentTurn(adolescentIDs: adolescentIDs, in: context),
              let room = adolescentRoom(in: context), let guide = guideLane(in: context)?.id else { return 0 }
        let values = TimetableBlockValues(
            startMinute: adolescentTurnStart, lengthMinutes: adolescentTurnLength, title: adolescentTurnTitle,
            teacherLaneID: guide, studentIDs: adolescentIDs
        )
        return TimetableService.addBlock(values, to: room, on: adolescentTurnDays, in: context, now: now).count
    }
}
