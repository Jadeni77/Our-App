import simd

/// The wind. It comes in from the sea all day long: whatever grows leans with it, and gulls stand with their bills to it.
enum Breeze {
    /// Which way it blows, in the world: (x, z), and as long as 1.
    static let way = SIMD2(0.86, -0.51)
}
