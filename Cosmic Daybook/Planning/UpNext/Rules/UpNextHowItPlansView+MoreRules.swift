//
//  UpNextHowItPlansView+MoreRules.swift
//  Cosmic Daybook
//
//  Settings › Up next › 2 More rules (plan "Up next in three layers", step
//  6): plain sentences, each with its switch where the setting has one and
//  its numbers inline. Keep a strand moving, Variety and No strand waits
//  more than are built in (named in one line). Meetings sit at the end.
//

import SwiftUI

extension UpNextHowItPlansView {

    var moreRules: some View {
        UpNextRulesStep(
            number: 2, title: "More rules",
            detail: "Change a number or a switch, then try it on \(model.nextDayName) and choose when it starts."
        ) {
            whoGoesFirst
            Divider()
            herLessonRules
            Divider()
            groupRules
            Divider()
            whenThingsChangeRules
            Divider()
            secondLessonRules
            Divider()
            // The other class's own time: only while the Merged classes add-on is on.
            UpNextOwnTimeGroupView()
            alwaysOnRules
            Divider()
            meetings
        }
    }

    // MARK: - Her lesson

    private var herLessonRules: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpNextRuleRow {
                Toggle("No child goes more than", isOn: binding(\.childLimitOn)).fixedSize()
                UpNextNumberPill(value: binding(\.childLimitDays), range: 1...10,
                                 label: "No child goes without a lesson more than", words: UpNextRulesWords.schoolDays)
                    .disabled(!model.draft.childLimitOn)
                Text("without a lesson")
                tag(\.childLimitOn)
                tag(\.childLimitDays)
            }
            UpNextRuleRow {
                Toggle("Practice comes before the next lesson", isOn: binding(\.practiceFirst)).fixedSize()
                tag(\.practiceFirst)
            }
            if model.draft.practiceFirst {
                UpNextRuleRow {
                    Text("Practice untouched for")
                    UpNextNumberPill(value: binding(\.practiceStaleDays), range: 1...30,
                                     label: "Practice untouched for", words: UpNextRulesWords.days)
                    Text("asks \"Check she's ready\"")
                    tag(\.practiceStaleDays)
                }
            }
            UpNextRuleRow {
                Toggle("Wait for the lessons a lesson needs first", isOn: binding(\.usePrerequisites)).fixedSize()
                tag(\.usePrerequisites)
            }
        }
    }

    // MARK: - The group

    private var groupRules: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpNextRuleRow {
                Text("Best size from")
                UpNextNumberPill(value: binding(\.bestGroupFrom), range: 1...max(1, model.draft.largestGroup),
                                 label: "Best group size from") {
                    "\($0) to \(model.draft.largestGroup)"
                }
                tag(\.bestGroupFrom)
            }
            UpNextRuleRow {
                Text("One big group for Biology, Geography and History when")
                UpNextNumberPill(value: binding(\.bigGroupShare), range: 25...100, step: 25,
                                 label: "One big group when this share of the class is due",
                                 words: UpNextRulesWords.share)
                Text("of the class is due")
                tag(\.bigGroupShare)
            }
            UpNextRuleRow {
                Text("Hold a lone child up to")
                UpNextNumberPill(value: binding(\.waitForGroupDays), range: 0...5,
                                 label: "Hold a lone child up to", words: UpNextRulesWords.schoolDays)
                Text("so others can catch up")
                tag(\.waitForGroupDays)
            }
        }
    }

    // MARK: - When things change

    private var whenThingsChangeRules: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpNextRuleRow {
                Text("Half the group out: the lesson waits up to")
                UpNextNumberPill(value: binding(\.postpones), range: 0...3,
                                 label: "Half the group out: the lesson waits up to",
                                 words: UpNextRulesWords.schoolDays)
                tag(\.postpones)
            }
            UpNextRuleRow {
                Text("Not ready: the group waits up to")
                UpNextNumberPill(value: binding(\.groupWaitsDays), range: 0...5,
                                 label: "Not ready: the group waits up to", words: UpNextRulesWords.days)
                Text("then the others go ahead")
                tag(\.groupWaitsDays)
            }
            UpNextRuleRow {
                Text("After")
                UpNextNumberPill(value: binding(\.notReadyFlag), range: 1...5,
                                 label: "Not ready this many times asks you", words: UpNextRulesWords.times)
                Text("not ready on one lesson, ask me")
                tag(\.notReadyFlag)
            }
        }
    }

    // MARK: - A second lesson

    private var secondLessonRules: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpNextRuleRow {
                Toggle("A second lesson only in a different subject", isOn: binding(\.secondOtherSubject))
                tag(\.secondOtherSubject)
            }
            UpNextRuleRow {
                Toggle("A second lesson in a half day only if I ask, and warn me", isOn: binding(\.warnTwoInHalf))
                tag(\.warnTwoInHalf)
            }
        }
    }

    // MARK: - Always on, and the check-in

    private var alwaysOnRules: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpNextRuleRow {
                Text("No strand waits more than")
                UpNextNumberPill(value: binding(\.strandLimitWeeks), range: 1...8,
                                 label: "No strand waits more than", words: UpNextRulesWords.weeks)
                Text("built in").font(.caption).foregroundStyle(.secondary)
                tag(\.strandLimitWeeks)
            }
            UpNextRuleRow {
                Text("Ask \"Still need these?\" about special cases that stay, every")
                UpNextNumberPill(value: binding(\.checkInWeeks), range: 0...26,
                                 label: "Still need these? every") { $0 == 0 ? "Off" : UpNextRulesWords.weeks($0) }
                tag(\.checkInWeeks)
            }
            Text("Always on, so nothing stalls: keep each strand moving, mix subjects across days, and no strand "
                + "waits more than \(UpNextRulesWords.weeks(model.draft.strandLimitWeeks)).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Meetings

    private var meetings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meetings").font(.subheadline.weight(.semibold))
            MeetingSettingsView()
            Text("A child's own rhythm, on her page, overrides this. While she's new (her first six weeks, or "
                + "after a level change) she's met every week when the class meets less often.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .settingsAnchor(.meetings)
    }
}
