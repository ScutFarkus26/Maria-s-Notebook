#if os(macOS)
import SwiftUI
import AppKit

/// Lets the Mac's Settings window be resized and remembers its size. SwiftUI
/// makes a `Settings` scene's window a fixed size; this view, placed behind
/// the window's content, turns resizing on once it's in the window.
/// (`EnsureResizableWindow` is for main windows only: it also registers them.)
struct SettingsWindowResizing: NSViewRepresentable {
    var minSize: NSSize

    func makeNSView(context: Context) -> SettingsWindowResizingView {
        let view = SettingsWindowResizingView()
        view.minSize = minSize
        return view
    }

    func updateNSView(_ nsView: SettingsWindowResizingView, context: Context) {
        nsView.minSize = minSize
    }
}

final class SettingsWindowResizingView: NSView {
    var minSize = NSSize(width: 760, height: 600)
    private weak var configuredWindow: NSWindow?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, window !== configuredWindow else { return }
        configuredWindow = window
        // Next turn of the run loop: changing the window during its first
        // layout pass can recurse.
        Task { @MainActor [weak self, weak window] in
            guard let self, let window else { return }
            window.styleMask.insert(.resizable)
            window.contentMinSize = self.minSize
            // Opens at the size it was left at.
            window.setFrameAutosaveName("CosmicDaybookSettingsWindow")
        }
    }
}

/// The line between the Settings sidebar and its pane. Drag it to make the
/// sidebar wider or narrower; the width is kept for next time by the caller.
struct SettingsSidebarResizeHandle: View {
    let width: CGFloat
    let range: ClosedRange<CGFloat>
    /// The width while dragging.
    let onChange: (CGFloat) -> Void
    /// The width where the drag let go.
    let onEnd: (CGFloat) -> Void

    @State private var startWidth: CGFloat?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(drag)
                    .accessibilityHidden(true)
            }
            .zIndex(1)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                if startWidth == nil { startWidth = width }
                onChange(clamped((startWidth ?? width) + value.translation.width))
            }
            .onEnded { value in
                onEnd(clamped((startWidth ?? width) + value.translation.width))
                startWidth = nil
            }
    }

    private func clamped(_ value: CGFloat) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
#endif
