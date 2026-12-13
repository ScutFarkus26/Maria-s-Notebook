//
//  UpNextRecording.swift
//  Cosmic Daybook
//
//  What Done on the "How did it go?" sheet sends to `UpNextTodayModel.record`
//  (`GivenAnswers.recording`).
//

import CoreData
import Foundation

/// What Done on the Given sheet sends (`GivenAnswers.recording`).
struct UpNextRecording {
    /// The day it was given; nil records it on the sheet's own day (`UpNextGiven.day`).
    var day: Date?
    /// child (a student id string) → her outcome.
    var outcomes: [String: LessonOutcome] = [:]
    var mastered: Set<String> = []
    var earlierPractice: [NSManagedObjectID: PracticeAnswer] = [:]
    /// The follow-up work's title (the sheet's "What to do" line); blank
    /// gives "Follow up: <lesson>".
    var followUpTitle = ""
    /// Children with Practising who have follow-up work too.
    var alsoFollowUp: Set<String> = []
    /// Children whose follow-up work she chose herself ("She chose").
    var childChose: Set<String> = []
    /// Saved as a quick note tagged "to fill in" (`QuickNote`), which the
    /// 3:45 end-of-day chat picks up.
    var note = ""
    /// The "How did it go?" sheet's newer answers.
    var flow = LessonFlowChoices()
}
