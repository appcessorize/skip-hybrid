import Foundation

private final class SkipBundleToken {}

extension Bundle {
    /// Where Skip's resources live: the app itself when it runs on its own, its framework
    /// inside the fal demos app.
    static let skip = Bundle(for: SkipBundleToken.self)
}
