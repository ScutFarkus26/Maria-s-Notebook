//
//  UpNextSectionView.swift
//  Cosmic Daybook
//
//  Today › Up next (trial): a strip above the Lessons list (plan "One lesson
//  list on Today"). The summary and its buttons (Week grid, Plan a lesson,
//  Mark ready, Print tomorrow's pages), the notices ("Given or not?" for earlier days' unrecorded
//  plans, the day check, picks not on the calendar, no strand, questions,
//  Not today), and the rest of the week. The day's lessons are the Lessons
//  list's rows, which carry their pick's chip, tags and buttons; the plans
//  Up next writes in the morning are ordinary plans there.
//

import SwiftUI

extension TodayView {
    var upNextListSection: some View {
        UpNextSectionView(model: viewModel.upNext)
    }
}

struct UpNextSectionView: View {
    let model: UpNextTodayModel

    @Environment(\.managedObjectContext) private var viewContext
    @State private var showsGrid = false
    @State private var showsPlanLesson = false
    @State private var showsMarkReady = false
    @State private var isPrinting = false

    /// Print tomorrow's pages (`NextDayPages`): one print job, then a line
    /// saying what went and how many lessons had no pages.
    private func printNextDay() {
        isPrinting = true
        Task {
            let text = await NextDayPages.printNextDay(context: viewContext)
            isPrinting = false
            ToastService.shared.showInfo(text, duration: 4)
        }
    }

    var body: some View {
        if model.isActive {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    topLine
                    banners
                    if let waiting = model.waitingOnMac {
                        Text(waiting)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let message = model.message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    UpNextPreviewRow(model: model)
                }
                .padding(.vertical, 6)
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            } header: {
                Text("Up next")
                    .font(AppTheme.ScaledFont.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)
            }
            .sheet(isPresented: $showsGrid) {
                UpNextWeekGridView(model: model) { showsGrid = false }
            }
            .sheet(isPresented: $showsPlanLesson) {
                UpNextPlanLessonSheet(model: model) { showsPlanLesson = false }
            }
            .sheet(isPresented: $showsMarkReady) {
                UpNextMarkReadySheet(model: model) { showsMarkReady = false }
            }
        }
    }

    // MARK: - Top

    private var topLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                summaryText
                Spacer(minLength: 8)
                topButtons
            }
            VStack(alignment: .leading, spacing: 8) {
                summaryText
                topButtons
            }
        }
    }

    private var summaryText: some View {
        Text(model.summary)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var topButtons: some View {
        HStack(spacing: 8) {
            Button("Week grid") { showsGrid = true }
            Button("Plan a lesson") { showsPlanLesson = true }
            if UpNextSubject.allCases.contains(where: { model.mode($0) == .whenReady }) {
                Button("Mark ready") { showsMarkReady = true }
            }
            Button("Print tomorrow's pages", systemImage: "printer") { printNextDay() }
                .labelStyle(.iconOnly)
                .disabled(isPrinting)
                .help("Prints the pages of the lessons planned for the next school day, in one go")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    @ViewBuilder
    private var banners: some View {
        UpNextGivenOrNot(model: model)
        ForEach(model.dayCheckLines, id: \.self) { line in
            UpNextBanner(text: line, tint: .red, button: nil) {}
        }
        if let unplaced = model.unplacedLine {
            UpNextBanner(text: unplaced, tint: .secondary, button: nil) {}
        }
        ForEach(model.noStrandLines, id: \.self) { line in
            UpNextBanner(text: line, tint: .secondary, button: "Pick strands") { showsGrid = true }
        }
        ForEach(model.flagItems) { item in
            flagBanner(item)
        }
        if !model.notTodayChildren.isEmpty {
            HStack(spacing: 6) {
                Text("Not today:").font(.caption).foregroundStyle(.secondary)
                ForEach(model.notTodayChildren, id: \.id) { child in
                    Button("\(child.name), put back") { model.backToday(child.id, context: viewContext) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .accessibilityLabel("Put \(child.name) back in today's line")
                }
            }
        }
    }

    @ViewBuilder
    private func flagBanner(_ item: UpNextFlagItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.line)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            if item.flag.kind == .notReadyAgain {
                HStack(spacing: 8) {
                    Button("Try again") { model.tryAgain(item, context: viewContext) }
                    Button("Give the lesson before") {
                        do {
                            try model.representEarlier(item, context: viewContext)
                        } catch {
                            model.message = (error as? LocalizedError)?.errorDescription
                                ?? "Couldn't plan the lesson. Try again."
                        }
                    }
                    Button("Rest the subject a week") { model.restSubject(item, context: viewContext) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.purple.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Which card's children a Not ready or Not today sheet is for.
struct UpNextTakeOff: Identifiable {
    var id: String { card.id + (notReady ? "|notReady" : "|notToday") }
    let card: UpNextTodayModel.Card
    let notReady: Bool
}

/// A one-line notice with an optional button.
struct UpNextBanner: View {
    let text: String
    let tint: Color
    let button: String?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(text)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if let button {
                Button(button, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}
