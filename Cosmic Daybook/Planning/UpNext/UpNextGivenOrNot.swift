//
//  UpNextGivenOrNot.swift
//  Cosmic Daybook
//
//  "Given or not?" in the Up next strip (plan "One lesson list on Today";
//  it replaced the "Were they given?" sheet): the plans from earlier school
//  days that were never recorded, each with Given (recorded on its planned
//  day for everyone on it) and Not given (the plan stays where it is and the
//  lesson goes back in the line). The first three show; "Show N more" opens
//  the rest. Nothing here is answered without a tap.
//

import SwiftUI

struct UpNextGivenOrNot: View {
    let model: UpNextTodayModel

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var showsAll = false
    @State private var failure: String?

    /// How many show before "Show N more".
    static let shownFirst = 3

    var body: some View {
        let items = model.unrecordedItems
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Given or not?")
                    .font(.caption.weight(.semibold))
                Text("Given records it on the day it was planned. Not given leaves the plan where it is.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(showsAll ? items : Array(items.prefix(Self.shownFirst))) { item in
                    row(item)
                }
                if items.count > Self.shownFirst {
                    Button(showsAll ? "Show fewer" : "Show \(items.count - Self.shownFirst) more") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                if let failure {
                    Text(failure).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func row(_ item: UpNextTodayModel.UnrecordedItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label(item)
                Spacer(minLength: 6)
                buttons(item)
            }
            VStack(alignment: .leading, spacing: 4) {
                label(item)
                buttons(item)
            }
        }
    }

    private func label(_ item: UpNextTodayModel.UnrecordedItem) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(item.lessonName).font(.caption.weight(.medium))
            Text("\(UpNextWords.shortDay(item.day)) · \(item.childNames)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private func buttons(_ item: UpNextTodayModel.UnrecordedItem) -> some View {
        HStack(spacing: 6) {
            Button("Given") { given(item) }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("\(item.lessonName) was given")
            Button("Not given") {
                failure = nil
                model.answerNotGiven(item, context: viewContext)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("\(item.lessonName) was not given")
        }
        .controlSize(.small)
        .lineLimit(1)
        .fixedSize()
    }

    private func given(_ item: UpNextTodayModel.UnrecordedItem) {
        failure = nil
        do {
            try model.answerGiven(item, context: viewContext, saveCoordinator: dependencies.saveCoordinator)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
    }
}
