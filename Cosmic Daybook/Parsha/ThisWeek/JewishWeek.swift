// JewishWeek.swift
// One week of the Jewish year, Sunday to Shabbat (plan "Jewish school
// add-on", step 5): its parsha (or the chag whose reading takes its place),
// the chagim and Rosh Chodesh that fall in it, and the keys a lesson linked
// to that week carries. Pure: every date comes in.

import Foundation

struct JewishWeek: Hashable, Sendable {
    /// Sunday's start of day.
    let sunday: Date
    /// Shabbat's start of day.
    let shabbat: Date
    /// The parsha read on Shabbat; nil when a chag's reading takes its place.
    let parshaKey: String?
    /// The chag whose reading takes Shabbat, when one does.
    let displacingFestival: String?
    /// The chagim that touch the week.
    let chagim: [ChagCalendar.Occurrence]

    /// The week holding `date`.
    init(containing date: Date, calendar: Calendar = HebrewParshaService.gregorian) {
        let shabbat = HebrewParshaService.shabbatOfWeek(containing: date, calendar: calendar)
        self.shabbat = shabbat
        sunday = calendar.date(byAdding: .day, value: -6, to: shabbat) ?? shabbat
        parshaKey = HebrewParshaService.parshaKey(forShabbat: shabbat)
        displacingFestival = HebrewParshaService.displacingFestivalName(forShabbat: shabbat)
        chagim = ChagCalendar.occurrences(from: sunday, through: shabbat)
    }

    /// The week `weeks` weeks on (back when negative).
    func stepped(by weeks: Int, calendar: Calendar = HebrewParshaService.gregorian) -> JewishWeek {
        JewishWeek(containing: calendar.date(byAdding: .day, value: 7 * weeks, to: shabbat) ?? shabbat)
    }

    /// Whether `date` falls in the week.
    func contains(_ date: Date, calendar: Calendar = HebrewParshaService.gregorian) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day >= sunday && day <= shabbat
    }

    /// The chag keys that touch the week.
    var chagKeys: Set<String> { Set(chagim.map(\.chag.key)) }

    /// What the week is called: its parsha, or the chag that takes its Shabbat.
    var title: String {
        if let parshaKey { return HebrewParshaService.displayName(forKey: parshaKey) }
        if let displacingFestival { return "Shabbat \(displacingFestival)" }
        return "This week"
    }

    /// "Dec 6–12".
    var dateRange: String {
        let calendar = HebrewParshaService.gregorian
        let month = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
        let day = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day()
        let sameMonth = calendar.component(.month, from: sunday) == calendar.component(.month, from: shabbat)
        return "\(sunday.formatted(month))–\(shabbat.formatted(sameMonth ? day : month))"
    }

    /// "26 Kislev – 2 Tevet".
    var hebrewRange: String? {
        guard let first = HebrewDateText.hebrewDate(for: sunday),
              let last = HebrewDateText.hebrewDate(for: shabbat) else { return nil }
        return "\(first) – \(last)"
    }

    /// The days of the week that are Rosh Chodesh, with the month they begin.
    var roshChodesh: [(day: Date, month: String)] {
        ChagCalendar.roshChodeshDays(from: sunday, through: shabbat)
    }
}
