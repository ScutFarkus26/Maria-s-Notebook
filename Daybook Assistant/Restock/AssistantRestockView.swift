import SwiftUI
import CoreData

/// The Restock tab: the Office run banner, then the shelf, two columns of
/// tiles grouped by where things live (one at accessibility text sizes, as
/// the attendance grid does, so a name isn't broken mid-word). A tap says
/// something is running out; holding a tile gives every level, a note and its
/// history. The + asks for something that isn't on the shelf ("We need…").
struct AssistantRestockView: View {
    let model: AssistantRestockModel

    @State private var showingClassroom = false
    @State private var showingWeNeed = false
    @State private var noteStaple: CDSupply?
    @State private var historyStaple: CDSupply?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    subLine
                        .font(.subheadline)
                        .padding(.horizontal, 4)
                    if let error = model.errorMessage {
                        AssistantRestockSaveProblem(message: error) { _ = model.flush() }
                            .padding(.top, 8)
                    }
                    officeRunBanner
                        .padding(.top, 14)
                    if model.shelf.isEmpty {
                        emptyShelf
                    } else {
                        shelf
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Restock")
            .toolbar { toolbar }
            .refreshable { model.load() }
            .navigationDestination(for: AssistantRestockRoute.self) { _ in
                AssistantOfficeRunView(model: model)
            }
        }
        .tint(AssistantRestockStyle.accent)
        .sheet(isPresented: $showingClassroom) {
            AssistantClassroomSheet()
        }
        .sheet(isPresented: $showingWeNeed) {
            AssistantWeNeedSheet(model: model)
        }
        .sheet(item: $noteStaple) { staple in
            AttendanceNoteSheet(
                studentName: staple.name,
                initialText: staple.notes,
                sharedWith: model.seesNoteToo,
                onSave: { text in
                    if AssistantRestockModel.isGone(staple) {
                        stapleRemoved()
                    } else {
                        model.setNote(text, for: staple)
                    }
                }
            )
        }
        .sheet(item: $historyStaple) { staple in
            AssistantRestockHistorySheet(model: model, staple: staple)
        }
        .onAppear { model.appeared() }
        .onDisappear { model.flush() }
        .task { await model.followSaves() }
        .onChange(of: model.revision) {
            // The guide deleted the staple whose note she's writing.
            if let staple = noteStaple, AssistantRestockModel.isGone(staple) {
                noteStaple = nil
                stapleRemoved()
            }
        }
    }

    /// A staple she was changing has been deleted (by the guide, as she
    /// tapped): nothing was changed, and the shelf has reloaded without it.
    private func stapleRemoved() {
        ToastService.shared.showError("That item was removed.")
    }

    // MARK: - Pieces

    /// What a tap does, or, added to the share as View only, the sync line's
    /// words for it (bug hunt 2026-11-02 #29): the shelf shows, nothing changes.
    @ViewBuilder
    private var subLine: some View {
        if model.isViewOnly {
            Label(AssistantSyncStatusView.viewOnlyMessage, systemImage: "eye")
                .foregroundStyle(.orange)
        } else {
            Text("Tap when something runs low. Hold to change it back.")
                .foregroundStyle(.secondary)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if !model.isViewOnly {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingWeNeed = true
                } label: {
                    Label("We need…", systemImage: "plus")
                }
                .accessibilityHint("Ask for something that isn't on the shelf")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingClassroom = true
            } label: {
                Label(AssistantClassroomSheet.title, systemImage: AssistantClassroomSheet.buttonImage)
                    .labelStyle(.iconOnly)
            }
            .accessibilityHint(AssistantClassroomSheet.buttonHint)
        }
    }

    /// "Office run · 3" and what's on it, pushing to the run.
    private var officeRunBanner: some View {
        NavigationLink(value: AssistantRestockRoute.officeRun) {
            HStack(spacing: 12) {
                Image(systemName: "building.2")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.officeRunCount > 0 ? "Office run · \(model.officeRunCount)" : "Office run")
                        .font(.headline)
                    Text(runLine)
                        .font(.footnote)
                        .opacity(0.85)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(AssistantRestockStyle.onAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(AssistantRestockStyle.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// "Toilet Paper, Paper Towels, Glue sticks", or nothing to grab.
    private var runLine: String {
        let open = model.officeRun.filter { !model.isCheckedOff($0) }
        guard !open.isEmpty else {
            return model.ordering.isEmpty
                ? "Nothing to grab right now"
                : "Nothing to grab · tap to see what's being ordered"
        }
        return open.map(\.displayTitle).joined(separator: ", ")
    }

    private var shelf: some View {
        ForEach(model.shelf) { group in
            Text(group.title.uppercased())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 18)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(group.staples, id: \.objectID) { staple in
                    tile(staple)
                }
            }
        }
    }

    private func tile(_ staple: CDSupply) -> some View {
        // Read so a change made here (whose staple is the same object) redraws.
        _ = model.revision
        return AssistantRestockTile(
            name: staple.name,
            level: staple.level,
            markedBy: model.markedBy(staple),
            hasNote: !staple.notes.isEmpty,
            menuHeader: { model.menuHeader(staple) },
            onTap: {
                if AssistantRestockModel.isGone(staple) { stapleRemoved() }
                return model.tap(staple)
            },
            onSetLevel: { level in
                if AssistantRestockModel.isGone(staple) { stapleRemoved() }
                model.setLevel(staple, to: level)
            },
            onNote: { noteStaple = staple },
            onHistory: { historyStaple = staple },
            canChange: !model.isViewOnly
        )
    }

    private var emptyShelf: some View {
        VStack(spacing: 8) {
            Image(systemName: "shippingbox")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Nothing on the shelf yet")
                .font(.headline)
            Text(model.emptyShelfMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 16)
    }
}

/// Where the Restock tab pushes to.
enum AssistantRestockRoute: Hashable {
    case officeRun
}
