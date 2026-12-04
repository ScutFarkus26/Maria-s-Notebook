import CoreData
import Foundation

// MARK: - Deduplicate Strands (schema 26)

nonisolated extension DataCleanupService {

    /// Two copies of one strand record (one id, two devices): the kept copy
    /// takes Danny's switches from either. "Whole class for now" on either
    /// stays on, since turning it off is the deliberate act a later edit
    /// makes on the kept copy; a mode or "needs first" the kept copy lacks is
    /// filled in. Its name, area and place are the kept copy's.
    static func mergeStrand(canonical: CDStrand, duplicate: CDStrand) {
        StrandService.fold(duplicate, into: canonical)
    }
}
