// StudentAboutSection.swift
// "About <first name>" at the foot of the Overview, folded away (students
// essentials 2026-12-03, item 16): her birthday and Hebrew birthday, her
// nickname and first day when there is one, her parents and guardians, and
// her level history. It replaced the info rows at the top of the page; her
// level and year in the cycle are in the header now, and her age with them.

import CoreData
import SwiftUI

struct StudentAboutSection: View {
    let student: CDStudent

    @State private var isExpanded: Bool
    @State private var showingAddGuardian = false
    @FetchRequest private var guardians: FetchedResults<CDGuardian>

    init(student: CDStudent, isExpanded: Bool = false) {
        self.student = student
        _isExpanded = State(initialValue: isExpanded)
        _guardians = FetchRequest(fetchRequest: CDGuardian.fetchRequest(studentID: student.id?.uuidString ?? ""))
    }

    private var levelHistory: [StudentLevelHistory.Step] {
        StudentLevelHistory.history(of: student).filter { $0.from != $0.to }
    }

    var body: some View {
        CardContainer(padding: 14) {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 12) {
                    details
                    guardianRows
                    ForEach(Array(levelHistory.enumerated()), id: \.offset) { _, step in
                        InfoRowView(
                            icon: step.isPromotion ? "arrow.up.circle" : "arrow.down.circle",
                            title: step.title,
                            value: step.detail
                        )
                    }
                }
                .padding(.top, 10)
            } label: {
                Text("About \(student.firstName)")
                    .font(.headline)
            }
        }
        .sheet(isPresented: $showingAddGuardian) {
            GuardianEditSheet(studentID: student.id?.uuidString ?? "", guardian: nil)
        }
    }

    @ViewBuilder
    private var details: some View {
        if let birthday = student.birthday {
            InfoRowView(icon: "calendar", title: "Birthday", value: DateFormatters.longDate.string(from: birthday))
            if let hebrew = HebrewBirthday(birthday: birthday, bornAfterSunset: student.bornAfterSunset) {
                HebrewBirthdayInfoRow(birthday: hebrew)
            }
        }
        if let nickname = student.nickname?.trimmed(), !nickname.isEmpty {
            InfoRowView(icon: "person", title: "Nickname", value: nickname)
        }
        if let started = student.dateStarted {
            InfoRowView(
                icon: "calendar.badge.clock", title: "Started", value: DateFormatters.longDate.string(from: started)
            )
        }
    }

    /// Her parents and guardians when she has any; otherwise only a way to add one.
    @ViewBuilder
    private var guardianRows: some View {
        if guardians.isEmpty {
            Button {
                showingAddGuardian = true
            } label: {
                Label("Add Parent or Guardian", systemImage: "plus")
            }
            .buttonStyle(.borderless)
        } else {
            GuardianListSection(student: student)
        }
    }
}
