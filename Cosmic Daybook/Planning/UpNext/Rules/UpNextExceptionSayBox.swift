//
//  UpNextExceptionSayBox.swift
//  Cosmic Daybook
//
//  The box at the top of Special cases: type (or dictate) "Naomi is out
//  Wednesday afternoons for OT" and Read it. The on-device model, or plain
//  word-spotting when it can't, fills the form; the app matches the names
//  and asks which child when one name fits two. Shows what it understood,
//  then Add (opens the builder to check and save) — nothing is saved here.
//

import SwiftUI

struct UpNextExceptionSayBox: View {
    let roster: [UpNextExceptionChild]
    /// Opens the builder with the exception filled in.
    let open: (UpNextException) -> Void

    @State private var text = ""
    @State private var reading = false
    @State private var result: UpNextExceptionReading.Result?
    @State private var usedModel = false
    /// The reading under way, cancelled when the page goes away.
    @State private var readingTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tell Up next").font(.headline)
            HStack {
                TextField("Such as \"Naomi is out Wednesday afternoons for OT\"", text: $text, axis: .vertical)
                    .textFieldStyle(.bordered)
                    .textInputBorderShape(.roundedRectangle)
                    .lineLimit(1...3)
                    .onSubmit(read)
                Button(reading ? "Reading…" : "Read it", action: read)
                    .buttonStyle(.borderedProminent)
                    .disabled(reading || text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let result { understood(result) }
        }
        .padding(14)
        // Inside the Special cases card, so on the paper color.
        .background(Garden.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onDisappear {
            readingTask?.cancel()
            readingTask = nil
            reading = false
        }
    }

    @ViewBuilder private func understood(_ result: UpNextExceptionReading.Result) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(result.exception.sentence(names: name, today: Date())).font(.callout)
            Text(result.exception.thisWeek(today: Date())).font(.caption).foregroundStyle(.secondary)
            ForEach(result.questions, id: \.name) { question in
                HStack {
                    Text("Which \(question.name)?").font(.callout)
                    ForEach(question.choices, id: \.self) { id in
                        Button(name(id)) { choose(id, for: question) }.buttonStyle(.bordered)
                    }
                }
            }
            if !result.unknown.isEmpty {
                Text("No child on your roster is called "
                    + result.unknown.formatted(.list(type: .or)) + ". Choose her in the next step.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(usedModel ? "Read by Apple Intelligence: check each part."
                : "Read without Apple Intelligence: check each part.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Check and add…") {
                    open(result.exception)
                    self.result = nil
                    text = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(!result.questions.isEmpty)
                Button("Clear") { self.result = nil }.buttonStyle(.borderless)
            }
        }
        .padding(10)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var children: [UpNextExceptionReading.Child] {
        roster.map { UpNextExceptionReading.Child(id: $0.id, words: $0.words) }
    }

    private func name(_ id: String) -> String {
        roster.first { $0.id == id }?.name ?? "A child"
    }

    private func read() {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !reading else { return }
        reading = true
        readingTask = Task {
            let today = Date()
            let form = await UpNextExceptionModelReader.read(said, today: today)
            // The page went away while it read: nothing to show or open.
            guard !Task.isCancelled else { return }
            readingTask = nil
            usedModel = form != nil
            let filled = form ?? UpNextExceptionReading.guess(from: said, roster: children, today: today)
            let read = UpNextExceptionReading.exception(from: filled, roster: children)
            reading = false
            // Unsure, or nobody found: straight to the builder, filled in.
            if read.exception.children.isEmpty && read.questions.isEmpty {
                open(read.exception)
                text = ""
            } else {
                result = read
            }
        }
    }

    private func choose(_ id: String, for question: UpNextExceptionReading.Question) {
        guard var current = result else { return }
        if let index = current.exception.children.firstIndex(where: question.choices.contains) {
            current.exception.children[index] = id
        }
        current.questions.removeAll { $0 == question }
        result = current
    }
}
