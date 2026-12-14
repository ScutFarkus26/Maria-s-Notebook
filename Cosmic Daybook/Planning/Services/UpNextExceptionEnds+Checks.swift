//
//  UpNextExceptionEnds+Checks.swift
//  Cosmic Daybook
//
//  Whether a special case's own end is met, and on which day (plan "Up
//  next in three layers", step 5), from the notebook's own records:
//  - the lesson given: the record's first day for her on or after the day
//    the case was added;
//  - mastered: her mastery mark's day (one with no date, the day before today);
//  - the work finished: the work closed, or her part of it done;
//  - back in school: attendance shows her here on a day the case holds,
//    after the day it was added (here all day, or in the half she was out);
//  - her practice caught up: none of her open practice (in the subject,
//    when the case names one) is stale (How it plans, step 3);
//  - caught up: in each of her strands (in the subject) that two or more
//    classmates share, she is at least as far as more than half of them.
//

import CoreData
import Foundation

extension UpNextExceptionEnds.Pass {

    /// The case's own end, if the data shows it met by today.
    func end(of exception: UpNextException) -> UpNextExceptionEnds.End? {
        guard let ends = exception.endsWhen, let child = exception.children.first else { return nil }
        let since = self.since(exception)
        guard since <= today else { return nil }
        let name = names[child.uppercased()] ?? "She"
        if ends == .backInSchool {
            guard let day = backInSchool(exception, child: child, since: since) else { return nil }
            // She is away through the day before she was back.
            let last = max(calendar.date(byAdding: .day, value: -1, to: day) ?? day, since)
            return UpNextExceptionEnds.End(
                last: last, reason: "\(name) was back \(UpNextExceptionEnds.shortDay(day, calendar: calendar))"
            )
        }
        guard let (day, words) = met(ends, of: exception, child: child, name: name, since: since) else { return nil }
        return ended(on: day, since: since, words)
    }

    /// The day the data shows the end met, and the reason's words before the date.
    private func met(
        _ ends: UpNextException.EndsWhen, of exception: UpNextException, child: String, name: String, since: Date
    ) -> (Date, String)? {
        switch ends {
        case .lessonGiven:
            return exception.lessonID.flatMap { lessonID in
                given(child, lessonID: lessonID, since: since).map { ($0, "\(name) had \(lessonName(lessonID))") }
            }
        case .mastered:
            return exception.lessonID.flatMap { lessonID in
                mastered(child, lessonID: lessonID).map { ($0, "\(name) mastered \(lessonName(lessonID))") }
            }
        case .workFinished:
            let day = exception.workID.flatMap { workFinished(child, workID: $0) }
            return day.map { ($0, "\(name) finished her work") }
        case .practiceCaughtUp:
            guard practiceCaughtUp(child, subject: exception.subject) else { return nil }
            return (dayBefore, "\(name)'s practice caught up")
        case .caughtUp:
            return caughtUp(child, subject: exception.subject).map { ($0, "\(name) caught up") }
        case .backInSchool:
            return nil
        }
    }

    /// Ended on `day`, kept between the day it was added and today.
    private func ended(on day: Date, since: Date, _ words: String) -> UpNextExceptionEnds.End {
        let last = min(max(calendar.startOfDay(for: day), since), today)
        return UpNextExceptionEnds.End(
            last: last, reason: words + " " + UpNextExceptionEnds.shortDay(last, calendar: calendar)
        )
    }

    /// The lesson's name, from the line when it is loaded, else the library.
    private func lessonName(_ lessonID: String) -> String {
        if let name = loadedInput?.lessons[lessonID]?.name, !name.isEmpty { return name }
        let lesson = UUID(uuidString: lessonID).flatMap { context.object(CDLesson.self, id: $0) }
        return lesson.map(\.name).flatMap { $0.isEmpty ? nil : $0 } ?? "the lesson"
    }

    // MARK: The record

    /// The first day on or after `since` the record shows her given the
    /// lesson; with only an undated mark, the day before today.
    private func given(_ child: String, lessonID: String, since: Date) -> Date? {
        let record = index.givenByStudent[child]?[lessonID]
            ?? index.givenByStudent[child.uppercased()]?[lessonID.uppercased()]
        guard let record else { return nil }
        if record.days.isEmpty { return dayBefore }
        return record.days.map { calendar.startOfDay(for: $0) }.first { $0 >= since }
    }

    /// The day she was first marked mastered; a mark with no date, the day before today.
    private func mastered(_ child: String, lessonID: String) -> Date? {
        let marks = PresentationRecordIndex.masteryDates(
            lessonID: lessonID, studentIDs: Array(Set([child, child.uppercased()])), in: context
        )
        guard !marks.isEmpty else { return nil }
        return marks.values.compactMap { $0 }.min() ?? dayBefore
    }

    /// The day the work closed, or her part of it was done.
    private func workFinished(_ child: String, workID: String) -> Date? {
        guard let id = UUID(uuidString: workID), let work = context.object(CDWorkModel.self, id: id),
              !work.isDeleted else { return nil }
        let parts = (work.participants?.allObjects as? [CDWorkParticipantEntity]) ?? []
        let mine = parts.first { $0.studentID.caseInsensitiveCompare(child) == .orderedSame }?.completedAt
        if work.isClosed { return work.completedAt ?? mine ?? dayBefore }
        return mine
    }

    /// The first day after `since`, through today, attendance shows her here
    /// on a day the case holds: here at all for one all day, here in the
    /// half it took (not late for the morning, not gone early for the afternoon).
    private func backInSchool(_ exception: UpNextException, child: String, since: Date) -> Date? {
        guard let from = calendar.date(byAdding: .day, value: 1, to: since),
              let through = calendar.date(byAdding: .day, value: 1, to: today), from < through else { return nil }
        let request = CDFetchRequest(CDAttendanceRecord.self)
        request.predicate = NSPredicate(
            format: "studentID ==[c] %@ AND date >= %@ AND date < %@", child, from as NSDate, through as NSDate
        )
        let here: Set<AttendanceStatus> = switch exception.part {
        case .allDay: [.present, .tardy, .leftEarly]
        case .morning: [.present, .leftEarly]
        case .afternoon: [.present, .tardy]
        }
        return context.safeFetch(request).filter { !$0.isDeleted }.deduplicatedPerStudentDay()
            .filter { here.contains($0.status) }
            .compactMap { $0.date.map { calendar.startOfDay(for: $0) } }
            .filter { exception.holds(on: $0, calendar: calendar) }
            .min()
    }

    // MARK: The line

    /// Whether none of her open practice (in `subject`, when given) is stale.
    private func practiceCaughtUp(_ child: String, subject: UpNextSubject?) -> Bool {
        let line = input
        let loader = UpNextLoader(context: context, ledger: ledger, calendar: calendar)
        let stale = loader.stalePractice(
            children: [child], library: UpNextLoader.Library(lessons: line.lessons), today: today,
            days: line.settings.practiceStaleDays
        )
        let mine = stale.first { $0.key.caseInsensitiveCompare(child) == .orderedSame }?.value ?? []
        return !mine.contains { lessonID in subject.map { line.lessons[lessonID]?.subject == $0 } ?? true }
    }

    /// The day she reached her group's place: in each of her strands (in
    /// `subject`, when given) that two or more classmates share, she has had
    /// at least as many of its lessons in order as more than half of them.
    /// The day is her latest lesson in those strands. Nil when she hasn't,
    /// or no strand has a group to compare with.
    private func caughtUp(_ child: String, subject: UpNextSubject?) -> Date? {
        let line = input
        // Her id as the line spells it: a special case may keep it in another case.
        let her = line.children.map(\.id).first { $0.caseInsensitiveCompare(child) == .orderedSame } ?? child
        let mine = line.currentStrands[her] ?? [:]
        let strands = (subject.map { [$0] } ?? UpNextSubject.allCases).flatMap { mine[$0] ?? [] }
        var latest: Date?
        for strand in strands {
            guard let lessons = line.strandLessons[strand] else { continue }
            let place = { (who: String) in lessons.firstIndex { line.given[who]?[$0] == nil } ?? lessons.count }
            let others = line.children.map(\.id).filter { other in
                other.caseInsensitiveCompare(her) != .orderedSame
                    && (line.currentStrands[other]?.values.contains { $0.contains(strand) } ?? false)
            }
            guard others.count >= 2 else { continue }
            let hers = place(her)
            guard others.filter({ place($0) <= hers }).count * 2 > others.count else { return nil }
            let last = lessons.compactMap { line.given[her]?[$0]?.max() }.max() ?? .distantPast
            latest = max(latest ?? .distantPast, last)
        }
        return latest
    }
}
