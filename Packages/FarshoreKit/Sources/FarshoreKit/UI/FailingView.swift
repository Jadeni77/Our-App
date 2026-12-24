import SwiftUI

/// What running out puts between you and the island: ice on the glass when you
/// are freezing, and the dark coming in from the sides when you are starving.
///
/// Everything else that failing does is done by the camera (`IslandLook.see`),
/// because everything else is a change in how you see. **There is no meter, ring
/// or number, here or anywhere:** the owner has been shown four rounds of those
/// and turned every one of them down.
///
/// Nothing in it is animated. Needs drain over minutes, so the values are the
/// animation already.
struct FailingView: View {
    let needs: SurvivalState

    /// By way of UIKit: SwiftUI's own `Image(_:bundle:)` does not find a picture
    /// that is a file and not in a catalogue, and shows nothing instead.
    private static let ice = UIImage(named: "frost", in: .module, with: nil) ?? UIImage()
    private static let dark = Gradient(stops: [
        .init(color: .black.opacity(0), location: 0), .init(color: .black.opacity(0.10), location: 0.25),
        .init(color: .black.opacity(0.38), location: 0.5), .init(color: .black.opacity(0.78), location: 0.78),
        .init(color: .black, location: 1)
    ])

    var body: some View {
        let sight = NeedSignalRules.sight(needs)
        ZStack {
            // Farther in the less there is left, and never so far that the way
            // ahead is lost: this is a warning, and it has to leave you able to
            // act on it.
            EllipticalGradient(gradient: Self.dark, startRadiusFraction: 0.42 - 0.22 * sight.dark, endRadiusFraction: 0.92 - 0.18 * sight.dark)
                .opacity(sight.dark)
            // Growing in from the edges: it begins off the glass.
            Image(uiImage: Self.ice).resizable()
                .scaleEffect(1.34 - 0.34 * sight.frost)
                .opacity(min(sight.frost * 1.6, 1) * 0.86)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
