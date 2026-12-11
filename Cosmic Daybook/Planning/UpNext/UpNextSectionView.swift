//
//  UpNextSectionView.swift
//  Cosmic Daybook
//
//  Up next's small pieces on Today. The strip itself is gone (plan "Today in
//  two halves", step 1): its notices are rows of Today's Needs you card
//  (`TodayNeedsYouSection`), and Week grid, Plan a lesson and Mark ready are
//  in Today's + menu. What stays here: a question Up next raised, with its
//  three buttons, and which card a Not ready or Not today sheet is for.
//

import SwiftUI

/// Which card's children a Not ready or Not today sheet is for.
struct UpNextTakeOff: Identifiable {
    var id: String { card.id + (notReady ? "|notReady" : "|notToday") }
    let card: UpNextTodayModel.Card
    let notReady: Bool
}

/// One of Up next's questions ("Not ready twice"), with Try again, Give the
/// lesson before and Rest the subject a week.
struct UpNextFlagBanner: View {
    let model: UpNextTodayModel
    let item: UpNextFlagItem

    @Environment(\.managedObjectContext) private var viewContext

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.line)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if item.flag.kind == .notReadyAgain {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buttons }
                    VStack(alignment: .leading, spacing: 8) { buttons }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var buttons: some View {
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
}
