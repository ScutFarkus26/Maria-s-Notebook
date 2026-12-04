import SwiftUI

/// The bottom bar's one big button: whatever has to happen next (Close
/// Arrival & Send, Close Arrival & Email, Send to ParentLocker, Email the
/// Front Desk, Sign In to ParentLocker, Send Again, Send an Update), full
/// width and at least `minHeight` tall, so it's found and hit without
/// looking twice (Assistant audit 2026-12-04, items 2 and 4). The bar shows
/// at most one at a time; while another holds the place (the Undo's line,
/// say), a row's own action shrinks to `AssistantCompactActionButton`.
struct AssistantPrimaryButton: View {
    let title: String
    let systemImage: String
    var tint: Color?
    let action: () -> Void
    @Environment(\.assistantShortScreen) private var shortScreen

    /// Apple's smallest comfortable tap target is 44 points; large controls
    /// draw about 50.
    static let minHeight: CGFloat = 44
    /// A label this tall inside a regular bordered button makes the button
    /// about 44 points, a full tap target.
    static let labelHeightInBorderedButton: CGFloat = 30

    init(_ title: String, systemImage: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: shortScreen ? Self.labelHeightInBorderedButton : nil)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(shortScreen ? .regular : .large)
        .frame(minHeight: Self.minHeight)
        .tint(tint)
        .transition(.opacity)
    }
}

/// A row's action while the big button's place is taken: the small capsule
/// the bar used before, so the bar doesn't grow by a second tall row.
struct AssistantCompactActionButton: View {
    let title: String
    let systemImage: String
    var tint: Color?
    let action: () -> Void

    init(_ title: String, systemImage: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(tint)
        .transition(.opacity)
    }
}

extension EnvironmentValues {
    /// An iPhone SE's short screen (`AssistantAttendanceView.hidesStatusBar`):
    /// the bar's big buttons are regular buttons 44 points tall rather than
    /// large ones, so eight rows of tiles still fit above them.
    @Entry var assistantShortScreen = false
}

/// A line that opens a menu: a small chevron after it, so it reads as
/// tappable (Assistant audit 2026-12-04, item 4).
struct AssistantMenuChevron: View {
    var body: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
