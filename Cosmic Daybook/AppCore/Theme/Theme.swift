import SwiftUI

enum AppTheme {
    // MARK: - Fixed Font Sizes
    // Point sizes for the few places that need a fixed value. Prefer ScaledFont.
    enum FontSize {
        static let body: CGFloat = 14
        static let callout: CGFloat = 16
        static let caption: CGFloat = 13
    }

    // MARK: - Dynamic Type Scaled Fonts
    // These fonts scale with the user's preferred text size on iPhone and iPad.
    // On the Mac, where the text styles are 10-12 pt, the small ones keep a
    // fixed size that reads on a large display (Font.scaled, 2026-12-12):
    // captionSmall 12, caption 13, body 14, callout 16, titleSmall 17,
    // titleMedium 18, header 20. The large titles stay on their text styles.
    // CDNote: All properties marked nonisolated to allow access from Sendable closures (e.g., PhotosPicker)
    enum ScaledFont {
        /// Extra large title (32pt base) - scales with .largeTitle
        /// Uses .heavy weight for strong visual anchoring at display sizes (#10)
        nonisolated static var titleXLarge: Font {
            .system(.largeTitle, design: .rounded, weight: .heavy)
        }

        /// Large title (26pt base) - scales with .title
        nonisolated static var titleLarge: Font {
            .system(.title, design: .rounded, weight: .bold)
        }

        /// Header (24pt base) - scales with .title2
        /// Uses .bold for confident section boundaries (#9)
        nonisolated static var header: Font {
            .scaled(.title2, mac: 20, weight: .bold, design: .rounded)
        }

        /// Medium title (20pt base) - scales with .title3
        /// Uses .bold for confident section boundaries (#9)
        nonisolated static var titleMedium: Font {
            .scaled(.title3, mac: 18, weight: .bold, design: .rounded)
        }

        /// Small title (18pt base) - scales with .headline
        nonisolated static var titleSmall: Font {
            .scaled(.headline, mac: 17, weight: .semibold, design: .rounded)
        }

        /// Callout (16pt base) - scales with .callout
        /// Uses .default design + .medium weight (#5, #11)
        nonisolated static var callout: Font {
            .scaled(.callout, mac: 16, weight: .medium, design: .rounded)
        }

        /// Body text (14pt base) - scales with .subheadline
        /// Uses .default (SF Pro) design for reading comfort (#5)
        nonisolated static var body: Font {
            .scaled(.subheadline, mac: 14, design: .rounded)
        }

        /// Body text with semibold weight
        nonisolated static var bodySemibold: Font {
            .scaled(.subheadline, mac: 14, weight: .semibold, design: .rounded)
        }

        /// Caption (13pt base) - scales with .footnote
        /// Uses .default design + .light weight for clear separation from body (#5, #8)
        nonisolated static var caption: Font {
            .scaled(.footnote, mac: 13, weight: .light, design: .rounded)
        }

        /// Small caption (11pt base) - scales with .caption2
        /// Uses .default design + .light weight (#5, #8)
        nonisolated static var captionSmall: Font {
            .scaled(.caption2, mac: 12, weight: .light, design: .rounded)
        }

        /// Small caption with semibold weight
        nonisolated static var captionSmallSemibold: Font {
            .scaled(.caption2, mac: 12, weight: .semibold, design: .rounded)
        }

        /// Caption with semibold weight
        nonisolated static var captionSemibold: Font {
            .scaled(.footnote, mac: 13, weight: .semibold, design: .rounded)
        }

        /// Callout with semibold weight
        nonisolated static var calloutSemibold: Font {
            .scaled(.callout, mac: 16, weight: .semibold, design: .rounded)
        }

        /// Callout with bold weight
        nonisolated static var calloutBold: Font {
            .scaled(.callout, mac: 16, weight: .bold, design: .rounded)
        }

        /// Body text with bold weight
        nonisolated static var bodyBold: Font {
            .scaled(.subheadline, mac: 14, weight: .bold, design: .rounded)
        }

        // MARK: - Expanded Weight Palette (#1-4)

        /// Small caption with light weight - for the most receded text
        nonisolated static var captionSmallLight: Font {
            .scaled(.caption2, mac: 12, weight: .light, design: .rounded)
        }

    }
    
    // MARK: - Shadow Styles
    
    /// Standardized shadow styles for consistent depth and elevation
    struct ShadowStyle {
        let color: Color
        let radius: CGFloat
        let x: CGFloat
        let y: CGFloat
        
        /// Medium shadow for cards and elevated elements
        static let medium = ShadowStyle(
            color: .black.opacity(0.12),
            radius: 12,
            x: 0,
            y: 6
        )
    }

    // MARK: - Semantic Style Tokens (#24)
    // Purpose-named font tokens that encode intent rather than appearance.
    // Use these for new code instead of choosing between caption/captionSemibold/captionSmall.

    enum SemanticFont {
        /// Timestamps, "3 days ago", "last updated", relative dates
        nonisolated static var metadata: Font {
            .scaled(.caption2, mac: 12, weight: .light, design: .rounded)
        }

    }

    // MARK: - Surface Colors

    /// Platform-aware semantic surface colors. Use these instead of raw
    /// `NSColor`/`UIColor` references when filling pane and card backgrounds.
    enum Colors {
        /// Primary pane background. Maps to window background on macOS,
        /// secondary system background on iOS.
        nonisolated static var paneBackground: Color {
            #if os(macOS)
            return Color(NSColor.windowBackgroundColor)
            #else
            return Color(uiColor: .secondarySystemBackground)
            #endif
        }

        /// Background for a control-like surface that sits directly on a
        /// pane: sidebars, insight cards, list cards. Maps to control
        /// background on macOS, plain system background on iOS.
        ///
        /// Not the same pair as `Color.controlBackgroundColor()`, which
        /// takes the *secondary* system background on iOS.
        nonisolated static var controlBackground: Color {
            #if os(macOS)
            return Color(NSColor.controlBackgroundColor)
            #else
            return Color(uiColor: .systemBackground)
            #endif
        }

    }
}
