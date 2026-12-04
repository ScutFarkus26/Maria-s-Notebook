// ModelRowKinds+Strands.swift
// The backup rows of the library's strands, each child's current Up next
// strands and each lesson's parsha connections (format v48, schema 26; see
// ModelRowKinds.swift).

import CoreData
import Foundation

public typealias StrandDTO = ModelRow<StrandBackupRow>
public typealias StrandPickDTO = ModelRow<StrandPickBackupRow>
public typealias ParshaConnectionDTO = ModelRow<ParshaConnectionBackupRow>

/// One strand of the library: its name and area as filed, its place among
/// the area's strands, and Danny's per-strand Up next switches. Lessons name
/// it by `strandID`. Nothing older reads it, so nothing needs filling.
public enum StrandBackupRow: ModelRowKind {
    public static let spec = ModelRowSpec("Strand")
}

/// One of a child's current Up next strands in a subject, naming the child
/// and the strand by id; an empty `strandID` is "no strand" chosen.
public enum StrandPickBackupRow: ModelRowKind {
    public static let spec = ModelRowSpec("StrandPick")
}

/// A lesson's tie to a parsha or chag, naming its lesson by `lessonID`; the
/// restore re-links it once the lessons are in.
public enum ParshaConnectionBackupRow: ModelRowKind {
    public static let spec = ModelRowSpec(
        "ParshaConnection",
        parentIDs: ["lessonID": "lesson"],
        parents: [ParentLink(key: "lessonID", relationship: "lesson")]
    )
}
