//
//  UpNextPlanner+Lead.swift
//  Cosmic Daybook
//
//  Who goes first (Settings › Up next › How it plans, step 2): the rules
//  `leads` reads in the order Danny drags them, and the safety limit that
//  holds whatever the order. With the standard settings only Longest and
//  A strand untouched count, in that order, as before the settings existed.
//

import Foundation

nonisolated extension UpNextPlanner {

    /// Safety limit: she has gone `childLimitDays` school days or more
    /// without any lesson, so she leads whatever the order. While Longest is
    /// first this changes nothing: it orders children the same way.
    func pastChildLimit(_ lastAny: Date, on date: Date) -> Bool {
        guard input.settings.childLimitOn else { return false }
        return days.filter { $0 > lastAny && $0 < date }.count >= input.settings.childLimitDays
    }

    /// Whether a lead rule (other than Longest) holds for her today.
    func leadRule(_ rule: UpNextLeadRule, _ child: String, options: [String: [Candidate]], on date: Date) -> Bool {
        let mine = options[child] ?? []
        switch rule {
        case .longest:
            return false
        case .untouchedStrand:
            return mine.contains { wait($0, on: date) >= week }
        case .missesAhead:
            return days.contains { $0 > date && (input.absent[$0] ?? []).contains(child) }
        case .momentum:
            return mine.contains { option in
                guard mode(option.subject) == .inOrder, let strand = input.lessons[option.lessonID]?.strand,
                      !(strandDays[child]?[strand] ?? []).isEmpty else { return false }
                return wait(option, on: date) <= Self.aboutAsLong
            }
        case .variety:
            guard let yesterday = days.last(where: { $0 < date }) else { return false }
            let had = Set((subjectDays[child] ?? [:]).filter { $0.value.contains(yesterday) }.keys)
            return mine.contains { !had.contains($0.subject) }
        }
    }
}
