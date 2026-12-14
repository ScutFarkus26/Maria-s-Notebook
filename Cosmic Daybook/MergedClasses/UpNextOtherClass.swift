// UpNextOtherClass.swift
// The Merged classes add-on's rules as Up next's engine reads them
// (`UpNextInput.otherClass`), filled by `UpNextLoader` from
// `MergedClassesAddOn.resolved` and `MergedClassesWindows`.

import Foundation

/// What the Merged classes add-on asks of Up next for the other class
/// (plan "Merged classes add-on"): their subjects, the size of a small
/// group, and how many groups the teacher's time with them holds each day.
nonisolated struct UpNextOtherClass: Sendable, Hashable {
    var subjects: Set<UpNextSubject>
    var groupSize: Int
    /// day → how many small groups the teacher's time with them holds. A
    /// day missing here has no time with them: none of them is planned.
    var capacity: [Date: Int]
    /// day → the half the first time with them starts in.
    var half: [Date: UpNextHalf]
    /// Upper children (upper-cased ids) who may join a lesson in the time.
    var joinsSometimes: Set<String>
}
