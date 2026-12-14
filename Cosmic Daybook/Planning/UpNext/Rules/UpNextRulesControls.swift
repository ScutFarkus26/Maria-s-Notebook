//
//  UpNextRulesControls.swift
//  Cosmic Daybook
//
//  The pieces Settings › Up next is built from (plans "Up next rules in
//  Settings" and "Up next in three layers"): a numbered part, a number in a
//  pill with − and +, and the small "changed · reset" tag a setting shows
//  when it isn't its standard value.
//

import SwiftUI

/// One part of the Up next page: "1  The basics", a line of what it does,
/// its rows. The AI assistant part wears a "+" in place of a number.
struct UpNextRulesStep<Content: View>: View {
    let badge: String
    let title: String
    var detail: String?
    var content: Content

    init(number: Int, title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(badge: "\(number)", title: title, detail: detail, content: content)
    }

    init(badge: String, title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.badge = badge
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(badge)
                    .font(.headline)
                    .foregroundStyle(Garden.accent)
                    .frame(width: 30, height: 30)
                    .background(Garden.accent.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                Text(title).font(.headline)
                    .accessibilityLabel(Int(badge).map { "Part \($0), \(title)" } ?? title)
                    .accessibilityAddTraits(.isHeader)
            }
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.18))
        )
    }
}

/// "− 5 school days +": a number with its unit, in a pill.
struct UpNextNumberPill: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    /// What the number is, for VoiceOver: "Largest group".
    var label: String?
    /// The words for a value: "5 school days".
    let words: (Int) -> String

    var body: some View {
        HStack(spacing: 4) {
            Button { value = max(range.lowerBound, value - step) } label: {
                Image(systemName: "minus").frame(width: 28, height: 28).upNextHitTarget()
            }
            .disabled(value <= range.lowerBound)
            .help("Less")
            Text(words(value))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 4)
            Button { value = min(range.upperBound, value + step) } label: {
                Image(systemName: "plus").frame(width: 28, height: 28).upNextHitTarget()
            }
            .disabled(value >= range.upperBound)
            .help("More")
        }
        .buttonStyle(.borderless)
        .padding(3)
        .background(Garden.paper, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.25)))
        // One adjustable element: swipe up or down to change it.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? "Number")
        .accessibilityValue(words(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }
}

/// "changed · reset": shown while a setting isn't its standard value.
struct UpNextChangedTag: View {
    let isChanged: Bool
    let reset: () -> Void

    var body: some View {
        if isChanged {
            Button(action: reset) {
                Text("changed · reset")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.green)
            .accessibilityLabel("Changed. Back to standard")
        }
    }
}

/// A row of words and controls that wraps on a narrow screen.
struct UpNextRuleRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(alignment: .leading, spacing: 6) { content }
        }
        .font(.callout)
    }
}

enum UpNextRulesWords {
    static func schoolDays(_ count: Int) -> String { count == 1 ? "1 school day" : "\(count) school days" }
    static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }
    static func weeks(_ count: Int) -> String { count == 1 ? "1 week" : "\(count) weeks" }
    static func times(_ count: Int) -> String { count == 1 ? "1 time" : "\(count) times" }

    /// "10:15", from minutes after midnight.
    static func clock(_ minutes: Int) -> String {
        let hour = minutes / 60 % 12 == 0 ? 12 : minutes / 60 % 12
        return "\(hour):" + String(format: "%02d", minutes % 60)
    }

    /// "half", "a third", "75%".
    static func share(_ percent: Int) -> String {
        switch percent {
        case 50: "half"
        case 100: "all"
        case 25: "a quarter"
        case 75: "three quarters"
        default: "\(percent)%"
        }
    }
}

/// The face of a small capsule button ("End", "Keep", "Undo", a weekday):
/// drawn at its small size, with the 44 points to tap inside the label, so a
/// tap beside the capsule still lands. Use with `.buttonStyle(.plain)`.
struct UpNextCapsuleLabel: View {
    enum Look {
        /// Tinted with the accent (End, Undo).
        case tinted
        /// Filled with the accent (Keep).
        case prominent
        /// A choice, as the chips are: filled and outlined while on.
        case choice(isOn: Bool)
    }

    let title: String
    var look: Look = .tinted

    var body: some View {
        Text(title)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(foreground)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(outline))
            .upNextHitTarget()
    }

    private var foreground: Color {
        switch look {
        case .tinted: Garden.accent
        case .prominent: .white
        case .choice: .primary
        }
    }

    private var fill: Color {
        switch look {
        case .tinted: Garden.accent.opacity(0.12)
        case .prominent: Garden.accent
        case .choice(let isOn): isOn ? Garden.accent.opacity(0.18) : Garden.paper
        }
    }

    private var outline: Color {
        switch look {
        case .tinted, .prominent: .clear
        case .choice(let isOn): isOn ? Garden.accent : Color.secondary.opacity(0.3)
        }
    }
}

extension View {
    /// At least 44 points to tap on iPhone and iPad, the glyph drawn as before.
    func upNextHitTarget() -> some View {
        #if os(iOS)
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        #else
        contentShape(Rectangle())
        #endif
    }
}
