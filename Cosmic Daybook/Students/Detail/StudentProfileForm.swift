// StudentProfileForm.swift
// The one form for a child's details, shared by Add Student and the student
// page's Edit (students essentials 2026-12-03, item 18). Add used a grouped
// form of its own and Edit a stack of rounded text fields; they had drifted
// (Edit had enrollment, Add had "Optional" on the nickname).

import SwiftUI

/// What the form edits. Dates are plain values: a caller that must tell a
/// date the guide chose from the picker's stand-in keeps the stand-in itself
/// (`StudentDetailView.editedDate`).
struct StudentProfileDraft: Equatable {
    var firstName = ""
    var lastName = ""
    var nickname = ""
    var birthday = Date()
    var bornAfterSunset = false
    var level: CDStudent.Level = .upper
    var startDate = Date()
    var enrollmentStatus: CDStudent.EnrollmentStatus = .enrolled
    var dateDeparted: Date?

    /// Both names are filled in.
    var canSave: Bool {
        !firstName.trimmed().isEmpty && !lastName.trimmed().isEmpty
    }
}

/// The grouped form: names, birthday, level and start, and (when editing)
/// enrollment. `footer` adds sections below, such as Edit's Delete.
struct StudentProfileForm<Footer: View>: View {
    @Binding var draft: StudentProfileDraft
    /// False while the birthday picker still shows a stand-in for a child
    /// with no birthday on file, so the sunset note names no date.
    var hasBirthday = true
    /// Enrollment and the departure date: Edit only.
    var showsEnrollment = false
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        Form {
            Section {
                TextField("First Name", text: $draft.firstName)
                TextField("Last Name", text: $draft.lastName)
                TextField("Nickname (Optional)", text: $draft.nickname)
            }

            Section {
                DatePicker("Birthday", selection: $draft.birthday, displayedComponents: .date)
                BornAfterSunsetToggle(isOn: $draft.bornAfterSunset, birthday: hasBirthday ? draft.birthday : nil)
            }

            Section {
                Picker("Level", selection: $draft.level) {
                    ForEach(CDStudent.Level.allCases, id: \.self) { level in
                        Text(level.shortTitle).tag(level)
                    }
                }
                DatePicker("Start Date", selection: $draft.startDate, displayedComponents: .date)
            }

            if showsEnrollment {
                enrollmentSection
            }

            footer()
        }
        .formStyle(.grouped)
    }

    private var enrollmentSection: some View {
        Section("Enrollment") {
            Picker("Status", selection: $draft.enrollmentStatus) {
                Text("Enrolled").tag(CDStudent.EnrollmentStatus.enrolled)
                Text("Withdrawn").tag(CDStudent.EnrollmentStatus.withdrawn)
                Text("Transferred").tag(CDStudent.EnrollmentStatus.transferred)
            }
            .onChange(of: draft.enrollmentStatus) { _, newValue in
                // Both withdrawn and transferred share the departure date; a nil date
                // would make the student look active in every past school-year lens.
                if newValue != .enrolled && draft.dateDeparted == nil {
                    draft.dateDeparted = Date()
                } else if newValue == .enrolled {
                    draft.dateDeparted = nil
                }
            }

            if draft.enrollmentStatus != .enrolled {
                DatePicker(
                    "Last Day",
                    selection: Binding(
                        get: { draft.dateDeparted ?? Date() },
                        set: { draft.dateDeparted = $0 }
                    ),
                    displayedComponents: .date
                )
            }
        }
    }
}

extension StudentProfileForm where Footer == EmptyView {
    init(draft: Binding<StudentProfileDraft>, hasBirthday: Bool = true, showsEnrollment: Bool = false) {
        self.init(draft: draft, hasBirthday: hasBirthday, showsEnrollment: showsEnrollment) { EmptyView() }
    }
}

// MARK: - Sizing to the content

extension View {
    /// Sizes a sheet holding a `Form` to the form's own height, read from
    /// its scroll geometry (a form has no height of its own to fit to): a
    /// height detent on iPhone and iPad, a fixed height on the Mac. Taller
    /// than the screen, it scrolls.
    func sheetSizedToForm(width: CGFloat = 440) -> some View {
        modifier(FormSheetSizing(width: width))
    }
}

private struct FormSheetSizing: ViewModifier {
    let width: CGFloat
    @State private var height: CGFloat?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { @Sendable geometry in
                geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
            } action: { _, newHeight in
                // Whole points only, so a sub-point wobble doesn't resize the sheet.
                let rounded = newHeight.rounded(.up)
                if rounded > 0, rounded != height { height = rounded }
            }
            #if os(macOS)
            .frame(width: width, height: height.map { min($0, 720) } ?? 480)
            #else
            .presentationDetents(height.map { [.height($0)] } ?? [.large])
            .presentationDragIndicator(.visible)
            #endif
    }
}
