//
//  UpNextTakeOffSheet.swift
//  Cosmic Daybook
//
//  Not ready… / Not today… on a row with an Up next pick: which children
//  come off today's lesson. (Lived in UpNextRecordSheet.swift until the one
//  Given sheet replaced that sheet.)
//

import SwiftUI

/// Not ready… / Not today…: which children come off today's lesson.
struct UpNextTakeOffSheet: View {
    let model: UpNextTodayModel
    let request: UpNextTakeOff
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var chosen: Set<String> = []
    @State private var failure: String?
    @State private var struggling = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(request.card.children) { child in
                        Toggle(child.name, isOn: Binding(
                            get: { chosen.contains(child.id) },
                            set: { on in if on { chosen.insert(child.id) } else { chosen.remove(child.id) } }
                        ))
                    }
                } header: {
                    Text(request.card.lessonName)
                } footer: {
                    Text(request.notReady
                         ? "The lesson moves to the next school day and the group waits with her. "
                            + "After two days not ready, the others go ahead without her. "
                            + "Her practice stays open."
                         : "She's skipped today, deep in her work. It doesn't count as not ready.")
                }
                if request.notReady {
                    Section {
                        Toggle("Struggling: present it again", isOn: $struggling)
                    } footer: {
                        Text("Up next brings this lesson back first for her until it's given again.")
                    }
                }
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.scaled(.caption, mac: 12))
                }
            }
            .formStyle(.grouped)
            .navigationTitle(request.notReady ? "Not ready" : "Not today")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: apply).disabled(chosen.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 320)
        #endif
        .onAppear {
            if request.card.children.count == 1 { chosen = [request.card.children[0].id] }
        }
    }

    private func apply() {
        do {
            try model.takeOff(
                chosen, from: request.card, notReady: request.notReady, struggling: struggling, context: viewContext
            )
            onClose()
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the change. Try again."
        }
    }
}
