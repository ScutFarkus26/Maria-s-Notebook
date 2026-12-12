import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Grid mode content for WorkCard
/// Displays: age indicator bar, title, student name, status, needs attention badge
/// Supports: tap to open, context menu, drag for calendar scheduling
struct WorkCardGridContent: View {
    let config: WorkCard.GridModeConfig

    // Not private: the context menu lives in WorkCard+GridMenu.swift.
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) var appRouter

    // Not private: the Schedule menu, which lives in the other file, is what
    // raises the calendar. Held on the card rather than on the grid so the
    // popover points at the card the guide right-clicked.
    @State var isPickingCheckDay = false

    @SyncedAppStorage("WorkAge.warningDays") private var ageWarningDays: Int = LessonAgeDefaults.warningDays
    @SyncedAppStorage("WorkAge.overdueDays") private var ageOverdueDays: Int = LessonAgeDefaults.overdueDays
    @SyncedAppStorage("WorkAge.freshColorHex") private var ageFreshColorHex: String = LessonAgeDefaults.freshColorHex
    @SyncedAppStorage("WorkAge.warningColorHex")
    private var ageWarningColorHex: String = LessonAgeDefaults.warningColorHex
    @SyncedAppStorage("WorkAge.overdueColorHex")
    private var ageOverdueColorHex: String = LessonAgeDefaults.overdueColorHex

    /// A resting card reads fresh, as `WorkNeglect.agingBucket` and the
    /// Attention list treat it: the guide chose to leave it until then.
    private var ageStatus: LessonAgeStatus {
        if let until = config.work.restingUntil, AppCalendar.startOfDay(until) > AppCalendar.startOfDay(Date()) {
            return .fresh
        }
        if config.ageSchoolDays >= max(0, ageOverdueDays) { return .overdue }
        if config.ageSchoolDays >= max(0, ageWarningDays) { return .warning }
        return .fresh
    }

    private var ageColor: Color {
        switch ageStatus {
        case .fresh: return ColorUtils.color(from: ageFreshColorHex)
        case .warning: return ColorUtils.color(from: ageWarningColorHex)
        case .overdue: return ColorUtils.color(from: ageOverdueColorHex)
        }
    }

    private var kindText: String {
        config.work.displayKind.displayName
    }

    private var displayTitle: String {
        let trimmedTitle = config.work.title.trimmed()
        if !trimmedTitle.isEmpty {
            return trimmedTitle
        }
        return config.lessonTitle
    }

    var body: some View {
        HStack(spacing: 0) {
            ageIndicator
            gridContent
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 60)
        .surface(
            UIConstants.CornerRadius.control,
            fill: Color.primary.opacity(UIConstants.OpacityConstants.trace),
            stroke: Color.primary.opacity(UIConstants.OpacityConstants.veryFaint)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        // Command-click extends the selection instead of opening the card, so
        // one click never both selects and navigates away.
        .onTapGesture {
            guard config.selection?.handleTap(on: config.work.id) != true else { return }
            config.onOpen(config.work)
        }
        // A substituted id resolves to nothing on drop, and the drop reports
        // success regardless — so a card with no id is not a drag source.
        .modifier(WorkCardDragModifier(
            workID: config.work.id,
            title: displayTitle,
            studentDisplay: config.studentDisplay,
            selection: config.selection
        ))
        .workspaceSelectionRing(config.selection?.contains(config.work.id) == true)
        // On the card, not on the metadata line it used to hang off — a menu
        // you can only reach by right-clicking "Adina T. • Practice • 110d" is
        // a menu most of the card doesn't have.
        .contextMenu { gridContextMenu }
        .popover(isPresented: $isPickingCheckDay) {
            // Resolved when the day is picked, not when the menu opened: the
            // selection is the menu's target, and it can change underneath a
            // popover that stays up.
            WorkCheckDayPicker(count: menuTargets.count) { day in
                isPickingCheckDay = false
                schedule(menuTargets, on: day)
            } onCancel: {
                isPickingCheckDay = false
            }
        }
    }

    private var ageIndicator: some View {
        Rectangle()
            .fill(ageColor)
            .frame(width: UIConstants.ageIndicatorWidth)
            .opacity(config.work.status.isClosed ? 0.0 : 1.0)
            .accessibilityHidden(true)
    }

    private var gridContent: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                titleRow
                metadataRow
            }
            Spacer()
        }
    }

    private var titleRow: some View {
        HStack {
            Text(displayTitle)
                .font(.scaled(.subheadline, mac: 14, weight: .bold))
                .lineLimit(2)
            Spacer()
            if config.needsAttention {
                Text("Needs Attention")
                    .font(.scaled(.caption2, mac: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .capsuleFill(Color.red.opacity(UIConstants.OpacityConstants.nearSolid))
                    .accessibilityLabel("Needs Attention")
            }
        }
    }

    private var metadataRow: some View {
        HStack(spacing: 8) {
            Text(config.studentDisplay)
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("•")
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.secondary)
            Text(kindText)
                .font(.scaled(.caption2, mac: 12))
                .foregroundStyle(.secondary)
            Text("•")
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.secondary)
            Text("\(config.ageSchoolDays)d")
                .font(.scaled(.caption2, mac: 12))
                .foregroundStyle(.secondary)
        }
    }

    func copyWorkTitle() {
        Pasteboard.copy(displayTitle)
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct WorkCardGridPreview: View {
    var body: some View {
        let stack = CoreDataStack.preview
        let ctx = stack.viewContext
        let work = CDWorkModel(context: ctx)
        work.status = .active; work.studentID = UUID().uuidString; work.lessonID = UUID().uuidString

        return WorkCard.grid(
            work: work,
            lessonTitle: "Long Division",
            studentDisplay: "Ada Lovelace",
            needsAttention: true,
            ageSchoolDays: 7,
            onOpen: { _ in },
            onLog: { _, _ in },
            onSchedule: { _, _ in }
        )
        .padding()
        .previewEnvironment(using: stack)
    }
}

#Preview {
    WorkCardGridPreview()
}

/// Makes a work card draggable onto the calendar, and only when it has an id.
private struct WorkCardDragModifier: ViewModifier {
    let workID: UUID?
    let title: String
    let studentDisplay: String
    /// Dragging a selected card drags every selected card.
    let selection: WorkspaceMultiSelection?

    func body(content: Content) -> some View {
        if let workID {
            let payload = selection?.dragPayload(
                startingAt: workID,
                make: UnifiedCalendarDragPayload.work
            ) ?? UnifiedCalendarDragPayload.work(workID).stringRepresentation
            content.draggable(payload) {
                // Plain strings only, so the preview needs no environment.
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.scaled(.subheadline, mac: 14))
                    Text(studentDisplay).font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
                }
                .padding(8)
                .surface(
                    UIConstants.CornerRadius.medium,
                    fill: Color.primary.opacity(UIConstants.OpacityConstants.veryFaint)
                )
            }
        } else {
            content
        }
    }
}
