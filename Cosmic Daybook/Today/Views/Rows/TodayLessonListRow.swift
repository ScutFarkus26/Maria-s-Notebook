// TodayLessonListRow.swift
// A lesson on Today, in one of three forms (`LessonListRow.Form`):
//
// - `.open`, the Next lesson (the first not yet given): time, subject chip,
//   strand place ("Lines · 3 of 7"), Target / Big group tags and the plan
//   button; the title; one line per child with what to check first, absent
//   children struck through, and Still going / Done / Mastered on each
//   piece of earlier practice to look at first; Up next's suggestion lines;
//   then one Given button (⌘↩), Move absent and the … menu.
// - `.compact`, every other lesson of the day: time (or a small "PM" from
//   Up next's half), chip, title, an orange dot when a child has work to
//   check, one line of names, "6 of 7 here", the plan button, Given (on a
//   lesson not yet given; plan "Lessons essentials", step 3) and the … menu.
//
// On iPhone and iPad every button on the row is at least 44 pt to tap.
// - `.standard`, the older chip layout, for the Done Today list.
//
// The Up next parts (`LessonRowUpNext`) are optional: a lesson outside the
// line, or any lesson while the line is off, shows without them.
// `TodayStudentChips` is the shared chip row; the Gone quiet work rows take
// the same chips.

import SwiftUI

// MARK: - Student chips

/// Children as short-name chips ("Maya S"), wrapping to as many lines as
/// they need. Absent ones are struck through and labeled.
struct TodayStudentChips: View {
    struct Chip: Identifiable, Equatable {
        let id: UUID
        let name: String
        var isAbsent: Bool = false
    }

    let chips: [Chip]

    var body: some View {
        FlowLayout(spacing: 4) {
            ForEach(chips) { chip in
                TodayStudentChip(name: chip.name, isAbsent: chip.isAbsent)
            }
        }
    }
}

/// One child: "Maya S", or "~~Theo S~~ absent" in gray.
struct TodayStudentChip: View {
    let name: String
    var isAbsent: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Text(name)
                .strikethrough(isAbsent)
            if isAbsent {
                Text("absent")
                    .font(AppTheme.ScaledFont.captionSmall)
            }
        }
        .font(AppTheme.ScaledFont.captionSmallSemibold)
        .foregroundStyle(isAbsent ? .tertiary : .secondary)
        .textSelection(.disabled)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .capsuleFill(Color.primary.opacity(UIConstants.OpacityConstants.veryFaint))
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isAbsent ? "\(name), absent" : name)
    }
}

// MARK: - Lesson row

/// The Up next parts of a lesson row, when Up next knows the lesson.
struct LessonRowUpNext: Equatable {
    var subject: UpNextSubject?
    /// "Lines · 3 of 7".
    var strandPosition: String?
    /// "Target", "Big group".
    var tags: [String] = []
    /// Up next's suggestion lines (suggestions, never changes).
    var notes: [String] = []
    /// "AM" or "PM": the pick's half, shown when the lesson has no set time.
    var halfTag: String?

    var isEmpty: Bool { subject == nil && strandPosition == nil && tags.isEmpty && notes.isEmpty && halfTag == nil }
}

/// One item of a lesson row's … menu (and its context menu).
struct LessonRowAction: Identifiable {
    var id: String { title }
    let title: String
    let systemImage: String
    let action: () -> Void
}

struct LessonListRow: View {
    enum Form { case standard, open, compact }

    let lessonName: String
    /// The start time the guide set, shown before the title ("10:00 AM");
    /// nil for a lesson with no time.
    var startTime: LessonClockTime?
    let children: [TodayStudentChips.Chip]
    /// "6 of 7 here" (`TodayLessonAttendance.hereText`); ignored once given.
    var hereText: String?
    let isPresented: Bool
    /// The pages button: its icon, its words (default "Open pages") and what
    /// it does; none drawn without an icon and an action.
    var trailingAccessorySystemName: String?
    var trailingAccessoryLabel: String?
    var onTrailingAccessoryTap: (() -> Void)?
    /// A lesson with no pages but an album link: "No pages yet" and the
    /// Album page button, which opens the album beside Today.
    var onOpenAlbumPage: (() -> Void)?
    /// Shown as an inline link on the open row when the lesson has absent children.
    var onMoveAbsent: (() -> Void)?
    /// The link's words, naming the next school day ("Move absent to Monday").
    var moveAbsentTitle = "Move absent to tomorrow"
    var form: Form = .standard
    var upNext: LessonRowUpNext?
    /// child → "Check first: Bead frame practice" (`WorkToShowFirst`).
    var checkFirst: [UUID: String] = [:]
    /// child → her earlier open practice, answered on the open row.
    var earlierPractice: [UUID: [UpNextEarlierPractice]] = [:]
    /// practice id → the button tapped on it today, drawn filled with a check.
    var practiceChosen: [String: PracticeAnswer] = [:]
    /// Still going / Done / Mastered on a piece of earlier practice.
    var onPractice: ((UpNextEarlierPractice, PracticeAnswer) -> Void)?
    /// Finish, on a lesson not yet given (open and compact rows).
    var onGiven: (() -> Void)?
    /// Start, on a lesson not yet given or started (plan "Giving a lesson", step 2).
    var onStart: (() -> Void)?
    /// When it was started: the row reads "Started 9:22 · Undo" in place of Start.
    var startedAt: Date?
    var onUndoStart: (() -> Void)?
    var givenShortcut: KeyboardShortcut?
    /// The … menu; none drawn when empty.
    var menuActions: [LessonRowAction] = []

    private var accessibilityLabelText: String {
        var label = "Lesson: \(lessonName)"
        if let startTime {
            label += ", " + LessonTimeText.spokenPhrase(startTime)
        } else if let half = upNext?.halfTag {
            label += half == "PM" ? ", in the afternoon" : ", in the morning"
        }
        if let subject = upNext?.subject { label += ", \(subject.title)" }
        if let position = upNext?.strandPosition { label += ", \(position)" }
        let here = children.filter { !$0.isAbsent }.map(\.name)
        let absent = children.filter(\.isAbsent).map(\.name)
        if !here.isEmpty {
            label += ", for \(here.joined(separator: ", "))"
        }
        if !absent.isEmpty {
            label += ", absent: \(absent.joined(separator: ", "))"
        }
        if isPresented {
            label += ", presented"
        } else if let hereText {
            label += ", \(hereText)"
        }
        if form == .compact, hasSomethingToCheck {
            label += ", work to check first"
        }
        return label
    }

    var hasSomethingToCheck: Bool {
        children.contains { checkFirst[$0.id] != nil }
    }

    var body: some View {
        switch form {
        case .standard: standardBody
        case .open: openBody
        case .compact: compactBody
        }
    }

    // MARK: Standard

    private var standardBody: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    timeText
                    titleText(AppTheme.ScaledFont.calloutSemibold)
                }
                if !children.isEmpty {
                    TodayStudentChips(chips: children)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityLabelText)
            .accessibilityHint("Views lesson details")
            Spacer(minLength: 8)
            trailingStatus
            planButton
        }
    }

    // MARK: Open (the Next lesson)

    private var openBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    FlowLayout(spacing: 6) {
                        timeText
                        halfText
                        upNextBadges
                    }
                    titleText(AppTheme.ScaledFont.titleSmall)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityLabelText)
                .accessibilityHint("Views lesson details")
                Spacer(minLength: 8)
                trailingStatus
                planButton
            }
            if !children.isEmpty {
                childLines
            }
            ForEach(upNext?.notes ?? [], id: \.self) { note in
                Text(note)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
            }
            openActionLine
        }
    }

    @ViewBuilder
    private var openActionLine: some View {
        if onMoveAbsent != nil || onGiven != nil || !menuActions.isEmpty {
            HStack(spacing: 8) {
                if let onStart, !isPresented {
                    LessonFlowStartControls(startedAt: startedAt, onStart: onStart, onUndo: { onUndoStart?() })
                }
                if let onGiven {
                    TodayNextButton(title: "Finish", shortcut: givenShortcut, action: onGiven)
                        .controlSize(.regular)
                }
                if let onMoveAbsent {
                    Button(moveAbsentTitle, action: onMoveAbsent)
                        .buttonStyle(.borderless)
                        .font(AppTheme.ScaledFont.caption)
                        .help(
                            "Moves the children who are absent onto this lesson on the next school day; the others stay"
                        )
                }
                Spacer(minLength: 0)
                moreMenu
            }
        }
    }

    // MARK: Compact

    /// Width of the compact row's time column.
    private static let timeColumn: CGFloat = 58

    /// The smallest tap area for a row's buttons: 44 pt on iPhone and iPad
    /// (Apple's minimum for touch), the drawn size with a pointer.
    #if os(iOS)
    static let tapSide: CGFloat = 44
    #else
    static let tapSide: CGFloat = 28
    #endif

    /// One line when the title fits whole beside the buttons; on a narrow
    /// row (a small iPhone, large text) the title takes the row's width and
    /// the buttons move to a line of their own underneath, so a name never
    /// breaks mid-word and Given is never cut short.
    private var compactBody: some View {
        ViewThatFits(in: .horizontal) {
            compactLayout(stacked: false)
            compactLayout(stacked: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint("Views lesson details")
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The time or half, in its column.
    private var compactLead: some View {
        ZStack(alignment: .leading) {
            // Holds the column's width on a row with neither a time nor a half.
            Color.clear.frame(width: Self.timeColumn, height: 1)
            if startTime != nil {
                timeText(AppTheme.ScaledFont.captionSemibold)
            } else {
                halfText
            }
        }
    }

    private func compactLayout(stacked: Bool) -> some View {
        // With accessibility text sizes a stacked row puts the time on a line
        // of its own and gives the title the row's whole width.
        let timeAbove = stacked && dynamicTypeSize.isAccessibilitySize
        let indent = timeAbove ? 0 : Self.timeColumn + 10
        return VStack(alignment: .leading, spacing: 3) {
            if timeAbove, startTime != nil || upNext?.halfTag != nil {
                if startTime != nil { timeText(AppTheme.ScaledFont.captionSemibold) } else { halfText }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !timeAbove { compactLead }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    titleText(AppTheme.ScaledFont.calloutSemibold)
                        .lineLimit(stacked ? 3 : 2)
                    if hasSomethingToCheck, !isPresented {
                        Circle()
                            .fill(.orange)
                            .frame(width: 8, height: 8)
                            .help("A child has work to check first")
                    }
                }
                if !stacked {
                    Spacer(minLength: 8)
                    trailingStatus
                    compactButtons
                }
            }
            if upNext?.subject != nil || upNext?.strandPosition != nil || !children.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let subject = upNext?.subject {
                        UpNextSubjectChip(subject: subject)
                    }
                    Text("\(strandPrefix)\(namesLine)")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                // Asks for no width of its own, so long names never push the
                // row into its stacked form: only the title and buttons do.
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(.leading, indent)
            }
            if stacked {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        trailingStatus
                        Spacer(minLength: 8)
                        compactButtons
                    }
                    VStack(alignment: .trailing, spacing: 0) {
                        trailingStatus
                        HStack(spacing: 8) { compactButtons }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    // Very large text: the buttons wrap onto as many lines as they need.
                    VStack(alignment: .leading, spacing: 4) {
                        trailingStatus
                        FlowLayout(spacing: 8) { compactButtons }
                    }
                }
            }
        }
    }

    /// The pages button, Start and Finish (on a lesson not yet given) and the … menu.
    @ViewBuilder
    private var compactButtons: some View {
        planButton
        if let onStart, !isPresented {
            if let startedAt {
                Text(LessonFlowStarts.line(startedAt))
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            } else {
                Button("Start", action: onStart)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                    .frame(minHeight: Self.tapSide)
                    .help("Starts this lesson")
                    .accessibilityLabel("Start: \(lessonName)")
            }
        }
        if let onGiven, !isPresented {
            Button("Finish", action: onGiven)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .frame(minHeight: Self.tapSide)
                .help("Records how the lesson went")
                .accessibilityLabel("Finish: \(lessonName)")
        }
        moreMenu
    }

    /// "Lines · 3 of 7 · ": the strand place ahead of the names on a compact
    /// row, so every row says where the lesson sits in its strand.
    private var strandPrefix: Text {
        guard let position = upNext?.strandPosition else { return Text(verbatim: "") }
        return Text(verbatim: children.isEmpty ? position : position + " · ")
    }

    /// "Leora F · Lucy T · ~~Maya S~~ absent".
    private var namesLine: Text {
        children.enumerated().reduce(Text(verbatim: "")) { line, entry in
            let (index, child) = entry
            let separator = Text(verbatim: index > 0 ? " · " : "")
            let name = child.isAbsent
                ? Text("\(Text(verbatim: child.name).strikethrough()) absent")
                : Text(verbatim: child.name)
            return Text("\(line)\(separator)\(name)")
        }
    }

    // MARK: Pieces

    private var timeText: some View { timeText(AppTheme.ScaledFont.calloutSemibold) }

    @ViewBuilder
    private func timeText(_ font: Font) -> some View {
        if let startTime {
            Text(LessonTimeText.spoken(startTime))
                .font(font)
                .monospacedDigit()
                .foregroundStyle(isPresented ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                .fixedSize()
        }
    }

    /// "PM": Up next's half, when the lesson has no set time.
    @ViewBuilder
    private var halfText: some View {
        if startTime == nil, let half = upNext?.halfTag {
            Text(half)
                .font(AppTheme.ScaledFont.captionSmallSemibold)
                .foregroundStyle(isPresented ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                .fixedSize()
        }
    }

    @ViewBuilder
    private var upNextBadges: some View {
        if let subject = upNext?.subject {
            UpNextSubjectChip(subject: subject)
        }
        if let position = upNext?.strandPosition {
            UpNextTag(text: position)
        }
        ForEach(upNext?.tags ?? [], id: \.self) { tag in
            UpNextTag(text: tag)
        }
    }

    private func titleText(_ font: Font) -> some View {
        Text(lessonName)
            .font(font)
            .foregroundStyle(isPresented ? .tertiary : .primary)
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if isPresented {
            Text("Done")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        } else if let hereText {
            Text(hereText)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    private var planButton: some View {
        LessonRowPagesButton(
            systemImage: trailingAccessorySystemName, title: trailingAccessoryLabel ?? "Open pages",
            onOpen: onTrailingAccessoryTap, onOpenAlbumPage: onOpenAlbumPage, isCompactRow: form == .compact
        )
    }

    @Environment(\.lessonRowMenuDrawnAsLabel) private var menuDrawnAsLabel

    private var moreLabel: some View {
        Image(systemName: "ellipsis")
            .font(.scaled(.footnote, mac: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: Self.tapSide, height: Self.tapSide)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var moreMenu: some View {
        if !menuActions.isEmpty, menuDrawnAsLabel {
            moreLabel
        } else if !menuActions.isEmpty {
            Menu {
                ForEach(menuActions) { item in
                    Button(action: item.action) {
                        Label(item.title, systemImage: item.systemImage)
                    }
                }
            } label: {
                moreLabel
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More for \(lessonName)")
        }
    }
}

extension EnvironmentValues {
    /// Draws a row's … menu as its label alone: `ImageRenderer` can't draw a
    /// `Menu`, so the pictures of the list set this.
    @Entry var lessonRowMenuDrawnAsLabel = false
}
