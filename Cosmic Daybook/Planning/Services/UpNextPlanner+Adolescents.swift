//
//  UpNextPlanner+Adolescents.swift
//  Cosmic Daybook
//
//  The adolescents on the line (plan "Adolescents in Up next"): Math and
//  Geometry only, picked only on a day the guide has his turn in the
//  adolescent room. They are left out of whole-class cards and of the hold
//  rule both ways (`decide`, `childrenBehind`).
//

import Foundation

nonisolated extension UpNextPlanner {

    /// Whether Up next plans the subject for her: every subject for an upper
    /// child, Math and Geometry for an adolescent.
    func plans(child: String, subject: UpNextSubject) -> Bool {
        !adolescents.contains(child) || input.settings.adolescentSubjects.contains(subject)
    }

    /// Whether she can be picked on the day: an adolescent only on a day the
    /// guide has his turn in the adolescent room.
    func isOnLine(child: String, on date: Date) -> Bool {
        !adolescents.contains(child) || input.adolescentTurnDays.contains(date)
    }
}
