// StudentCycleYear.swift
// Which year of her level's three-year cycle a child is in, worked out from
// her birthday, with nothing stored (students essentials 2026-12-03, item 13).
//
// Each level is a three-year cycle of Florida grades, the bands the rollover
// promotes by (`SchoolYearRolloverViewModel.level(for:)`): Lower is 1st–3rd,
// Upper 4th–6th, Adolescent 7th–9th. Her grade is the Florida birthday rule
// (`FloridaGradeCalculator`: her age on September 1 of the school year under
// way, less five). The calculator calls 14 "Graduated", but in the cycle
// that age is the Adolescent third year (9th grade), so the grade is worked
// out from the age directly. A grade outside her level's band (a child held
// back or moved up early) or no birthday gives no year: show the level alone.

import Foundation

enum StudentCycleYear {

    /// The grades each level's cycle covers.
    static func grades(of level: CDStudent.Level) -> ClosedRange<Int> {
        switch level {
        case .lower: return 1...3
        case .upper: return 4...6
        case .adolescent: return 7...9
        }
    }

    /// Her year in the cycle, 1, 2 or 3, on `referenceDate`; nil with no
    /// birthday or a grade outside her level's three.
    static func year(
        level: CDStudent.Level, birthday: Date?,
        referenceDate: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) -> Int? {
        guard let birthday else { return nil }
        let age = FloridaGradeCalculator.ageOnSchoolYearStart(
            birthday: birthday, referenceDate: referenceDate, calendar: calendar
        )
        let grade = age - (FloridaGradeCalculator.minimumFirstGradeAge - 1)
        let band = grades(of: level)
        guard band.contains(grade) else { return nil }
        return grade - band.lowerBound + 1
    }

    /// "1st year", "2nd year", "3rd year".
    static func yearText(_ year: Int) -> String {
        switch year {
        case 1: return "1st year"
        case 2: return "2nd year"
        case 3: return "3rd year"
        default: return "\(year)th year"
        }
    }

    /// "Upper · 2nd year", or "Upper" with no year.
    static func shortLabel(level: CDStudent.Level, year: Int?) -> String {
        year.map { "\(level.shortTitle) · \(yearText($0))" } ?? level.shortTitle
    }

    /// "Upper Elementary · 2nd year", or "Upper Elementary" with no year.
    static func longLabel(level: CDStudent.Level, year: Int?) -> String {
        year.map { "\(level.title) · \(yearText($0))" } ?? level.title
    }
}

extension CDStudent {

    /// Her year in her level's three-year cycle (`StudentCycleYear`).
    func cycleYear(on day: Date = Date(), calendar: Calendar = AppCalendar.shared) -> Int? {
        StudentCycleYear.year(level: level, birthday: birthday, referenceDate: day, calendar: calendar)
    }

    /// "2nd year", or nil when it can't be worked out.
    func cycleYearText(on day: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String? {
        cycleYear(on: day, calendar: calendar).map(StudentCycleYear.yearText)
    }

    /// "Upper · 2nd year", or just "Upper".
    func levelAndYearShort(on day: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String {
        StudentCycleYear.shortLabel(level: level, year: cycleYear(on: day, calendar: calendar))
    }

    /// "Upper Elementary · 2nd year", or just "Upper Elementary".
    func levelAndYearLong(on day: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String {
        StudentCycleYear.longLabel(level: level, year: cycleYear(on: day, calendar: calendar))
    }
}
