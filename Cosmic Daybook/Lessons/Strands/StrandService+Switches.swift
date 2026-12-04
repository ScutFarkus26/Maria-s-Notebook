//
//  StrandService+Switches.swift
//  Cosmic Daybook
//
//  A strand's Whole class for now switch (`CDStrand.wholeClassForNow`; plan
//  "Library essentials", decision 2), set from Settings › Up next and MCP
//  `set_strand`. Nothing here saves; the caller saves, and on a failed save
//  refreshes the strands this returns.
//

import CoreData
import Foundation

nonisolated extension StrandService {

    /// Switches the strands to Whole class for now (or back to Small groups)
    /// and returns the ones that changed, so a caller with nothing changed
    /// needn't save.
    @discardableResult
    static func setWholeClassForNow(_ isOn: Bool, for strands: [CDStrand], now: Date = Date()) -> [CDStrand] {
        var changed: [CDStrand] = []
        for strand in strands where !strand.isDeleted && strand.wholeClassForNow != isOn {
            strand.wholeClassForNow = isOn
            strand.modifiedAt = now
            changed.append(strand)
        }
        return changed
    }
}
