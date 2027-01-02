import Foundation

/// How fish live, and what they are afraid of.
enum FishRules {
    /// So many of them live at each of their places. Metres from the middle of that to where they turn back, and from one to the next at least.
    static let school = 5, wide = 1.3, apart = 0.46
    /// Metres a second: back to the others when they are far from them, to a hook, and away from somebody.
    static let home = 0.9, curious = 0.7, flight = 2.7
    /// Metres that it gets ahead with every stroke of its tail.
    static let stroke = 0.30
    /// How far under the surface they swim, in metres, and how far from the sand they stay. And how deep the water is at least where they like to be.
    static let under = 0.30...0.60, sand = 0.20, shallow = 0.80

    /// Metres from somebody in the water at which all of them are off, and how deep somebody has to stand in it for that: nobody on the sand is a danger.
    static let shy = 3.4, wades = 0.15
    /// Metres from something that hits the water at which they are. Nothing that happens on land is their business.
    static func shock(of racket: DeerRules.Racket) -> Double { racket == .spear ? 4.5 : 0 }
    /// How deep it is where nobody sees them any more, seconds that they stay there, and metres from their place within which nobody may be in the water for
    /// them to come back.
    static let deep = 1.9, hiding = 14.0...26.0, alone = 5.0
    /// How far from where they are such a place can be for them to flee there, and how far from a hook for one to come by from there: some of the bays are wide, and shallow all over.
    static let refuge = 16.0, wander = 24.0
    /// Metres from a float that comes down at which one starts.
    static let start = 1.1

    /// Seconds from one that jumps to the next one of the same school, and how fast it leaves the water, in metres a second. It gets half a metre high.
    static let calm = 11.0...34.0, leap = 2.5...3.3, along = 1.25

    /// Metres from a hook within which somebody lives who may be curious.
    static let near = 9.0
    /// Metres from the hook to the middle of a fish that has its mouth there.
    static let nose = Double(FishKit.ahead) + 0.03

    /// Metres from somebody within which they are worked out at all. No fish can be seen from farther away.
    static let seen = 60.0
}
