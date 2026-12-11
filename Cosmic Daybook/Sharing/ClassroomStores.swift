import CoreData

/// Which store a new classroom record goes into.
nonisolated enum ClassroomStores {
    /// Where a new record goes. Next to `neighbor` once that is saved.
    /// Otherwise by role: an assistant's records go straight into the shared
    /// store, where the classroom share is, as her attendance marks do
    /// (`CDAttendanceStore`); the guide's into the private store, from which
    /// `SharedStoreOrphanGuard` shares them. Nil with one store (tests, the
    /// Sample Class), where there is nothing to choose.
    static func destinationStore(
        for role: CDClassroomMembership.ClassroomRole,
        near neighbor: NSManagedObject? = nil,
        in context: NSManagedObjectContext
    ) -> NSPersistentStore? {
        guard let stores = context.persistentStoreCoordinator?.persistentStores, stores.count > 1 else { return nil }
        if let neighbor, !neighbor.objectID.isTemporaryID, let store = neighbor.objectID.persistentStore {
            return store
        }
        let wanted = role == .assistant ? CoreDataStack.sharedConfiguration : CoreDataStack.privateConfiguration
        return stores.first { $0.configurationName == wanted }
    }
}
