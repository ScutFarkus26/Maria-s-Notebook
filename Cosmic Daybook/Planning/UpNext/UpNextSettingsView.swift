//
//  UpNextSettingsView.swift
//  Cosmic Daybook
//
//  Settings › School year › Up next (trial): how many lessons a day, how big
//  a group, how long a lone child waits for one, how often a group moves for
//  a missing child, when not ready asks a question, and, per lesson, Big
//  group OK and Not a lesson (teacher notes the line skips), and how each
//  subject is planned (In order, Whole class, When ready).
//

import CoreData
import SwiftUI

struct UpNextSettingsView: View {
    @SyncedAppStorage(UpNextSettingsStore.dailyLimitKey) private var dailyLimit = UpNextSettings.standard.dailyLimit
    @SyncedAppStorage(UpNextSettingsStore.largestGroupKey)
    private var largestGroup = UpNextSettings.standard.largestGroup
    @SyncedAppStorage(UpNextSettingsStore.waitForGroupKey)
    private var waitForGroup = UpNextSettings.standard.waitForGroupDays
    @SyncedAppStorage(UpNextSettingsStore.postponesKey) private var postpones = UpNextSettings.standard.postpones
    @SyncedAppStorage(UpNextSettingsStore.notReadyFlagKey)
    private var notReadyFlag = UpNextSettings.standard.notReadyFlag

    @Environment(\.managedObjectContext) private var viewContext
    @State private var search = ""
    @State private var marks = UpNextLessonMarks()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper("Lessons a day: \(dailyLimit)", value: $dailyLimit, in: 1...12)
            Text("Counts your adolescent lessons that day too.").font(.caption2).foregroundStyle(.secondary)
            Stepper("Largest group: \(largestGroup)", value: $largestGroup, in: 1...12)
            Stepper(
                "Wait for a group: \(UpNextWords.count(waitForGroup, "school day"))",
                value: $waitForGroup, in: 0...5
            )
            Text("A child on her own waits this long when others are a step or two behind.")
                .font(.caption2).foregroundStyle(.secondary)
            Stepper(
                "Move a group for a missing child: \(UpNextWords.count(postpones, "time"))",
                value: $postpones, in: 0...3
            )
            Stepper("Ask after not ready: \(UpNextWords.count(notReadyFlag, "time"))", value: $notReadyFlag, in: 1...5)
            Divider()
            UpNextModesSettings()
            Divider()
            lessonMarks
        }
        .onAppear { marks.load(in: viewContext) }
    }

    private var lessonMarks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Lessons").font(.subheadline.weight(.semibold))
            Text("Big group OK gives a lesson to everyone ready at once. Not a lesson skips teacher notes.")
                .font(.caption2).foregroundStyle(.secondary)
            TextField("Find a lesson", text: $search)
                .textFieldStyle(.roundedBorder)
            let shown = marks.lessons.filter {
                search.isEmpty ? marks.isMarked($0.id) : $0.name.localizedCaseInsensitiveContains(search)
            }
            ForEach(shown.prefix(12)) { lesson in
                HStack {
                    VStack(alignment: .leading) {
                        Text(lesson.name).font(.callout)
                        Text(lesson.place).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Big group OK", isOn: marks.binding(lesson.id, .bigGroup))
                        .toggleStyle(.button).controlSize(.small)
                    Toggle("Not a lesson", isOn: marks.binding(lesson.id, .notALesson))
                        .toggleStyle(.button).controlSize(.small)
                }
            }
        }
    }
}

/// The per-lesson marks, read from and written to the Up next ledger.
@Observable
@MainActor
final class UpNextLessonMarks {
    struct Lesson: Identifiable {
        let id: String
        let name: String
        let place: String
    }

    private(set) var lessons: [Lesson] = []
    private var bigGroup: Set<String> = []
    private var notALesson: Set<String> = []
    @ObservationIgnored private let ledger: UpNextLedger = .synced

    enum Mark { case bigGroup, notALesson }

    func load(in context: NSManagedObjectContext) {
        let areas = Set(UpNextSubject.allCases.flatMap(\.areas).map { $0.lowercased() })
        lessons = DataQueryService(context: context).fetchAllLessons()
            .filter { areas.contains($0.area.lowercased()) }
            .compactMap { lesson in
                lesson.id.map {
                    Lesson(id: $0.uuidString, name: lesson.name, place: "\(lesson.area) · \(lesson.sequence)")
                }
            }
            .sorted { ($0.place, $0.name) < ($1.place, $1.name) }
        bigGroup = ledger.bigGroupLessons
        notALesson = ledger.notALessons
    }

    func isMarked(_ id: String) -> Bool { bigGroup.contains(id) || notALesson.contains(id) }

    func binding(_ id: String, _ which: Mark) -> Binding<Bool> {
        Binding(
            get: { which == .bigGroup ? self.bigGroup.contains(id) : self.notALesson.contains(id) },
            set: { on in
                if which == .bigGroup {
                    self.ledger.setBigGroup(on, lessonID: id)
                    if on { self.bigGroup.insert(id) } else { self.bigGroup.remove(id) }
                } else {
                    self.ledger.setNotALesson(on, lessonID: id)
                    if on { self.notALesson.insert(id) } else { self.notALesson.remove(id) }
                }
            }
        )
    }
}

/// How each subject is planned: In order, Whole class or When ready.
private struct UpNextModesSettings: View {
    @State private var modes: [UpNextSubject: UpNextMode] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Subjects").font(.subheadline.weight(.semibold))
            ForEach(UpNextSubject.allCases, id: \.self) { subject in
                let mode = modes[subject] ?? .standard(for: subject)
                VStack(alignment: .leading, spacing: 2) {
                    Picker(subject.title, selection: Binding(
                        get: { mode },
                        set: { new in
                            modes[subject] = new
                            UpNextSettingsStore.setMode(new, for: subject)
                        }
                    )) {
                        ForEach(UpNextMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Text(mode.explanation).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Text("History lessons follow Biology or Geography.").font(.caption2).foregroundStyle(.secondary)
        }
        .onAppear { modes = UpNextSettingsStore.current.modes }
    }
}
