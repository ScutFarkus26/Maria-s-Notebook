// LessonsFilterState.swift
// The library's search text, and a copy of it that follows ~200 ms after the
// last keystroke, so the search runs when typing pauses, not on every key.
// The chips are the library model's (`LibraryModel.chip`).

import Foundation
import SwiftUI

@Observable
final class LessonsFilterState {
    var searchText: String = "" {
        didSet {
            scheduleDebounce()
        }
    }

    // Debounced search text for filtering (updates ~200ms after user stops typing)
    private(set) var debouncedSearchText: String = ""

    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    private let debounceInterval: Duration = .milliseconds(200)

    init() {
        // Initialize debounced text to current search text
        debouncedSearchText = searchText
    }

    private func scheduleDebounce() {
        debounceTask?.cancel()
        debounceTask = Task {
            do {
                try await Task.sleep(for: debounceInterval)
                debouncedSearchText = searchText
            } catch {
                // Task was cancelled, ignore
            }
        }
    }
}
