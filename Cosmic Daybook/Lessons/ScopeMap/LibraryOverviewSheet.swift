// LibraryOverviewSheet.swift
// The scope-and-sequence pill map, kept as the library's Overview (plan
// "Library essentials", Step 5): no longer the library's home, opened from
// its toolbar. Tapping a strand opens it in the library. Edit reorders an
// album's strands, as the map always has; a strand's rules open from its row.
// Area or Great Lesson is the View menu's on the Mac (`LibraryViewCommands`)
// and this sheet's menu on iPad.

import CoreData
import SwiftUI

struct LibraryOverviewSheet: View {
    let lessons: [CDLesson]
    let onSelectStrand: (ThreadKey) -> Void
    /// An album's visible strands in their new order.
    let onMoveStrands: (String, [String]) -> Void
    let onStrandRules: (ThreadKey) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext
    @AppStorage(UserDefaultsKeys.lessonsMapSpine) private var spineRaw: String = MapSpine.area.rawValue
    @State private var focusedArea: String?
    @State private var isEditing = false
    @State private var memo = MapLayoutMemo()

    private var spine: MapSpine { MapSpine(rawValue: spineRaw) ?? .area }

    var body: some View {
        NavigationStack {
            LessonsScopeMapView(
                layout: memo.layout(for: lessons, selectedArea: focusedArea, spine: spine, in: viewContext),
                selectedArea: focusedArea,
                spine: spine,
                isEditing: isEditing,
                onSelectThread: { key in
                    onSelectStrand(key)
                    dismiss()
                },
                onMoveSequences: onMoveStrands,
                onConfigureTrack: onStrandRules,
                onFocusArea: { focusedArea = $0 },
                onClearAreaFocus: {
                    focusedArea = nil
                    isEditing = false
                }
            )
            .navigationTitle("Overview")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    #if os(iOS)
                    Menu("Group By", systemImage: "rectangle.3.group") {
                        Picker("Group By", selection: $spineRaw) {
                            ForEach(MapSpine.allCases) { option in
                                Label(option.rawValue, systemImage: option.icon).tag(option.rawValue)
                            }
                        }
                    }
                    #endif
                    Button(isEditing ? "Done Moving" : "Move Strands",
                           systemImage: isEditing ? "checkmark" : "arrow.up.arrow.down") {
                        isEditing.toggle()
                    }
                    .help(isEditing ? "Finish moving strands" : "Drag strands into a new order")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 980, minHeight: 560, idealHeight: 720)
        #endif
    }
}

#if os(macOS)
/// View › Overview By: the Overview map's Area / Great Lesson switch.
struct LibraryViewCommands: Commands {
    @AppStorage(UserDefaultsKeys.lessonsMapSpine) private var spineRaw: String = MapSpine.area.rawValue

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Picker("Lesson Overview By", selection: $spineRaw) {
                ForEach(MapSpine.allCases) { option in
                    Text(option.rawValue).tag(option.rawValue)
                }
            }
        }
    }
}
#endif
