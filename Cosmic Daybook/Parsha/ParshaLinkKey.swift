// ParshaLinkKey.swift
// What a parsha connection's key names: a parsha (one of the 54, or a
// combined week) or a chag from `ChagCalendar`, with its name, its Hebrew
// name, when it comes round, and its place in the year for sorting.

import Foundation

enum ParshaLinkKey {

    /// The kind `key` names, nil for a key that is neither a parsha nor a chag.
    static func kind(of key: String) -> CDParshaConnection.Kind? {
        if HebrewParshaService.pickerKeys.contains(key) { return .parsha }
        if ChagCalendar.isChagKey(key) { return .chag }
        return nil
    }

    /// The key a guide or Claude means by `text`: a key itself ("miketz",
    /// "tu-bishvat"), or a name as the app shows it ("Miketz", "Tu BiShvat",
    /// "Vayakhel-Pekudei"), ignoring capitals, accents, spaces and dashes.
    /// Nil when nothing matches.
    static func resolve(_ text: String) -> String? {
        let key = text.trimmed().lowercased()
        if kind(of: key) != nil { return key }
        let wanted = folded(text)
        guard !wanted.isEmpty else { return nil }
        let all = HebrewParshaService.pickerKeys + ChagCalendar.all.map(\.key)
        return all.first { folded($0) == wanted || folded(name(of: $0)) == wanted }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// "Miketz", "Vayakhel–Pekudei", "Chanukah".
    static func name(of key: String) -> String {
        ChagCalendar.chag(forKey: key)?.name ?? HebrewParshaService.displayName(forKey: key)
    }

    static func hebrewName(of key: String) -> String? {
        ChagCalendar.chag(forKey: key)?.hebrewName ?? HebrewParshaService.hebrewName(forKey: key)
    }

    /// The year from Tishrei: parshiyot in cycle order (Bereishit first),
    /// each chag at the parsha it falls near. For sorting a lesson's links.
    static func order(of key: String) -> Int {
        if let index = HebrewParshaService.pickerKeys.firstIndex(of: key) { return index * 10 }
        let chagPlaces = [
            "rosh-hashanah": -30, "yom-kippur": -20, "sukkot": -15, "simchat-torah": -5,
            "chanukah": 95, "tu-bishvat": 165, "purim": 215, "pesach": 245,
            "lag-baomer": 315, "shavuot": 345, "tisha-bav": 455
        ]
        return chagPlaces[key] ?? 10_000
    }

    /// The first day `key` next comes round on or after `date`: its Shabbat
    /// for a parsha (or a week it shares with its pair), its first day for a
    /// chag. Nil when the calendar can't say.
    static func nextDate(of key: String, onOrAfter date: Date) -> Date? {
        if let occurrence = ChagCalendar.next(key, onOrAfter: date) { return occurrence.start }
        let day = HebrewParshaService.gregorian.startOfDay(for: date)
        for probe in [date, HebrewParshaService.gregorian.date(byAdding: .day, value: 370, to: date) ?? date] {
            let found = HebrewParshaService.parshaYearList(on: probe).first {
                $0.date >= day && $0.parshaKey.map { HebrewParshaService.tag(key, matches: $0) } == true
            }
            if let found { return found.date }
        }
        return nil
    }

    /// "Dec", "Dec–Jan": the month or months `key` next comes round in.
    static func season(of key: String, from date: Date = Date()) -> String? {
        let gregorian = HebrewParshaService.gregorian
        if let occurrence = ChagCalendar.next(key, onOrAfter: date) {
            return monthSpan(occurrence.start, occurrence.end, gregorian)
        }
        return nextDate(of: key, onOrAfter: date).map { monthSpan($0, $0, gregorian) }
    }

    private static func monthSpan(_ start: Date, _ end: Date, _ calendar: Calendar) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated)
        let first = start.formatted(style)
        let last = end.formatted(style)
        return first == last ? first : "\(first)–\(last)"
    }
}
