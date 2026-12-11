// WorkPrintLine.swift
// The words for each item on the printed work list (plan "Work page", step
// 5, still to be built). Danny, 2026-12-10, 11:00 PM: one line per item that
// the assistant can read aloud to the child as is: a small grey "Practice ·"
// or "Follow-up ·", the bold nickname (the lesson's classroom name, "Racks and
// tubes", else the lesson's name), a colon, and a short instruction to the
// child ("do a problem and write down what you used."). A follow-up's line is
// its plain rewrite, else its own text. Nothing stores these yet, so each
// says nothing for now. Where they could live: the plan's "Plain lines
// and nicknames: storage options".

import CoreData
import Foundation

enum WorkPrintLine {
    /// The classroom nickname of the lesson `work` came from, or nil, in
    /// which case the printout uses the lesson's name.
    static func nickname(for work: CDWorkModel) -> String? {
        nil
    }

    /// The short instruction to the child after the colon, written once per
    /// lesson, or nil to print the nickname alone.
    static func practiceLine(for work: CDWorkModel) -> String? {
        nil
    }

    /// A follow-up's plain rewrite (Claude's, each evening; the guide's own
    /// words kept), or nil to print its title as typed.
    static func plainTitle(for work: CDWorkModel) -> String? {
        nil
    }
}
