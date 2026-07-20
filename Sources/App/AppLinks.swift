import Foundation

/// Legal and support URLs surfaced in the app.
///
/// App Review requires the purchase flow to carry functional links to both the
/// Terms of Use and the privacy policy, so these are referenced from
/// `FullGameView` and the settings sheet. `termsOfUse` is Apple's standard EULA
/// — hexadot ships no custom agreement, which is also why the App Store
/// description links the same URL.
enum AppLinks {
    static let privacyPolicy = URL(string: "https://iankainoa42.github.io/hexadot-support/privacy-policy.html")!
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let support = URL(string: "https://iankainoa42.github.io/hexadot-support/")!
}
