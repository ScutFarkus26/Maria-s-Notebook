import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension Color {
    /// Late's color: amber, dark enough to read as text on a light bar and
    /// the system orange in dark mode. The Daybook Assistant compiles this
    /// file but not Color+Adaptive, so the provider is built here, in a
    /// `nonisolated` function, so it can run on SwiftUI's render thread.
    #if canImport(UIKit)
    static let lateAmber = Color(uiColor: lateAmberPlatformColor())

    private nonisolated static func lateAmberPlatformColor() -> UIColor {
        UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark
                ? .systemOrange
                : UIColor(red: 0.74, green: 0.40, blue: 0.0, alpha: 1)
        }
    }
    #else
    static let lateAmber = Color(nsColor: lateAmberPlatformColor())

    private nonisolated static func lateAmberPlatformColor() -> NSColor {
        NSColor(name: nil) { @Sendable appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? .systemOrange
                : NSColor(red: 0.74, green: 0.40, blue: 0.0, alpha: 1)
        }
    }
    #endif
}
