//
//  UpNextExceptionModelReader.swift
//  Cosmic Daybook
//
//  The type-or-say box's on-device reading (plan "Up next rules in
//  Settings", step 4): Apple's Foundation Models fills a fixed exception
//  form by guided generation. The model only fills in words; the app matches
//  names to the roster (`UpNextExceptionReading`) and nothing is saved until
//  Danny taps Add. When Apple Intelligence is off, not ready or not on this
//  device, or the reading fails, the box falls back to word-spotting and
//  opens the builder. Notebook only: the Daybook Assistant doesn't compile
//  this file.
//

import Foundation
import FoundationModels
import OSLog

@Generable
struct UpNextExceptionGeneratedForm {
    @Guide(description: "What kind of exception it is", .anyOf(UpNextExceptionReading.kinds))
    var kind: String

    @Guide(description: "The children's names exactly as written, one or two")
    var names: [String]

    @Guide(description: "How long it lasts", .anyOf(UpNextExceptionReading.spans))
    var span: String

    @Guide(description: "The weekday it happens on, such as Wednesday, or an empty string")
    var weekday: String

    @Guide(description: "For one_day: the date as YYYY-MM-DD, else an empty string")
    var date: String

    @Guide(description: "For until_date: the last day as YYYY-MM-DD, else an empty string")
    var until: String

    @Guide(description: "For until_date: the first day as YYYY-MM-DD if the note says when it starts, else empty")
    var from: String

    @Guide(description: "Which part of the day", .anyOf(UpNextExceptionReading.parts))
    var part: String

    @Guide(description: "For pause_subject: Math, Geometry, Language, Biology, Geography or History, else empty")
    var subject: String

    @Guide(description: "A few words of why, such as dentist or OT, else an empty string")
    var note: String
}

@MainActor
enum UpNextExceptionModelReader {
    /// Whether the on-device model can be asked now.
    static var isAvailable: Bool {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return false }
        return model.supportsLocale()
    }

    /// The form the model fills in, or nil when it can't (then the box
    /// word-spots instead).
    static func read(_ text: String, today: Date) async -> UpNextExceptionReading.Form? {
        guard isAvailable else { return nil }
        let todayWords = today.formatted(.dateTime.weekday(.wide).year().month().day())
        let instructions = """
            You turn a teacher's note about her class into one scheduling exception. Today is \(todayWords) \
            (\(UpNextLedger.dayString(today))). Kinds: unavailable (a child is out or busy), keep_apart (two \
            children never in one group), keep_with (two children together), two_in_half (a child may have two \
            lessons in one morning or afternoon), pause_subject (no lessons in a subject for a child). Use \
            one_day for a single date, every_week for a weekly pattern or anything open-ended, until_date when \
            the note gives an end. Copy names exactly as written. Never invent a name or a date.
            """
        let session = LanguageModelSession(instructions: instructions)
        do {
            let response = try await session.respond(to: text, generating: UpNextExceptionGeneratedForm.self)
            return form(from: response.content)
        } catch {
            Logger.app(category: "UpNext").info("Exception reading fell back: \(String(describing: error))")
            return nil
        }
    }

    private static func form(from generated: UpNextExceptionGeneratedForm) -> UpNextExceptionReading.Form {
        func word(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return UpNextExceptionReading.Form(
            kind: generated.kind,
            names: generated.names.compactMap(word),
            span: generated.span,
            weekday: word(generated.weekday),
            date: word(generated.date),
            until: word(generated.until),
            from: word(generated.from),
            part: generated.part,
            subject: word(generated.subject),
            note: word(generated.note)
        )
    }
}
