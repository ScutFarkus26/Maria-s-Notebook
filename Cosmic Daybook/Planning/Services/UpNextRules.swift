//
//  UpNextRules.swift
//  Cosmic Daybook
//
//  The rules of Settings › Up next › How it plans (plan "Up next rules in
//  Settings"): who goes first, and how the settings are saved. Every
//  standard value plans exactly as Up next did before the settings existed
//  (`UpNextParityTests`); a setting missing from what was saved reads its
//  standard value, so older saved settings and older builds both still work.
//

import Foundation

/// One rule for who goes first (step 2), in the order Danny drags them.
nonisolated enum UpNextLeadRule: String, Sendable, Codable, Hashable, CaseIterable, Identifiable {
    /// Longest without any lesson: always on.
    case longest
    /// A strand of hers untouched for `untouchedSchoolDays`.
    case untouchedStrand
    /// She is out on a school day ahead (lessons she'll miss).
    case missesAhead
    /// One of her lessons today keeps a strand moving (she had the lesson before it recently).
    case momentum
    /// One of her lessons today is in a different subject from her last school day's.
    case variety

    var id: String { rawValue }

    /// Today's order before the settings existed.
    static let standardOrder: [UpNextLeadRule] = [.longest, .untouchedStrand, .missesAhead, .momentum, .variety]
    /// Off unless the teacher turns it on.
    static let standardOff: Set<UpNextLeadRule> = [.missesAhead]
    /// Always on, with no switch (plan "Up next in three layers", Danny
    /// 2026-12-13: so nothing stalls). A saved switch that turned one off is ignored.
    static let builtIn: Set<UpNextLeadRule> = [.longest, .momentum, .variety]

    var title: String {
        switch self {
        case .longest: "Longest without any lesson"
        case .untouchedStrand: "A strand untouched for"
        case .missesAhead: "Lessons she'll miss"
        case .momentum: "Keep a strand moving"
        case .variety: "Variety"
        }
    }

    var detail: String {
        switch self {
        case .longest: "always on"
        case .untouchedStrand: "school days (the weekly check)"
        case .missesAhead: "she's out later this week"
        case .momentum: "she had the lesson before it recently"
        case .variety: "a different subject from her last school day"
        }
    }
}

nonisolated extension UpNextSettings {

    /// Whether a lead rule counts (the built-in ones always do).
    func isOn(_ rule: UpNextLeadRule) -> Bool { UpNextLeadRule.builtIn.contains(rule) || !leadRulesOff.contains(rule) }

    /// Every lead rule in Danny's order, switched off or not; each appears once.
    var fullLeadOrder: [UpNextLeadRule] {
        var order: [UpNextLeadRule] = []
        for rule in leadOrder + UpNextLeadRule.standardOrder where !order.contains(rule) { order.append(rule) }
        return order
    }

    /// The lead rules that count, top first.
    var activeLeadOrder: [UpNextLeadRule] { fullLeadOrder.filter(isOn) }

    /// The weekly check as time: five school days read as a calendar week,
    /// as the planner always measured it.
    var untouchedInterval: TimeInterval { Double(max(1, untouchedSchoolDays)) * 7 / 5 * 86_400 }

    /// Every value within the range its control offers.
    func clamped() -> UpNextSettings {
        var copy = self
        func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
            min(max(value, range.lowerBound), range.upperBound)
        }
        copy.untouchedSchoolDays = clamp(untouchedSchoolDays, 1...20)
        copy.childLimitDays = clamp(childLimitDays, 1...10)
        copy.strandLimitWeeks = clamp(strandLimitWeeks, 1...8)
        copy.checkInWeeks = clamp(checkInWeeks, 0...26)
        copy.leadRulesOff.subtract(UpNextLeadRule.builtIn)
        copy.practiceStaleDays = clamp(practiceStaleDays, 1...30)
        copy.bestGroupFrom = clamp(bestGroupFrom, 1...12)
        copy.bigGroupShare = clamp(bigGroupShare, 10...100)
        copy.groupWaitsDays = clamp(groupWaitsDays, 0...5)
        copy.adolescentStart = clamp(adolescentStart, 6 * 60...17 * 60)
        copy.adolescentLength = clamp(adolescentLength, 10...180)
        if copy.adolescentSubjects.isEmpty { copy.adolescentSubjects = UpNextSubject.adolescentSubjects }
        return copy
    }
}

// MARK: - Saving

extension UpNextSettings: Codable {
    enum CodingKeys: String, CodingKey {
        case largestGroup, waitForGroupDays, postpones, notReadyFlag, modes
        case leadOrder, leadRulesOff, untouchedSchoolDays, childLimitOn, childLimitDays, strandLimitOn
        case strandLimitWeeks, practiceFirst, practiceStaleDays, usePrerequisites, bestGroupFrom, bigGroupShare
        case onePerHalf, secondOtherSubject, warnTwoInHalf, groupWaitsDays, adolescentSubjects
        case adolescentStart, adolescentLength, adolescentDays, checkInWeeks
    }

    /// Any setting missing reads its standard value, and an unknown lead
    /// rule (from a newer build) is skipped.
    nonisolated init(from decoder: any Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into target: inout T) {
            if let value = try? values.decodeIfPresent(T.self, forKey: key) { target = value }
        }
        read(.largestGroup, into: &largestGroup)
        read(.waitForGroupDays, into: &waitForGroupDays)
        read(.postpones, into: &postpones)
        read(.notReadyFlag, into: &notReadyFlag)
        read(.modes, into: &modes)
        if let raw = try? values.decodeIfPresent([String].self, forKey: .leadOrder) {
            leadOrder = raw.compactMap(UpNextLeadRule.init(rawValue:))
        }
        if let raw = try? values.decodeIfPresent([String].self, forKey: .leadRulesOff) {
            leadRulesOff = Set(raw.compactMap(UpNextLeadRule.init(rawValue:))).subtracting(UpNextLeadRule.builtIn)
        }
        read(.untouchedSchoolDays, into: &untouchedSchoolDays)
        read(.childLimitOn, into: &childLimitOn)
        read(.childLimitDays, into: &childLimitDays)
        // strandLimitOn is no longer read: the strand limit is built in.
        read(.strandLimitWeeks, into: &strandLimitWeeks)
        read(.practiceFirst, into: &practiceFirst)
        read(.practiceStaleDays, into: &practiceStaleDays)
        read(.usePrerequisites, into: &usePrerequisites)
        read(.bestGroupFrom, into: &bestGroupFrom)
        read(.bigGroupShare, into: &bigGroupShare)
        read(.onePerHalf, into: &onePerHalf)
        read(.secondOtherSubject, into: &secondOtherSubject)
        read(.warnTwoInHalf, into: &warnTwoInHalf)
        read(.groupWaitsDays, into: &groupWaitsDays)
        if let raw = try? values.decodeIfPresent([String].self, forKey: .adolescentSubjects) {
            let subjects = Set(raw.compactMap(UpNextSubject.init(rawValue:)))
            if !subjects.isEmpty { adolescentSubjects = subjects }
        }
        read(.adolescentStart, into: &adolescentStart)
        read(.adolescentLength, into: &adolescentLength)
        read(.adolescentDays, into: &adolescentDays)
        read(.checkInWeeks, into: &checkInWeeks)
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(largestGroup, forKey: .largestGroup)
        try values.encode(waitForGroupDays, forKey: .waitForGroupDays)
        try values.encode(postpones, forKey: .postpones)
        try values.encode(notReadyFlag, forKey: .notReadyFlag)
        try values.encode(modes, forKey: .modes)
        try values.encode(leadOrder.map(\.rawValue), forKey: .leadOrder)
        // The built-ins are never written as off, so an older build plans them too.
        try values.encode(leadRulesOff.subtracting(UpNextLeadRule.builtIn).map(\.rawValue).sorted(), forKey: .leadRulesOff)
        try values.encode(untouchedSchoolDays, forKey: .untouchedSchoolDays)
        try values.encode(childLimitOn, forKey: .childLimitOn)
        try values.encode(childLimitDays, forKey: .childLimitDays)
        // Written as on for older builds, which still read the switch.
        try values.encode(true, forKey: .strandLimitOn)
        try values.encode(strandLimitWeeks, forKey: .strandLimitWeeks)
        try values.encode(practiceFirst, forKey: .practiceFirst)
        try values.encode(practiceStaleDays, forKey: .practiceStaleDays)
        try values.encode(usePrerequisites, forKey: .usePrerequisites)
        try values.encode(bestGroupFrom, forKey: .bestGroupFrom)
        try values.encode(bigGroupShare, forKey: .bigGroupShare)
        try values.encode(onePerHalf, forKey: .onePerHalf)
        try values.encode(secondOtherSubject, forKey: .secondOtherSubject)
        try values.encode(warnTwoInHalf, forKey: .warnTwoInHalf)
        try values.encode(groupWaitsDays, forKey: .groupWaitsDays)
        try values.encode(adolescentSubjects.map(\.rawValue).sorted(), forKey: .adolescentSubjects)
        try values.encode(adolescentStart, forKey: .adolescentStart)
        try values.encode(adolescentLength, forKey: .adolescentLength)
        try values.encode(adolescentDays, forKey: .adolescentDays)
        try values.encode(checkInWeeks, forKey: .checkInWeeks)
    }
}
