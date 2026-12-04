// LessonJewishLensSection.swift
// "Through a Jewish lens" on a lesson's page (plan "Jewish school add-on",
// steps 3 and 4; mockup board 5): each parsha or chag the lesson connects
// to, when it comes round, and the how-to note, with Add, Edit and Remove;
// then the adapted lessons that build on it, or the album lesson an
// adaptation builds on. Shown only with the add-on's lesson links on.

import CoreData
import SwiftUI

struct LessonJewishLensSection: View {
    @ObservedObject var lesson: CDLesson
    /// Opens another lesson (an adaptation, or the album lesson it builds on).
    var onOpen: ((CDLesson) -> Void)?

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State private var editing: LinkDraft?
    @State private var makingAdaptation = false
    @State private var adaptationName = ""
    @State private var refusal: String?

    private var connections: [CDParshaConnection] { ParshaConnectionService.connections(of: lesson) }

    private var adaptations: [CDLesson] {
        guard let id = lesson.id?.uuidString else { return [] }
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "derivedFromLessonID == %@", id)
        return viewContext.safeFetch(request)
            .filter { AdaptedLessons.isAdapted($0) && $0.isGivable }
            .sorted { $0.orderInSequence < $1.orderInSequence }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.medium) {
            if let base = AdaptedLessons.base(of: lesson) {
                adaptedLine(base)
            }
            if connections.isEmpty {
                Text("Not linked to a parsha or a chag yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(connections, id: \.objectID) { connection in
                    ParshaLinkRow(connection: connection) {
                        editing = LinkDraft(connection: connection)
                    } onRemove: {
                        remove(connection)
                    }
                }
            }
            HStack {
                Button("Add a connection", systemImage: "plus") { editing = LinkDraft() }
                if !AdaptedLessons.isAdapted(lesson) {
                    Button("New adapted lesson…", systemImage: "square.and.pencil") {
                        adaptationName = AdaptedLessons.suggestedName(for: lesson)
                        makingAdaptation = true
                    }
                }
            }
            .buttonStyle(.bordered)
            if !adaptations.isEmpty {
                adaptationsList
            }
        }
        .sheet(item: $editing) { draft in
            ParshaLinkEditorSheet(draft: draft, lessonName: lesson.name) { saved in
                save(saved)
            }
        }
        .alert("New adapted lesson", isPresented: $makingAdaptation) {
            TextField("Name", text: $adaptationName)
            Button("Cancel", role: .cancel) {}
            Button("Add") { makeAdaptation() }
        } message: {
            Text("Your own lesson, filed right after \(lesson.name) in its strand.")
        }
        .alert("Couldn't save", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(refusal ?? "")
        }
    }

    private func adaptedLine(_ base: CDLesson) -> some View {
        HStack(spacing: 6) {
            Text("Adapted").font(AppTheme.ScaledFont.captionSmallSemibold).foregroundStyle(.orange)
            Text("Your lesson, not in the album · builds on")
                .font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
            Button(base.name) { onOpen?(base) }
                .buttonStyle(.borderless)
                .font(AppTheme.ScaledFont.caption)
                .disabled(onOpen == nil)
        }
    }

    private var adaptationsList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your adapted lessons (not in the album)")
                .font(AppTheme.ScaledFont.captionSmallSemibold)
                .foregroundStyle(.secondary)
            ForEach(adaptations, id: \.objectID) { adapted in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(adapted.name)
                        Text(adaptationDetail(adapted))
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let onOpen {
                        Button("Open") { onOpen(adapted) }.buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func adaptationDetail(_ adapted: CDLesson) -> String {
        var parts = ["sits after \(lesson.name)"]
        let names = ParshaConnectionService.connections(of: adapted).map { ParshaLinkKey.name(of: $0.key) }
        if !names.isEmpty { parts.append(names.joined(separator: ", ")) }
        let hasPages = ((adapted.attachments as? Set<CDLessonAttachment>) ?? []).contains { !$0.isDeleted }
        if !hasPages { parts.append("no pages yet") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Writes

    private func save(_ draft: LinkDraft) {
        // Checked first, so a refusal leaves the old link in place.
        guard ParshaLinkKey.kind(of: draft.key) != nil, lesson.isGivable else {
            refusal = "That link can't be made. Choose a parsha or a chag from the list."
            return
        }
        do {
            if let connection = draft.connection, connection.key != draft.key {
                ParshaConnectionService.remove(connection, in: viewContext)
            }
            try ParshaConnectionService.link(lesson, to: draft.key, note: draft.note, in: viewContext)
            saveCoordinator.save(viewContext, reason: "Link a lesson to a parsha or chag")
        } catch let error as ParshaConnectionService.LinkError {
            refusal = error.message
        } catch {
            refusal = "Couldn't save the link. Try again."
        }
    }

    private func remove(_ connection: CDParshaConnection) {
        ParshaConnectionService.remove(connection, in: viewContext)
        saveCoordinator.save(viewContext, reason: "Remove a lesson's parsha or chag link")
    }

    private func makeAdaptation() {
        let name = adaptationName.trimmed()
        guard !name.isEmpty else { return }
        do {
            let made = try AdaptedLessons.make(after: lesson, named: name, in: viewContext)
            saveCoordinator.save(viewContext, reason: "New adapted lesson")
            onOpen?(made)
        } catch let error as LessonRepository.CreationError {
            refusal = error.errorDescription ?? "Couldn't add the lesson. Try again."
        } catch {
            refusal = "Couldn't add the lesson. Try again."
        }
    }
}

/// One link: the parsha or chag, when it comes round, the note.
struct ParshaLinkRow: View {
    @ObservedObject var connection: CDParshaConnection
    var onEdit: (() -> Void)?
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.small) {
            Image(systemName: connection.kind == CDParshaConnection.Kind.chag.rawValue ? "sparkles" : "book.closed")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(ParshaLinkKey.name(of: connection.key)).font(AppTheme.ScaledFont.bodySemibold)
                    if let season = ParshaLinkKey.season(of: connection.key) {
                        Text(season).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                    }
                }
                if let note = connection.note, !note.isEmpty {
                    Text(note).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("No note on how to bring it in yet.")
                        .font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if onEdit != nil || onRemove != nil {
                Menu("Change", systemImage: "ellipsis.circle") {
                    if let onEdit { Button("Edit…", systemImage: "pencil", action: onEdit) }
                    if let onRemove {
                        Button("Remove link", systemImage: "link.badge.minus", role: .destructive, action: onRemove)
                    }
                }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .help("Edit or remove this link")
            }
        }
        .accessibilityElement(children: .combine)
    }
}
