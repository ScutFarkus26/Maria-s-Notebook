// ChagCalendar.swift
// The chagim a lesson can be linked to (plan "Jewish school add-on", step 3),
// and their dates in any year from Foundation's Hebrew calendar (diaspora).
//
// Foundation numbers the Hebrew months the same way every year: 1 Tishri,
// 3 Kislev, 5 Shevat, 6 Adar I (leap years only), 7 Adar (Adar II in a leap
// year, where Purim falls), 8 Nisan, 9 Iyar, 10 Sivan, 12 Av. Its day turns
// at midnight, so a date here is the daytime day of the chag.

import Foundation

enum ChagCalendar {

    /// One chag a lesson can be linked to.
    struct Chag: Identifiable, Hashable, Sendable {
        /// The key a `ParshaConnection` stores, e.g. "chanukah".
        let key: String
        let name: String
        let hebrewName: String
        /// Hebrew month and day of its first day (Foundation's numbering).
        let month: Int
        let day: Int
        /// How many days it lasts (diaspora).
        let length: Int

        var id: String { key }
    }

    /// The fixed list, in the order of the year from Tishrei.
    static let all: [Chag] = [
        Chag(key: "rosh-hashanah", name: "Rosh Hashanah", hebrewName: "ראש השנה", month: 1, day: 1, length: 2),
        Chag(key: "yom-kippur", name: "Yom Kippur", hebrewName: "יום כיפור", month: 1, day: 10, length: 1),
        Chag(key: "sukkot", name: "Sukkot", hebrewName: "סוכות", month: 1, day: 15, length: 7),
        Chag(key: "simchat-torah", name: "Simchat Torah", hebrewName: "שמחת תורה", month: 1, day: 23, length: 1),
        Chag(key: "chanukah", name: "Chanukah", hebrewName: "חנוכה", month: 3, day: 25, length: 8),
        Chag(key: "tu-bishvat", name: "Tu BiShvat", hebrewName: "ט״ו בשבט", month: 5, day: 15, length: 1),
        Chag(key: "purim", name: "Purim", hebrewName: "פורים", month: 7, day: 14, length: 1),
        Chag(key: "pesach", name: "Pesach", hebrewName: "פסח", month: 8, day: 15, length: 8),
        Chag(key: "lag-baomer", name: "Lag BaOmer", hebrewName: "ל״ג בעומר", month: 9, day: 18, length: 1),
        Chag(key: "shavuot", name: "Shavuot", hebrewName: "שבועות", month: 10, day: 6, length: 2),
        Chag(key: "tisha-bav", name: "Tisha B'Av", hebrewName: "תשעה באב", month: 12, day: 9, length: 1)
    ]

    private static let byKey: [String: Chag] = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    static func chag(forKey key: String) -> Chag? { byKey[key] }

    static func isChagKey(_ key: String) -> Bool { byKey[key] != nil }

    /// Where `key` falls in the year from Tishrei, for sorting.
    static func order(of key: String) -> Int { all.firstIndex { $0.key == key } ?? all.count }

    /// One chag in one year: its first and last days (start of day, Gregorian).
    struct Occurrence: Hashable, Sendable {
        let chag: Chag
        let start: Date
        let end: Date

        /// Whether it touches the days `from`...`through` (start-of-day dates).
        func overlaps(from: Date, through: Date) -> Bool { start <= through && end >= from }

        /// "Day 4 of 8" on `day`, nil for a one-day chag or a day outside it.
        func dayNumber(on day: Date, calendar: Calendar = HebrewParshaService.gregorian) -> Int? {
            guard chag.length > 1, day >= start, day <= end else { return nil }
            return (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: day)).day ?? 0) + 1
        }
    }

    /// `key`'s dates in Hebrew year `year`. Chanukah's eight days run on by
    /// adding days (Kislev has 29 or 30); Tisha B'Av moves to the 10th when
    /// the 9th is Shabbat.
    static func occurrence(
        of key: String, inHebrewYear year: Int,
        hebrew: Calendar = HebrewParshaService.hebrew, gregorian: Calendar = HebrewParshaService.gregorian
    ) -> Occurrence? {
        guard let chag = byKey[key] else { return nil }
        var parts = DateComponents()
        parts.year = year
        parts.month = chag.month
        parts.day = chag.day
        guard let date = hebrew.date(from: parts) else { return nil }
        var start = gregorian.startOfDay(for: date)
        if key == "tisha-bav", gregorian.component(.weekday, from: start) == 7,
           let sunday = gregorian.date(byAdding: .day, value: 1, to: start) {
            start = sunday
        }
        guard let end = gregorian.date(byAdding: .day, value: chag.length - 1, to: start) else { return nil }
        return Occurrence(chag: chag, start: start, end: end)
    }

    /// Every chag that touches the days `from`...`through`, in date order.
    static func occurrences(
        from: Date, through: Date,
        hebrew: Calendar = HebrewParshaService.hebrew, gregorian: Calendar = HebrewParshaService.gregorian
    ) -> [Occurrence] {
        let first = gregorian.startOfDay(for: from)
        let last = gregorian.startOfDay(for: through)
        guard let startYear = hebrew.dateComponents([.year], from: first).year,
              let endYear = hebrew.dateComponents([.year], from: last).year else { return [] }
        var found: [Occurrence] = []
        for year in startYear...max(startYear, endYear) {
            for chag in all {
                if let occurrence = occurrence(of: chag.key, inHebrewYear: year, hebrew: hebrew, gregorian: gregorian),
                   occurrence.overlaps(from: first, through: last) {
                    found.append(occurrence)
                }
            }
        }
        return found.sorted { $0.start < $1.start }
    }

    /// `key`'s next occurrence that hasn't ended by `date`.
    static func next(
        _ key: String, onOrAfter date: Date,
        hebrew: Calendar = HebrewParshaService.hebrew, gregorian: Calendar = HebrewParshaService.gregorian
    ) -> Occurrence? {
        let day = gregorian.startOfDay(for: date)
        guard let year = hebrew.dateComponents([.year], from: day).year else { return nil }
        for candidate in [year, year + 1] {
            if let occurrence = occurrence(of: key, inHebrewYear: candidate, hebrew: hebrew, gregorian: gregorian),
               occurrence.end >= day {
                return occurrence
            }
        }
        return nil
    }

    /// The days of `from`...`through` that are Rosh Chodesh: the first of a
    /// month, and the thirtieth of a thirty-day month (the first of two days).
    /// 1 Tishrei is Rosh Hashanah, a chag of its own, so it is left out.
    static func roshChodeshDays(
        from: Date, through: Date,
        hebrew: Calendar = HebrewParshaService.hebrew, gregorian: Calendar = HebrewParshaService.gregorian
    ) -> [(day: Date, month: String)] {
        var result: [(day: Date, month: String)] = []
        var day = gregorian.startOfDay(for: from)
        let last = gregorian.startOfDay(for: through)
        while day <= last {
            let parts = hebrew.dateComponents([.year, .month, .day], from: day)
            if let month = parts.month, let dayOfMonth = parts.day,
               dayOfMonth == 1 || dayOfMonth == 30, !(month == 1 && dayOfMonth == 1),
               let next = gregorian.date(byAdding: .day, value: dayOfMonth == 30 ? 1 : 0, to: day),
               let name = HebrewDateText.hebrewDate(for: next, hebrew: hebrew)?.split(separator: " ").dropFirst()
                .joined(separator: " ") {
                result.append((day, name))
            }
            guard let following = gregorian.date(byAdding: .day, value: 1, to: day) else { break }
            day = following
        }
        return result
    }
}
