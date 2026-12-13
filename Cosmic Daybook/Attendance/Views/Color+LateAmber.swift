import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension Color {
    /// Late's color: amber, dark enough to read as text on a light bar and
    /// the system orange in dark mode. Built through `adaptivePlatformColor`
    /// so the provider can run on SwiftUI's render thread (see Color+Adaptive).
    #if canImport(UIKit)
    static let lateAmber = Color(uiColor: Color.adaptivePlatformColor(
        light: UIColor(red: 0.74, green: 0.40, blue: 0.0, alpha: 1),
        dark: .systemOrange))
    #else
    static let lateAmber = Color(nsColor: Color.adaptivePlatformColor(
        light: NSColor(red: 0.74, green: 0.40, blue: 0.0, alpha: 1),
        dark: .systemOrange))
    #endif
}
