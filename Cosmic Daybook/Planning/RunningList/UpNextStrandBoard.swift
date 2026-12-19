// UpNextStrandBoard.swift
// The Up next page's Board: one column per subject with lessons this week,
// a small heading for each strand, the lessons in album order
// (`UpNextStrandBoardGroups`). Each column's head has the subject's color,
// its name, given / planned and a thin bar; the columns scroll sideways when
// there are more than fit. A click or tap opens the lesson as the List does.

import CoreData
import SwiftUI

struct UpNextStrandBoard: View {
    /// The running list as shown (one child's lessons when one is picked).
    let list: UpNextRunningList
    /// The picked child (upper-cased id), or nil for everyone.
    let only: String?
    /// Up next's reading: the days each child was marked Not ready on a
    /// lesson (`UpNextInput.notReady`).
    let model: UpNextTodayModel
    var onOpen: ((UpNextRunningRow) -> Void)?

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var columns: [UpNextStrandBoardGroups.Column] = []

    private struct Inputs: Hashable {
        let list: UpNextRunningList
        let only: String?
        let notReady: [String: [String: [Date]]]
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                UpNextStrandBoardColumns(
                    columns: columns, columnWidth: Self.columnWidth(for: proxy.size.width, count: columns.count),
                    onOpen: onOpen
                )
                .padding(12)
            }
        }
        .task(id: Inputs(list: list, only: only, notReady: notReady)) { reload(notReady: notReady) }
    }

    private var notReady: [String: [String: [Date]]] { model.loaded?.input.notReady ?? [:] }

    /// Five across when there's room, never narrower than a lesson's name needs.
    static func columnWidth(for width: CGFloat, count: Int) -> CGFloat {
        let across = CGFloat(min(max(count, 1), 5))
        return max((width - 24 - UpNextStrandBoardColumns.spacing * (across - 1)) / across, 200)
    }

    private func reload(notReady: [String: [String: [Date]]]) {
        let calendar = AppCalendar.shared
        let today = Date()
        let week = UpNextStrandBoardGroups.Week(of: today, calendar: calendar)
        var earlier = UpNextStrandBoardReads.givenEarlier(
            from: week.start, before: today, names: list.names, context: viewContext, calendar: calendar
        )
        let places = UpNextStrandBoardReads.places(
            for: Set(list.rows.map(\.lessonID) + earlier.map(\.lessonID)),
            catalog: dependencies.lessonCatalog, context: viewContext
        )
        for index in earlier.indices {
            earlier[index].lessonName = places[earlier[index].lessonID]?.name ?? "A lesson"
        }
        let cards = UpNextStrandBoardGroups.cards(
            list: list, givenEarlier: earlier, only: only, notReady: notReady,
            movedOff: model.ledger.daysDone, week: week
        )
        let areas = Set(places.values.map { $0.area.trimmingCharacters(in: .whitespaces) }).filter { !$0.isEmpty }
        let order = FilterOrderStore.loadAreaOrder(
            existing: areas.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        )
        columns = UpNextStrandBoardGroups.columns(cards, places: places, areaOrder: order)
    }
}

/// The columns themselves, with no scroll view, so pictures can draw them.
struct UpNextStrandBoardColumns: View {
    let columns: [UpNextStrandBoardGroups.Column]
    let columnWidth: CGFloat
    /// A click or tap on a lesson; nil in pictures.
    var onOpen: ((UpNextRunningRow) -> Void)?

    static let spacing: CGFloat = 8

    var body: some View {
        HStack(alignment: .top, spacing: Self.spacing) {
            ForEach(columns) { column in
                UpNextStrandBoardColumn(column: column, onOpen: onOpen)
                    .frame(width: columnWidth)
            }
        }
    }
}

/// One subject: its head, then each strand's heading and lessons.
private struct UpNextStrandBoardColumn: View {
    let column: UpNextStrandBoardGroups.Column
    var onOpen: ((UpNextRunningRow) -> Void)?

    private var tint: Color { column.area.isEmpty ? .secondary : AppColors.color(forArea: column.area) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            head
            ForEach(column.strands) { strand in
                if let title = strand.title {
                    Text(title.uppercased())
                        .font(AppTheme.ScaledFont.captionSmallSemibold)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                        .padding(.horizontal, 2)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(strand.cards) { card in
                    UpNextStrandBoardCard(card: card, onOpen: onOpen)
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Garden.sidebar.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Circle().fill(tint).frame(width: 10, height: 10)
                Text(column.title).font(AppTheme.ScaledFont.bodyBold)
                Spacer(minLength: 4)
                Text(column.count)
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(column.title), \(column.given) of \(column.planned) given")
            .accessibilityAddTraits(.isHeader)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.14))
                    Capsule().fill(tint).frame(width: proxy.size.width * column.progress)
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 4)
    }
}

/// One lesson: a tick when given, its name (struck through when given), its
/// children and when.
private struct UpNextStrandBoardCard: View {
    let card: UpNextStrandBoardGroups.Card
    var onOpen: ((UpNextRunningRow) -> Void)?

    /// Darker than the system's green and orange on the light card, so the
    /// words read as text; lighter on the dark one.
    private static let givenGreen = Color(
        light: Color(red: 0.18, green: 0.49, blue: 0.29), dark: Color(red: 0.45, green: 0.80, blue: 0.55)
    )
    private static let notGivenOrange = Color(
        light: Color(red: 0.71, green: 0.32, blue: 0.06), dark: Color(red: 1.0, green: 0.62, blue: 0.26)
    )

    private var whenColor: Color {
        switch card.status {
        case .given: Self.givenGreen
        case .notGiven: Self.notGivenOrange
        case .planned: .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: card.isGiven ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(card.isGiven ? Self.givenGreen : Color.secondary)
                .imageScale(.medium)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    Text(card.row.lessonName)
                        .font(AppTheme.ScaledFont.captionSemibold)
                        .strikethrough(card.isGiven)
                        .fixedSize(horizontal: false, vertical: true)
                    if !card.row.childNames.isEmpty {
                        Text(card.row.childNames)
                            .font(AppTheme.ScaledFont.captionSmall)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .opacity(card.isGiven ? 0.6 : 1)
                Text(card.when)
                    .font(AppTheme.ScaledFont.captionSmallSemibold)
                    .foregroundStyle(whenColor)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        .accessibilityElement(children: .combine)
        .help(card.row.childNames)
        .upNextOpensOnTap(onOpen.map { open in { open(card.row) } })
    }
}

/// What the Board reads from the notebook beyond the running list.
enum UpNextStrandBoardReads {

    /// The lessons given from `start` until the start of `before`'s day, one
    /// per lesson, day and presentation: today's are on the running list.
    static func givenEarlier(
        from start: Date, before: Date, names: [String: String], context: NSManagedObjectContext,
        calendar: Calendar
    ) -> [UpNextStrandBoardGroups.GivenEarlier] {
        let end = calendar.startOfDay(for: before)
        guard start < end else { return [] }
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(
            format: "presentedAt >= %@ AND presentedAt < %@", start as NSDate, end as NSDate
        )
        var groups: [String: UpNextStrandBoardGroups.GivenEarlier] = [:]
        var keys: [String] = []
        for row in context.safeFetch(request) where !row.isDeleted {
            guard let at = row.presentedAt, !row.lessonID.isEmpty, !row.studentID.isEmpty else { continue }
            let day = calendar.startOfDay(for: at)
            let lesson = row.lessonID.uppercased()
            let key = "\(lesson)|\(row.presentationID ?? "")|\(day.timeIntervalSinceReferenceDate)"
            let child = row.studentID.uppercased()
            if groups[key] == nil {
                keys.append(key)
                groups[key] = UpNextStrandBoardGroups.GivenEarlier(
                    lessonID: lesson, lessonName: "", children: [], childNames: "", day: day
                )
            }
            if groups[key]?.children.contains(child) == false { groups[key]?.children.append(child) }
        }
        return keys.compactMap { key in
            guard var given = groups[key] else { return nil }
            given.children.sort()
            given.childNames = given.children.map { names[$0] ?? "A child" }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .joined(separator: ", ")
            return given
        }
    }

    /// Each lesson's name and place in the library, by upper-cased id.
    static func places(
        for lessonIDs: Set<String>, catalog: LessonCatalog, context: NSManagedObjectContext
    ) -> [String: UpNextStrandBoardGroups.Place] {
        let strands = Dictionary(
            StrandService.fetchAll(in: context).compactMap { strand in strand.id.map { ($0.uuidString, strand) } }
        ) { first, _ in first }
        var places: [String: UpNextStrandBoardGroups.Place] = [:]
        for id in lessonIDs {
            guard let uuid = UUID(uuidString: id), let lesson = catalog.lesson(id: uuid, in: context) else { continue }
            let strand = lesson.strandID.flatMap { strands[$0.uppercased()] }
            let sequence = lesson.sequence.trimmingCharacters(in: .whitespaces)
            places[id.uppercased()] = UpNextStrandBoardGroups.Place(
                name: lesson.name,
                area: lesson.area.trimmingCharacters(in: .whitespaces),
                strandKey: strand?.id?.uuidString ?? (sequence.isEmpty ? nil : sequence),
                strandName: strand?.name ?? sequence,
                strandOrder: strand?.orderIndex,
                order: lesson.lessonOrderKey
            )
        }
        return places
    }
}

#Preview {
    UpNextStrandBoardPreview()
}

private struct UpNextStrandBoardPreview: View {
    var body: some View {
        UpNextStrandBoard(list: .empty, only: nil, model: UpNextTodayModel())
    }
}
