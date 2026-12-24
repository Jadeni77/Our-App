import Foundation

/// How loud a thing is to an ear, in the unit everything else that is played on a
/// phone is measured in: LUFS, as ITU-R BS.1770 has it. The tool that cuts the
/// sounds measures them the same way (`Tools/farshore-assets/sound.py`).
enum Loudness {
    private static let rate = 44_100.0

    /// - Parameters:
    ///   - sides: what each ear gets.
    ///   - window: how many seconds are looked at at a time. Whatever is ten
    ///     decibels down on the average of them is left out, so that a footstep is
    ///     not called quiet for the silence after it.
    static func of(_ sides: [[Float]], window: Double = 0.4) -> Double {
        let size = Int(window * rate), heard = sides.map { Filter.highPass(38.1355, q: 0.50033)(Filter.head($0.map(Double.init))) }
        var powers: [Double] = []
        for from in stride(from: 0, through: max(heard[0].count - size, 0), by: size / 4) {
            powers.append(heard.map { power($0[from..<min(from + size, $0.count)]) / Double(size) }.reduce(0, +))
        }
        let floor = powers.reduce(0, +) / Double(powers.count) * 0.1, loud = powers.filter { $0 > floor }
        return -0.691 + decibels(loud.reduce(0, +) / Double(max(loud.count, 1)))
    }

    /// How much of a sound is left without everything lower than that, in decibels.
    static func above(_ hertz: Double, in sound: [Float]) -> Double {
        let all = sound.map(Double.init), left = Filter.highPass(hertz)(Filter.highPass(hertz)(all))
        return decibels(power(left[...]) / power(all[...]))
    }

    private static func power(_ sound: ArraySlice<Double>) -> Double { sound.reduce(0) { $0 + $1 * $1 } }
    private static func decibels(_ power: Double) -> Double { 10 * log10(power + 1e-12) }

    private struct Filter {
        var b: SIMD3<Double>
        var a: SIMD2<Double>

        static func highPass(_ hertz: Double, q: Double = 0.7071) -> Filter {
            let k = tan(.pi * hertz / rate), all = 1 + k / q + k * k
            return Filter(b: SIMD3(1, -2, 1) / all, a: SIMD2(2 * (k * k - 1), 1 - k / q + k * k) / all)
        }

        /// Four decibels more of everything high, which is what a head in the way
        /// of a sound does to it.
        static let head = {
            let k = tan(.pi * 1681.974 / rate), q = 0.70718, up = pow(10, 3.99984 / 20), root = pow(up, 0.49966), all = 1 + k / q + k * k
            return Filter(b: SIMD3(up + root * k / q + k * k, 2 * (k * k - up), up - root * k / q + k * k) / all,
                          a: SIMD2(2 * (k * k - 1), 1 - k / q + k * k) / all)
        }()

        func callAsFunction(_ sound: [Double]) -> [Double] {
            var before = SIMD2<Double>.zero, came = SIMD2<Double>.zero
            return sound.map { x in
                let y = b.x * x + b.y * before.x + b.z * before.y - a.x * came.x - a.y * came.y
                (before, came) = (SIMD2(x, before.x), SIMD2(y, came.x))
                return y
            }
        }
    }
}
