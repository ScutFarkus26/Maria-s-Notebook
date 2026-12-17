#if os(macOS)
import AppKit
import SwiftUI

/// A zero-size view that makes the List it sits in open a gap where a dragged
/// row will land, instead of drawing AppKit's thin blue insertion line.
///
/// On the Mac a SwiftUI List is an NSTableView, whose default drop feedback
/// is that line: the rows stay put and only a hairline says where the lesson
/// will go. `.gap` slides the rows apart as the drag moves, as iOS does, so
/// it's plain where the row lands. SwiftUI has no modifier for this, so the
/// probe walks up from itself to the table once it's in a window and sets the
/// style there. It touches only the table it's placed in.
struct TableDropGapStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> TableDropGapStyleView { TableDropGapStyleView() }
    func updateNSView(_ nsView: TableDropGapStyleView, context: Context) {}
}

final class TableDropGapStyleView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        var ancestor = superview
        while let view = ancestor, !(view is NSTableView) { ancestor = view.superview }
        guard let table = ancestor as? NSTableView,
              table.draggingDestinationFeedbackStyle != .gap else { return }
        table.draggingDestinationFeedbackStyle = .gap
    }

    // Never in the way of a click or a drag.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif
