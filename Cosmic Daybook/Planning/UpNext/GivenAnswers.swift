//
//  GivenAnswers.swift
//  Cosmic Daybook
//
//  What the Given sheet holds while it is open (`GivenSheet`), apart from
//  the view: each child's outcome, the Practice, Follow-up and Mastered
//  chips, the follow-up work's "What to do" line, the answers to earlier
//  practice and the note. Kept here so the defaults (Had it, Absent from
//  attendance, Practice and Follow-up off), the rule that a child may have
//  Practice and Follow-up both (Danny, 2026-12-10), each follow-up marked
//  "You set it" or "She chose", and the big-group line are tested without
//  drawing the sheet.
//

import CoreData
import Foundation

/// A piece of earlier open practice on the strand, shown under a child.
struct UpNextEarlierPractice: Identifiable, Hashable {
    var id: String { workObjectID.uriRepresentation().absoluteString }
    let workObjectID: NSManagedObjectID
    /// The lesson it practices, or the work's own title.
    let title: String
}

struct GivenAnswers: Equatable {
    /// child id (a student id string) → outcome.
    var outcomes: [String: LessonOutcome] = [:]
    /// Children with Practice: one practice work item each.
    var practising: Set<String> = []
    /// Children with Follow-up: one follow-up work item each, titled from
    /// `followUpTitle`. A child may be in `practising` too.
    var followUp: Set<String> = []
    /// Children whose follow-up she chose herself ("She chose"); the rest
    /// the guide set ("You set it").
    var childChose: Set<String> = []
    var mastered: Set<String> = []
    /// The follow-up work's "What to do" line, one for every child with
    /// Follow-up; blank gives "Follow up: <lesson>".
    var followUpTitle = ""
    /// `UpNextEarlierPractice.id` → answer.
    var earlierPractice: [String: PracticeAnswer] = [:]
    /// The group note, at the top of the sheet.
    var note = ""
    /// Got it (the default) or Shaky, for a child who took part.
    var understanding: [String: LessonUnderstanding] = [:]
    /// Each child's own "What to do" line on her practice and follow-up.
    var practiceTitles: [String: String] = [:]
    var followUpTitles: [String: String] = [:]
    /// Work that must be done before her next lesson (off by default).
    var neededFirstPractice: Set<String> = []
    var neededFirstFollowUp: Set<String> = []
    /// A note about one child.
    var childNotes: [String: String] = [:]
    /// Why a child wasn't ready.
    var notReadyWhy: [String: NotReadyReason] = [:]
    /// Children added with "+ Someone joined".
    var joined: Set<String> = []
    /// Children whose follow-up is one piece of work done together.
    var together: Set<String> = []

    init() {}

    /// Everyone Had it, except the children attendance marks absent.
    init(_ children: [UpNextRecordChild]) {
        for child in children {
            outcomes[child.id] = child.isAbsent ? .absent : .hadIt
        }
    }

    /// The Day chip moved: a child absent only on the day left goes back to
    /// Had it, and one absent only on the day chosen becomes Absent (losing
    /// her chips). Answers the guide gave by hand otherwise stay.
    mutating func switchDay(toOther onOtherDay: Bool, _ children: [UpNextRecordChild]) {
        for child in children where child.isAbsent != child.isAbsentOnOtherDay {
            let absentNow = onOtherDay ? child.isAbsentOnOtherDay : child.isAbsent
            if absentNow {
                outcomes[child.id] = .absent
                practising.remove(child.id)
                followUp.remove(child.id)
                childChose.remove(child.id)
                mastered.remove(child.id)
            } else if outcomes[child.id] == .absent {
                outcomes[child.id] = .hadIt
            }
        }
    }

    func outcome(of child: UpNextRecordChild) -> LessonOutcome {
        outcomes[child.id] ?? (child.isAbsent ? .absent : .hadIt)
    }

    /// Whether a child carries a chip or an answer that sets her apart in a big group.
    func isMarked(_ child: UpNextRecordChild) -> Bool {
        practising.contains(child.id) || followUp.contains(child.id) || mastered.contains(child.id)
            || child.earlierPractice.contains { earlierPractice[$0.id] != nil }
    }

    func anyoneHadIt(_ children: [UpNextRecordChild]) -> Bool {
        children.contains { outcome(of: $0).isRecorded }
    }

    // MARK: - Practice and Follow-up

    /// Whether she had it with Practice (the chip counts only while she had it).
    func hasPractice(_ child: UpNextRecordChild) -> Bool {
        outcome(of: child).isRecorded && practising.contains(child.id)
    }

    /// Whether she had it with Follow-up.
    func hasFollowUp(_ child: UpNextRecordChild) -> Bool {
        outcome(of: child).isRecorded && followUp.contains(child.id)
    }

    /// Practice on or off for one child. Her Follow-up stays as it is.
    mutating func setPractice(_ on: Bool, for id: String) {
        if on { practising.insert(id) } else { practising.remove(id) }
    }

    /// Follow-up on or off for one child. Her Practice stays as it is. On
    /// starts as "She chose" (Danny's default); off forgets it.
    mutating func setFollowUp(_ on: Bool, for id: String) {
        if on {
            if !followUp.contains(id) { childChose.insert(id) }
            followUp.insert(id)
            // The Everyone follow-up line fills her line when she has none.
            if (followUpTitles[id] ?? "").isEmpty, !followUpTitle.isEmpty {
                followUpTitles[id] = followUpTitle
            }
        } else {
            followUp.remove(id)
            childChose.remove(id)
            together.remove(id)
        }
    }

    /// Got it unless she was marked Shaky.
    func understanding(of id: String) -> LessonUnderstanding { understanding[id] ?? .gotIt }

    /// On a lesson already given (wrap-up's Add Work…), the children already
    /// marked Shaky on it, so the sheet starts as it was answered and Done
    /// doesn't clear them by default. Empty for a lesson not given yet.
    static func shakyAlready(
        on plan: CDLessonAssignment, children: [UpNextRecordChild], ledger: UpNextLedger,
        in context: NSManagedObjectContext
    ) -> [String: LessonUnderstanding] {
        guard plan.isPresented, let lessonID = plan.lesson?.id?.uuidString.uppercased() else { return [:] }
        let ledger = ledger.withRecords(in: context)
        var result: [String: LessonUnderstanding] = [:]
        for child in children where ledger.shaky(for: child.id)[lessonID] != nil {
            result[child.id] = .shaky
        }
        return result
    }

    /// Whether anyone with a follow-up could share it ("Follow-up together").
    func canFollowUpTogether(_ children: [UpNextRecordChild]) -> Bool {
        children.filter(hasFollowUp).count > 1
    }

    /// "She chose" (true) or "You set it" (false) for one child's follow-up.
    mutating func setChildChose(_ chose: Bool, for id: String) {
        if chose { childChose.insert(id) } else { childChose.remove(id) }
    }

    /// Whether anyone who had it has Follow-up: the sheet then asks what to do.
    func anyoneFollowUp(_ children: [UpNextRecordChild]) -> Bool {
        children.contains(where: hasFollowUp)
    }

    // MARK: - Everyone

    /// Sets every child who is here (not absent) to `outcome`; absent ones stay absent.
    mutating func setEveryone(_ outcome: LessonOutcome, _ children: [UpNextRecordChild]) {
        for child in children where self.outcome(of: child) != .absent {
            outcomes[child.id] = outcome
        }
    }

    func everyonePractising(_ children: [UpNextRecordChild]) -> Bool {
        let here = children.filter { outcome(of: $0).isRecorded }
        return !here.isEmpty && here.allSatisfy { practising.contains($0.id) }
    }

    /// Practice for everyone who had it, or for nobody.
    mutating func setEveryonePractising(_ on: Bool, _ children: [UpNextRecordChild]) {
        for child in children where outcome(of: child).isRecorded {
            setPractice(on, for: child.id)
        }
    }

    func everyoneFollowUp(_ children: [UpNextRecordChild]) -> Bool {
        let here = children.filter { outcome(of: $0).isRecorded }
        return !here.isEmpty && here.allSatisfy { followUp.contains($0.id) }
    }

    /// Follow-up for everyone who had it, or for nobody.
    mutating func setEveryoneFollowUp(_ on: Bool, _ children: [UpNextRecordChild]) {
        for child in children where outcome(of: child).isRecorded {
            setFollowUp(on, for: child.id)
        }
    }

    /// The Everyone row's follow-up line (Danny, 2026-12-14): typed once, it
    /// fills the line of every child with Follow-up whose line is blank or
    /// still matches what the Everyone line said before. A child's line
    /// changed by hand to differ keeps her own words.
    mutating func setEveryoneFollowUpTitle(_ text: String, _ children: [UpNextRecordChild]) {
        let before = followUpTitle
        for child in children where followUp.contains(child.id) {
            let hers = followUpTitles[child.id] ?? ""
            if hers.isEmpty || hers == before { followUpTitles[child.id] = text }
        }
        followUpTitle = text
    }

    /// "Everyone had it · 17 here, 1 absent", then how many have Practice
    /// or Follow-up ("· 2 practice, 1 follow-up"), who are listed below it.
    func bigGroupLine(_ children: [UpNextRecordChild]) -> String {
        let absent = children.filter { outcome(of: $0) == .absent }.count
        let notReady = children.filter { outcome(of: $0) == .notReady }.count
        let here = children.count - absent
        var line = notReady == 0 ? "Everyone took part" : "\(here - notReady) took part"
        line += " · \(here) here"
        if absent > 0 { line += ", \(absent) away" }
        if notReady > 0 { line += ", \(notReady) not ready" }
        let practice: Int = children.filter(hasPractice).count
        let followUp: Int = children.filter(hasFollowUp).count
        var work: [String] = []
        if practice > 0 { work.append("\(practice) practice") }
        if followUp > 0 { work.append("\(followUp) follow-up") }
        if !work.isEmpty { line += " · " + work.joined(separator: ", ") }
        return line
    }

    // MARK: - Done

    /// What Done sends to `UpNextTodayModel.record`.
    func recording(_ children: [UpNextRecordChild], on day: Date?) -> UpNextRecording {
        var recording = UpNextRecording(day: day, note: note)
        let practices = Dictionary(
            children.flatMap(\.earlierPractice).map { ($0.id, $0.workObjectID) },
            uniquingKeysWith: { first, _ in first }
        )
        for child in children {
            let outcome = outcome(of: child)
            let practice = outcome == .hadIt && practising.contains(child.id)
            let followsUp = outcome == .hadIt && followUp.contains(child.id)
            recording.outcomes[child.id] = if practice {
                .practising
            } else if followsUp {
                .followUp
            } else {
                outcome
            }
            // Practice and Follow-up both: her outcome says Practising, and
            // the follow-up work comes as well.
            if practice && followsUp { recording.alsoFollowUp.insert(child.id) }
            if followsUp && childChose.contains(child.id) { recording.childChose.insert(child.id) }
            if outcome.isRecorded, mastered.contains(child.id) { recording.mastered.insert(child.id) }
        }
        if anyoneFollowUp(children) { recording.followUpTitle = followUpTitle.trimmed() }
        recording.flow = flow(children)
        for (id, answer) in earlierPractice {
            if let objectID = practices[id] { recording.earlierPractice[objectID] = answer }
        }
        return recording
    }
}

extension GivenAnswers {

    /// The newer answers, by student id, for the recorder.
    func flow(_ children: [UpNextRecordChild]) -> LessonFlowChoices {
        var flow = LessonFlowChoices()
        for child in children {
            guard let id = UUID(uuidString: child.id) else { continue }
            let outcome = outcome(of: child)
            if outcome == .notReady, let why = notReadyWhy[child.id] { flow.notReadyWhy[id] = why }
            if outcome != .absent, let note = childNotes[child.id]?.trimmed(), !note.isEmpty {
                flow.childNotes[id] = note
            }
            guard outcome.isRecorded else { continue }
            // Got it too, so a Got it clears an older Shaky on the lesson.
            flow.understanding[id] = understanding(of: child.id)
            addWork(of: child, id: id, to: &flow)
            if joined.contains(child.id) { flow.joined.append(id) }
        }
        if flow.together.count < 2 { flow.together = [] }
        return flow
    }

    /// Her practice and follow-up lines, Needed first and Together.
    private func addWork(of child: UpNextRecordChild, id: UUID, to flow: inout LessonFlowChoices) {
        if hasPractice(child) {
            flow.practiceTitles[id] = practiceTitles[child.id]?.trimmed()
            if neededFirstPractice.contains(child.id) { flow.neededFirstPractice.insert(id) }
        }
        if hasFollowUp(child) {
            flow.followUpTitles[id] = followUpTitles[child.id]?.trimmed()
            if neededFirstFollowUp.contains(child.id) { flow.neededFirstFollowUp.insert(id) }
            if together.contains(child.id) { flow.together.insert(id) }
        }
    }
}
