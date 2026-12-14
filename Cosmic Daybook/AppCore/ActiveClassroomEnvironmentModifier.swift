import SwiftUI
import CoreData

/// Applies the currently selected classroom's Core Data context and dependency
/// graph to a scene. Resetting identity is intentional: fetch requests, view
/// models, and sheet state must not carry objects across classroom boundaries.
private struct ActiveClassroomEnvironmentModifier: ViewModifier {
    let workspaceStore: ClassroomWorkspaceStore

    func body(content: Content) -> some View {
        content
            .environment(\.managedObjectContext, workspaceStore.activeStack.viewContext)
            .environment(\.dependencies, workspaceStore.activeDependencies)
            .environment(\.isSampleClassroom, workspaceStore.isShowingSampleClass)
            .environment(\.notebookDependencies, workspaceStore.primaryDependencies)
            // Which parts of the Jewish school add-on show (Settings › Add-ons).
            .environment(\.judaicAddOn, JudaicAddOnSettings.shared.flags)
            // The Merged classes add-on, read from My Class (Settings › Add-ons).
            .environment(\.mergedClasses, MergedClassesAddOn.shared.current)
            // Keep identity outside the environment replacements so every
            // @FetchRequest controller is discarded before the new context is used.
            .id(workspaceStore.selection)
            // A switch never set follows whether My Class has Hebrew data.
            .task {
                JudaicAddOnSettings.shared.refreshHebrewData(
                    in: workspaceStore.primaryDependencies.coreDataStack.viewContext
                )
                MergedClassesAddOn.shared.refreshSignals(
                    in: workspaceStore.primaryDependencies.coreDataStack.viewContext
                )
            }
    }
}

extension View {
    func activeClassroomEnvironment(_ workspaceStore: ClassroomWorkspaceStore) -> some View {
        modifier(ActiveClassroomEnvironmentModifier(workspaceStore: workspaceStore))
    }
}
