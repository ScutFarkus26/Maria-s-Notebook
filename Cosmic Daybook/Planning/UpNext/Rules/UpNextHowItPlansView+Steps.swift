//
//  UpNextHowItPlansView+Steps.swift
//  Cosmic Daybook
//
//  More rules › Who goes first: the lead rules in order (Longest, Keep a
//  strand moving and Variety are built in, the others have a switch). Then
//  the apply bar.
//

import SwiftUI

extension UpNextHowItPlansView {
    // MARK: - Who goes first

    var whoGoesFirst: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Who goes first").font(.subheadline.weight(.semibold))
                Spacer()
                UpNextChangedTag(isChanged: leadChanged) {
                    model.draft.leadOrder = standard.leadOrder
                    model.draft.leadRulesOff = standard.leadRulesOff
                    model.draft.untouchedSchoolDays = standard.untouchedSchoolDays
                }
            }
            Text("Children are taken in this order. Drag a rule, or use the arrows, to change the order.")
                .font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                let order = model.draft.fullLeadOrder
                ForEach(Array(order.enumerated()), id: \.element) { index, rule in
                    leadRow(rule, index: index, count: order.count)
                }
            }
        }
    }

    private var leadChanged: Bool {
        model.draft.fullLeadOrder != standard.fullLeadOrder
            || model.draft.leadRulesOff != standard.leadRulesOff
            || model.draft.untouchedSchoolDays != standard.untouchedSchoolDays
    }

    private func leadRow(_ rule: UpNextLeadRule, index: Int, count: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if rule == .untouchedStrand {
                    UpNextRuleRow {
                        Text("A strand untouched for")
                        UpNextNumberPill(value: binding(\.untouchedSchoolDays), range: 1...20,
                                         label: "A strand untouched for",
                                         words: UpNextRulesWords.schoolDays)
                    }
                } else {
                    Text(rule.title).font(.callout)
                }
                if rule != .longest {
                    Text(rule.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            moveButtons(rule, index: index, count: count)
            if UpNextLeadRule.builtIn.contains(rule) {
                Text("built in").font(.caption).foregroundStyle(.secondary)
            } else {
                Toggle(rule.title, isOn: leadSwitch(rule)).labelsHidden()
            }
        }
        .padding(10)
        .background(Garden.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(model.draft.isOn(rule) ? 1 : 0.6)
        .draggable(rule.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let moved = items.first.flatMap(UpNextLeadRule.init(rawValue:)) else { return false }
            move(moved, to: index)
            return true
        }
        .accessibilityElement(children: .contain)
    }

    private func moveButtons(_ rule: UpNextLeadRule, index: Int, count: Int) -> some View {
        HStack(spacing: 0) {
            Button { move(rule, to: index - 1) } label: {
                Image(systemName: "chevron.up").frame(width: 24, height: 24).upNextHitTarget()
            }
                .disabled(index == 0)
                .accessibilityLabel("Move \(rule.title) up")
                .help("Move up")
            Button { move(rule, to: index + 1) } label: {
                Image(systemName: "chevron.down").frame(width: 24, height: 24).upNextHitTarget()
            }
                .disabled(index >= count - 1)
                .accessibilityLabel("Move \(rule.title) down")
                .help("Move down")
        }
        .buttonStyle(.borderless)
    }

    private func move(_ rule: UpNextLeadRule, to target: Int) {
        var order = model.draft.fullLeadOrder
        guard let from = order.firstIndex(of: rule) else { return }
        order.remove(at: from)
        order.insert(rule, at: min(max(0, target), order.count))
        model.draft.leadOrder = order
    }

    private func leadSwitch(_ rule: UpNextLeadRule) -> Binding<Bool> {
        Binding(
            get: { model.draft.isOn(rule) },
            set: { isOn in
                if isOn { model.draft.leadRulesOff.remove(rule) } else { model.draft.leadRulesOff.insert(rule) }
            }
        )
    }
}

// MARK: - When should this start?

/// The panel under More rules: what changed (in the basics or More rules),
/// Try it, the three start choices, and Undo after one is chosen.
struct UpNextRulesApplyBar: View {
    @Environment(\.managedObjectContext) private var viewContext
    let model: UpNextRulesModel
    let ledger: UpNextLedger

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.hasChanges {
                Text("What you changed").font(.subheadline.weight(.semibold))
                ForEach(model.changes, id: \.self) { line in
                    Label(line, systemImage: "pencil").font(.callout)
                }
                tryItSection
                if ledger.isSampleClass {
                    Text("This is the Sample Class, so you can try changes here but not put them into use. "
                        + "Change how Up next plans in My Class.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("When should this start?").font(.subheadline.weight(.semibold)).padding(.top, 4)
                    ViewThatFits(in: .horizontal) {
                        HStack { startButtons }
                        VStack(alignment: .leading) { startButtons }
                    }
                }
                Button("Forget these changes", role: .cancel) { model.discardDraft() }
                    .buttonStyle(.borderless)
            }
            if let line = model.appliedLine {
                HStack {
                    Label(line, systemImage: "checkmark.circle").font(.callout)
                    Spacer()
                    if model.undo != nil {
                        Button("Undo") { model.undoLast(context: viewContext, ledger: ledger) }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var tryItSection: some View {
        if let result = model.tryIt {
            VStack(alignment: .leading, spacing: 4) {
                Text("On \(model.nextDayName)").font(.subheadline.weight(.semibold))
                Text("Lessons: \(result.lessonsBefore) now, \(result.lessonsAfter) with these changes")
                Text("Children with no lesson: \(result.missingBefore) now, \(result.missingAfter) with these changes")
                if result.moves.isEmpty {
                    Text("Nobody's lesson moves.").foregroundStyle(.secondary)
                } else {
                    ForEach(result.moves, id: \.self) { Text("• " + $0) }
                }
            }
            .font(.callout)
            .padding(10)
            .background(Garden.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            Button("Try it on \(model.nextDayName)") { model.runTryIt(context: viewContext, ledger: ledger) }
                .buttonStyle(.bordered)
        }
    }

    @ViewBuilder private var startButtons: some View {
        Button("Today") { model.apply(.today, context: viewContext, ledger: ledger) }
            .help("Plan the rest of today again with these rules")
        Button("\(model.nextDayName) only") { model.apply(.tomorrowOnly, context: viewContext, ledger: ledger) }
            .help("Use these rules for one day, then go back")
        Button("Going forward") { model.apply(.goingForward, context: viewContext, ledger: ledger) }
            .buttonStyle(.borderedProminent)
            .help("Use these rules from \(model.nextDayName) on")
    }
}
