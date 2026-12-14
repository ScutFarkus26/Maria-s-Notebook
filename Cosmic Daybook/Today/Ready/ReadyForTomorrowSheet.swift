// ReadyForTomorrowSheet.swift
// "Ready for <day>" on its own (plan "Ready for tomorrow"): what Today's
// Wrap Up button opens when there is no school day to wrap up (a weekend,
// a day off), so the next school day can still be got ready.

import SwiftUI

struct ReadyForTomorrowSheet: View {
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var ready: ReadyForTomorrow?

    var body: some View {
        NavigationStack {
            List {
                ReadyForTomorrowSections(ready: ready, onLoad: reload, onChange: reload)
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .navigationTitle(ready?.title ?? "Wrap Up")
            .toolbar {
                // Nothing here is saved, so a plain close, not a confirm.
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close, action: onClose)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }

    private func reload() {
        ready = ReadyForTomorrow.load(context: viewContext)
    }
}
