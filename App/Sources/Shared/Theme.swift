import SwiftUI

/// Colours from Podcastappnew, plus the onboarding's display type.
enum Theme {
    static let accent = Color.accentColor
    static let subtleText = Color.secondary
    static let ad = Color.orange

    static func display(_ size: CGFloat) -> Font { .custom("Helvetica-Bold", size: size) }
    static func body(_ size: CGFloat) -> Font { .custom("Helvetica", size: size) }
}
