//
//  MCPNotebookTools+StudentRecordEssentials.swift
//  Cosmic Daybook
//
//  student_record's profile and up_next sections (students essentials
//  2026-12-03, item 10): who she is (level and year in the cycle, age,
//  dates, latest level change) and her next lesson by the one rule the
//  roster and her page read (`StudentUpNext`).
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func profileSection(
        for student: CDStudent, now: Date = Date(), in modelContext: NSManagedObjectContext
    ) -> String {
        let id = student.id?.uuidString ?? "unknown"
        let nickname = student.nickname.flatMap { $0.trimmed().isEmpty ? nil : " \"\($0)\"" } ?? ""
        var lines = ["[student id=\(id)] \(student.fullName)\(nickname) (\(student.shortName))"]
        lines.append("Level: \(student.levelAndYearLong(on: now))")
        if let birthday = student.birthday {
            let age = AppCalendar.shared.dateComponents([.year], from: birthday, to: now).year ?? 0
            let hebrew = HebrewBirthday(birthday: birthday, bornAfterSunset: student.bornAfterSunset)
                .map { " (\($0.english))" } ?? ""
            lines.append("Born \(dayString(birthday))\(hebrew), age \(age)")
        } else {
            lines.append("No birthday on file")
        }
        if let started = student.dateStarted {
            lines.append("Started \(dayString(started))")
        }
        if !student.isEnrolled {
            let status = student.isTransferred ? "Transferred" : "Withdrawn"
            if let lastDay = student.dateWithdrawn {
                let when = student.hasLeft(by: now) ? "last day was" : "last day is"
                lines.append("\(status); \(when) \(dayString(lastDay))")
            } else {
                lines.append(status)
            }
        }
        if let step = StudentLevelHistory.latestStep(of: student), step.from != step.to {
            lines.append(step.summary + " (\(step.from.shortTitle) → \(step.to.shortTitle))")
        }
        lines.append(meetingRhythmLine(for: student, now: now, in: modelContext))
        return lines.joined(separator: "\n")
    }

    static func upNextSection(for student: CDStudent, in modelContext: NSManagedObjectContext) -> String {
        guard let studentID = student.id,
              let next = StudentUpNext.nextLesson(for: studentID, in: modelContext) else {
            return "\(student.fullName) has nothing planned next: no Up next pick and no planned lesson."
        }
        var line = "Up next for \(student.fullName): \(next.lessonName) [lesson id=\(next.lessonID.uuidString)] "
            + "(\(next.subject))"
        if let day = next.upNextDay {
            line += next.scheduledFor == nil
                ? ", the Up next line's pick for \(dayString(day)), not yet on the calendar"
                : ", the Up next line's pick, planned for \(dayString(day))"
        } else if let planned = next.scheduledFor {
            line += ", planned for \(dayString(planned))"
        }
        return line + "."
    }
}
