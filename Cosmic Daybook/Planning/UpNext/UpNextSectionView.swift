//
//  UpNextSectionView.swift
//  Cosmic Daybook
//
//  Today › Up next (trial): the day's lessons from the rotation, in morning
//  and afternoon, with the banners above them and the rest of the week
//  below. It sits above the lessons and changes nothing about them; the
//  plans it writes in the morning show there too, like any plan.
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
    @State private var recording: UpNextTodayModel.Card?
    @State private var takingOff: UpNextTakeOff?
    @State private var showsGrid = false
    @State private var showsPlanLesson = false
    @State private var showsReview = false
    @State private var showsMarkReady = false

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
                    ForEach(UpNextHalf.allCases, id: \.self) { half in
                        halfColumn(half)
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
            .sheet(item: $recording) { card in
                UpNextRecordSheet(model: model, card: card) { recording = nil }
            }
            .sheet(item: $takingOff) { request in
                UpNextTakeOffSheet(model: model, request: request) { takingOff = nil }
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
            .sheet(isPresented: $showsReview) {
                UpNextReviewSheet(model: model) { showsReview = false }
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
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    @ViewBuilder
    private var banners: some View {
        if let unrecorded = model.unrecorded {
            UpNextBanner(text: unrecorded.line, tint: .orange, button: "Review") { showsReview = true }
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

    // MARK: - Halves

    @ViewBuilder
    private func halfColumn(_ half: UpNextHalf) -> some View {
        let cards = model.cards.filter { $0.pick.half == half }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(half.title.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                ForEach(cards) { card in
                    UpNextCardView(
                        card: card,
                        onGiven: { recording = card },
                        onNotReady: { takingOff = UpNextTakeOff(card: card, notReady: true) },
                        onNotToday: { takingOff = UpNextTakeOff(card: card, notReady: false) }
                    )
                }
            }
        }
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
