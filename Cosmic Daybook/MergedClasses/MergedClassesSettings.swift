// MergedClassesSettings.swift
// What the Merged classes add-on holds (Settings › Add-ons): the other
// class, the teacher's own times with them, the subjects Up next plans for
// them, the lesson group size, and the upper children who join sometimes.
// One JSON value in iCloud key-value storage (`MergedClassesFlags.settingsKey`);
// no Core Data schema change. A missing field reads its default, and an
// unknown value is skipped, so an older or newer build's JSON still reads.

import Foundation

nonisolated struct MergedClassesSettings: Codable, Sendable, Equatable {

    /// One weekly time the teacher spends with the other class.
    nonisolated struct Time: Codable, Sendable, Hashable, Identifiable {
        var id: UUID = UUID()
        /// A `Weekday` raw value ("Tuesday").
        var weekday: String
        /// Minutes after midnight.
        var start: Int
        /// Minutes.
        var length: Int

        var end: Int { start + length }

        static let startRange = 6 * 60...17 * 60
        static let lengthRange = 10...180

        init(id: UUID = UUID(), weekday: String, start: Int, length: Int) {
            self.id = id
            self.weekday = weekday
            self.start = min(max(start, Self.startRange.lowerBound), Self.startRange.upperBound)
            self.length = min(max(length, Self.lengthRange.lowerBound), Self.lengthRange.upperBound)
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                id: (try? values.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID(),
                weekday: try values.decode(String.self, forKey: .weekday),
                start: try values.decode(Int.self, forKey: .start),
                length: try values.decode(Int.self, forKey: .length)
            )
        }
    }

    static let currentVersion = 1
    /// The lesson group size's range.
    static let groupSizeRange = 2...6
    /// A time with the other class holds one small group per this many minutes.
    static let minutesPerGroup = 15
    /// School days in order, as `Weekday` raw values.
    static let schoolWeekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"]
    private static let allWeekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    var version = Self.currentVersion
    /// The other class: a `CDStudent.Level` raw value, never "Upper".
    var otherLevel: String = CDStudent.Level.adolescent.rawValue
    var times: [Time] = []
    var subjects: Set<UpNextSubject> = UpNextSubject.adolescentSubjects
    var groupSize = 3
    /// Upper children (upper-cased ids) who sometimes join a lesson in the time.
    var joinsSometimes: Set<String> = []

    static let standard = MergedClassesSettings()

    init() {}

    // MARK: Reading

    var level: CDStudent.Level {
        let level = CDStudent.Level(rawValue: otherLevel) ?? .adolescent
        return level == .upper ? .adolescent : level
    }

    var hasTimes: Bool { !times.isEmpty }

    /// The times on `weekday` (a `Weekday` raw value), earliest first.
    func times(on weekday: String) -> [Time] {
        times.filter { $0.weekday == weekday }.sorted { $0.start < $1.start }
    }

    /// The times on the day `date` falls on in `calendar`.
    func times(onDay date: Date, calendar: Calendar) -> [Time] {
        guard let weekday = Self.weekday(of: date, calendar: calendar) else { return [] }
        return times(on: weekday)
    }

    /// "With the adolescents": the block's title on Today and in Up next.
    var blockTitle: String {
        switch level {
        case .lower: return "With the lower elementary children"
        case .upper, .adolescent: return "With the adolescents"
        }
    }

    /// "10:15–11:00".
    static func rangeText(_ time: Time) -> String {
        clock(time.start) + "–" + clock(time.end)
    }

    /// How many small groups `minutes` hold: one per `minutesPerGroup`, at least one.
    static func capacity(minutes: Int) -> Int {
        max(1, minutes / minutesPerGroup)
    }

    /// `children` split into groups of about `groupSize`, as even as they
    /// come, at most `limit` groups (7 → 4 + 3, 5 → 3 + 2, 4 → 4, 6 → 3 + 3).
    func groups<Child>(_ children: [Child], limit: Int = .max) -> [[Child]] {
        guard !children.isEmpty, limit > 0 else { return [] }
        let size = min(max(groupSize, Self.groupSizeRange.lowerBound), Self.groupSizeRange.upperBound)
        let wanted = max(1, Int((Double(children.count) / Double(size)).rounded()))
        let count = min(wanted, limit, children.count)
        let base = children.count / count
        let extra = children.count % count
        var result: [[Child]] = []
        var index = 0
        for group in 0..<count {
            let take = base + (group < extra ? 1 : 0)
            result.append(Array(children[index..<index + take]))
            index += take
        }
        return result
    }

    /// The other class split into groups of about `groupSize` (at most
    /// `limit`), then each joiner added to the smallest group so far: a group
    /// always has one of the other class, never joiners alone.
    func groups<Child>(_ others: [Child], joiners: [Child], limit: Int = .max) -> [[Child]] {
        var result = groups(others, limit: limit)
        guard !result.isEmpty else { return [] }
        for joiner in joiners {
            let smallest = result.indices.min { result[$0].count < result[$1].count } ?? 0
            result[smallest].append(joiner)
        }
        return result
    }

    /// What older builds read in Up next's `UpNext.rules`: the days of the
    /// times in school-week order, the first time's start and length, and
    /// the subjects. Nil without a time.
    var legacyMirror: LegacyMirror? {
        let ordered = times.sorted {
            (Self.order($0.weekday), $0.start) < (Self.order($1.weekday), $1.start)
        }
        guard let first = ordered.first else { return nil }
        let days = Self.schoolWeekdays.filter { day in times.contains { $0.weekday == day } }
        return LegacyMirror(days: days, start: first.start, length: first.length, subjects: subjects)
    }

    /// The four `UpNextSettings.adolescent*` values older builds read.
    nonisolated struct LegacyMirror: Sendable, Equatable {
        var days: [String]
        var start: Int
        var length: Int
        var subjects: Set<UpNextSubject>
    }

    // MARK: Weekdays (raw values, so nothing here needs the main actor)

    static func weekday(of date: Date, calendar: Calendar) -> String? {
        let number = calendar.component(.weekday, from: date)
        guard (1...7).contains(number) else { return nil }
        return allWeekdays[number - 1]
    }

    static func order(_ weekday: String) -> Int {
        allWeekdays.firstIndex(of: weekday) ?? 99
    }

    static func shortName(_ weekday: String) -> String { String(weekday.prefix(3)) }

    static func clock(_ minute: Int) -> String {
        let hour = (minute / 60) % 24
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d", hour12, minute % 60)
    }

    // MARK: Codable (tolerant)

    nonisolated private enum CodingKeys: String, CodingKey {
        case version, otherLevel, times, subjects, groupSize, joinsSometimes
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? values.decodeIfPresent(Int.self, forKey: .version)) ?? Self.currentVersion
        if let raw = try? values.decodeIfPresent(String.self, forKey: .otherLevel),
           let level = CDStudent.Level(rawValue: raw), level != .upper {
            otherLevel = raw
        }
        if let raw = try? values.decodeIfPresent([Time].self, forKey: .times) {
            times = raw.filter { Self.allWeekdays.contains($0.weekday) }
        }
        if let raw = try? values.decodeIfPresent([String].self, forKey: .subjects) {
            let read = Set(raw.compactMap(UpNextSubject.init(rawValue:)))
            if !read.isEmpty { subjects = read }
        }
        if let size = try? values.decodeIfPresent(Int.self, forKey: .groupSize) {
            groupSize = min(max(size, Self.groupSizeRange.lowerBound), Self.groupSizeRange.upperBound)
        }
        if let raw = try? values.decodeIfPresent([String].self, forKey: .joinsSometimes) {
            joinsSometimes = Set(raw.map { $0.uppercased() })
        }
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version, forKey: .version)
        try values.encode(otherLevel, forKey: .otherLevel)
        try values.encode(times, forKey: .times)
        try values.encode(subjects.map(\.rawValue).sorted(), forKey: .subjects)
        try values.encode(groupSize, forKey: .groupSize)
        try values.encode(joinsSometimes.sorted(), forKey: .joinsSometimes)
    }

    static func decode(_ text: String) -> MergedClassesSettings? {
        try? JSONDecoder().decode(MergedClassesSettings.self, from: Data(text.utf8))
    }

    func encoded() -> String? {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }
}
