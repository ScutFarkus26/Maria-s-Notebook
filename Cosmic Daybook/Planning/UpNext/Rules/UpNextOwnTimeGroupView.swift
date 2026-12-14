//
//  UpNextOwnTimeGroupView.swift
//  Cosmic Daybook
//
//  More rules › A group with its own time: the adolescents' turn (their
//  subjects, days, start and length). Only the words changed (Danny,
//  2026-12-13); the settings keep their `adolescent*` names. Kept in its own
//  view, reading only those settings from the page's draft, so it can move
//  to its own add-on later.
//

import SwiftUI

struct UpNextOwnTimeGroupView: View {
    let model: UpNextRulesModel

    private let standard = UpNextSettings.standard
    static let schoolWeekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A group with its own time").font(.subheadline.weight(.semibold))
            Text("The 7th and 8th graders get their own turn in these subjects, at this time.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Subjects").font(.callout)
                Spacer()
                tag(\.adolescentSubjects)
            }
            FlowLayout(spacing: 6) {
                ForEach(UpNextSubject.allCases, id: \.self) { subject in
                    subjectChip(subject)
                }
            }
            HStack {
                Text("Days").font(.callout)
                Spacer()
                tag(\.adolescentDays)
            }
            FlowLayout(spacing: 6) {
                ForEach(Self.schoolWeekdays, id: \.self) { day in
                    dayChip(day)
                }
            }
            UpNextRuleRow {
                Text("From")
                UpNextNumberPill(value: binding(\.adolescentStart), range: 7 * 60...16 * 60, step: 15,
                                 label: "The group's turn starts at",
                                 words: UpNextRulesWords.clock)
                Text("for")
                UpNextNumberPill(value: binding(\.adolescentLength), range: 15...120, step: 15,
                                 label: "The group's turn lasts") { "\($0) min" }
                tag(\.adolescentStart)
                tag(\.adolescentLength)
            }
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<UpNextSettings, Value>) -> Binding<Value> {
        Binding(get: { model.draft[keyPath: path] }, set: { model.draft[keyPath: path] = $0 })
    }

    private func tag<Value: Equatable>(_ path: WritableKeyPath<UpNextSettings, Value>) -> some View {
        UpNextChangedTag(isChanged: model.draft[keyPath: path] != standard[keyPath: path]) {
            model.draft[keyPath: path] = standard[keyPath: path]
        }
    }

    private func subjectChip(_ subject: UpNextSubject) -> some View {
        let isOn = model.draft.adolescentSubjects.contains(subject)
        return chip(subject.title, isOn: isOn) {
            var subjects = model.draft.adolescentSubjects
            if isOn { subjects.remove(subject) } else { subjects.insert(subject) }
            // At least one subject: an empty set means the standard two.
            if !subjects.isEmpty { model.draft.adolescentSubjects = subjects }
        }
    }

    private func dayChip(_ day: String) -> some View {
        let isOn = model.draft.adolescentDays.contains(day)
        return chip(String(day.prefix(3)), isOn: isOn) {
            var days = model.draft.adolescentDays.filter { $0 != day }
            if !isOn { days.append(day) }
            if !days.isEmpty {
                model.draft.adolescentDays = Self.schoolWeekdays.filter(days.contains)
            }
        }
        .accessibilityLabel(day)
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isOn ? Garden.accent.opacity(0.18) : Garden.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(isOn ? Garden.accent : Color.secondary.opacity(0.3)))
                .upNextHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
