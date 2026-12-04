// ModelRowKinds+UpNextMarks.swift
// The backup rows of Up next's marks (format v49, schema 27; see
// ModelRowKinds.swift).

import CoreData
import Foundation

public typealias UpNextMarkDTO = ModelRow<UpNextMarkBackupRow>

/// One of Up next's marks: the ledger key it is kept under and its entry,
/// with `removedAt` set on a cleared one. Nothing older reads it, so
/// nothing needs filling.
public enum UpNextMarkBackupRow: ModelRowKind {
    public static let spec = ModelRowSpec("UpNextMark")
}
