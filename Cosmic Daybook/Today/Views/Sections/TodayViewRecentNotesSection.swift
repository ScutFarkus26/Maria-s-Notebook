// TodayViewRecentNotesSection.swift
// Recent observations section for TodayView — surfaces yesterday's notes
// so the guide can review them before planning today's lessons.

import SwiftUI
import CoreData

extension TodayView {

    // MARK: - Recent Notes Section

    /// Hidden when there is nothing recent to read back. The query itself is
    /// untouched on purpose — the Watching section replaces this one, and the
    /// seam should stay where it is until then.
    @ViewBuilder
    var recentNotesListSection: some View {
        if TodaySectionVisibility.showsRecentNotes(count: viewModel.recentNotes.count) {
            Section {
                if isRecentNotesOpen { recentNotesRows }
            } header: {
                recentNotesSectionHeader
            }
        }
    }

    // Split out of `recentNotesListSection`: inline, the nested
    // Section/ForEach/Button chain pushed that getter past the 100 ms
    // type-check budget.
    private var recentNotesRows: some View {
        ForEach(viewModel.recentNotes, id: \.objectID) { note in
            Button {
                noteBeingEdited = note
            } label: {
                recentNoteRow(note)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens observation for editing")
            .id(note.id)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        }
    }

    @ViewBuilder
    private func recentNoteRow(_ note: CDNote) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                // Category indicator
                Image(systemName: noteCategoryIcon(note.category))
                    .font(.scaled(.caption2, mac: 11))
                    .foregroundStyle(noteCategoryColor(note.category))

                // Student names
                Text(noteStudentLabel(note))
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .foregroundStyle(.primary)

                Spacer()

                // Relative date
                if let createdAt = note.createdAt {
                    Text(createdAt.formatted(.relative(presentation: .named)))
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            // Note body preview
            Text(note.body.prefix(120))
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            // Flags
            HStack(spacing: 8) {
                if note.needsFollowUp {
                    Label("Follow-up", systemImage: "flag.fill")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.orange)
                }
                if note.isPinned {
                    Label("Pinned", systemImage: "pin.fill")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.blue)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// The header opens and folds the list (`TodayView+RecentNotesFold`):
    /// observations are private, so they start folded on every visit.
    private var recentNotesSectionHeader: some View {
        Button {
            adaptiveWithAnimation(.snappy(duration: 0.2)) { isRecentNotesOpen.toggle() }
            noteRecentNotesActivity()
        } label: {
            HStack {
                Text("Recent Observations")
                    .font(AppTheme.ScaledFont.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)

                Text("\(viewModel.recentNotes.count)")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .capsuleFill(Color.secondary.opacity(UIConstants.OpacityConstants.moderate))

                Spacer()

                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isRecentNotesOpen ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recent observations, \(viewModel.recentNotes.count)")
        .accessibilityValue(isRecentNotesOpen ? "Open" : "Folded")
        .accessibilityHint(isRecentNotesOpen ? "Folds the observations" : "Shows the observations")
    }

    // MARK: - Helpers

    private func noteStudentLabel(_ note: CDNote) -> String {
        switch note.scope {
        case .all:
            return "All Students"
        case .student(let id):
            if let student = viewModel.recentNoteStudentsByID[id] {
                return student.shortName
            }
            return "Student"
        case .students(let ids):
            let names = ids.compactMap { viewModel.recentNoteStudentsByID[$0] }
                .map { $0.shortName }
            if names.isEmpty { return "\(ids.count) students" }
            if names.count <= 2 { return names.joined(separator: ", ") }
            return "\(names[0]), \(names[1]) +\(names.count - 2)"
        }
    }

    private func noteCategoryIcon(_ category: NoteCategory) -> String {
        switch category {
        case .academic: return "book.fill"
        case .behavioral: return "person.fill"
        case .social: return "person.2.fill"
        case .emotional: return "heart.fill"
        case .health: return "cross.fill"
        case .attendance: return "clock.fill"
        case .general: return "note.text"
        }
    }

    private func noteCategoryColor(_ category: NoteCategory) -> Color {
        switch category {
        case .academic: return .blue
        case .behavioral: return .orange
        case .social: return .green
        case .emotional: return .pink
        case .health: return .red
        case .attendance: return .purple
        case .general: return .gray
        }
    }
}
