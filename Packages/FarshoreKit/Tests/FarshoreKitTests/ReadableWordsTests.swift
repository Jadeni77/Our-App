import SwiftUI
import Testing
import UIKit
@testable import FarshoreKit

/// Words that stand on the picture itself, with nothing behind them: the lines across the
/// sky, which come at dawn, at dusk and when night falls, when there is most to see up
/// there, and the small ones beside a button and under a thumb.
@MainActor
struct ReadableWordsTests {
    /// The smallest phone there is on its side, in points.
    nonisolated static let wide = 667, high = 375, dotsToAPoint = 2
    /// How light it is behind them where it is lightest: close to a low sun, and on dry
    /// sand at noon.
    nonisolated static let glow = 0.96, sand = 0.85

    /// Words on something that is equally light all over: how light every dot of it is, 0 to 1.
    struct Picture {
        let light: [Double], back: Double, wide = ReadableWordsTests.wide * dotsToAPoint, high = ReadableWordsTests.high * dotsToAPoint

        @MainActor init(_ words: some View, on back: Double, in language: String, size: DynamicTypeSize = .large) throws {
            Typeface.allCases.forEach { $0.register() }
            let view = words.frame(width: CGFloat(ReadableWordsTests.wide), height: CGFloat(ReadableWordsTests.high))
                .background(Color(white: back)).environment(\.locale, Locale(identifier: language)).environment(\.dynamicTypeSize, size)
            let renderer = ImageRenderer(content: view)
            renderer.scale = CGFloat(dotsToAPoint)
            let image = try #require(renderer.cgImage)
            #expect(image.width == wide && image.height == high)
            var bytes = [UInt8](repeating: 0, count: wide * high * 4)
            CGContext(data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
            let linear = (0...255).map { Self.linear(Double($0) / 255) }
            light = stride(from: 0, to: bytes.count, by: 4).map { dot in
                let red = linear[Int(bytes[dot])], green = linear[Int(bytes[dot + 1])], blue = linear[Int(bytes[dot + 2])]
                return 0.2126 * red + 0.7152 * green + 0.0722 * blue
            }
            self.back = back
        }

        static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }

        /// How much of the light behind them is gone, of 1, over that part of the picture.
        func gone(x: Range<Int>, y: Range<Int>) -> Double {
            let whole = Self.linear(back), scale = dotsToAPoint
            var (sum, count) = (0.0, 0)
            for row in y.lowerBound * scale..<y.upperBound * scale {
                for column in x.lowerBound * scale..<x.upperBound * scale { sum += max(1 - light[row * wide + column] / whole, 0); count += 1 }
            }
            return sum / Double(count)
        }
    }

    /// How much lighter the letters are than what is close round them, as the people who
    /// write the rules for readable pages count it. On black there is nothing to be seen
    /// but the letters, which is how it knows where they are.
    static func contrast(_ words: some View, on back: Double, in language: String) throws -> Double {
        let letters = try Picture(words, on: 0, in: language), picture = try Picture(words, on: back, in: language)
        var (inside, dots, round, others) = (0.0, 0, 0.0, 0)
        let isLetter = (letters.light.max() ?? 1) * 0.7
        for row in 0..<picture.high {
            let line = row * picture.wide..<(row + 1) * picture.wide, at = line.filter { letters.light[$0] > isLetter }
            guard !at.isEmpty else { continue }
            for dot in at { inside += picture.light[dot]; dots += 1 }
            var next = 0
            for dot in line {
                while next < at.count, at[next] < dot { next += 1 }
                let near = min(next < at.count ? at[next] - dot : .max, next > 0 ? dot - at[next - 1] : .max)
                if (3...9).contains(near) { round += picture.light[dot]; others += 1 }
            }
        }
        guard dots > 0, others > 0 else { return 0 }
        return (inside / Double(dots) + 0.05) / (round / Double(others) + 0.05)
    }

    /// Letters of this size need to be three times as light as what is behind them.
    @Test(arguments: Moment.allCases, ["en", "zh-Hans"]) func aLineCanBeReadCloseToTheSun(_ moment: Moment, _ language: String) throws {
        let contrast = try Self.contrast(MomentLine(moment: moment), on: Self.glow, in: language)
        #expect(contrast > 3)
    }

    /// And small ones four and a half times.
    @Test(arguments: ["action.drink", "action.buildFire", "action.takeBack", "hint.look", "hint.run"], ["en", "zh-Hans"]) func aLabelCanBeReadOnSand(_ name: String, _ language: String) throws {
        let label = Text(named: "farshore." + name).lettering(17, .medium, relativeTo: .body).tracking(1).foregroundStyle(Theme.bone).smoked()
        let contrast = try Self.contrast(label, on: Self.sand, in: language)
        #expect(contrast > 4.5)
    }

    /// Nor may what else a button can do, or why it did not, be lost on it. Those are smaller
    /// still, and one of them is the colour of embers.
    @Test(arguments: [("action.putOut.hold", false), ("action.putOut.hold", true), ("missing.both", true), ("level.already", true)], ["en", "zh-Hans"]) func aSmallLineCanBeReadOnSand(_ note: (name: String, isLoud: Bool), _ language: String) throws {
        let contrast = try Self.contrast(ButtonNote(name: "farshore." + note.name, isLoud: note.isLoud).smoked(), on: Self.sand, in: language)
        #expect(contrast > 4.5)
    }

    /// It takes its dark from close round itself. There used to be a band behind it that
    /// took a third of the light off the whole picture.
    @Test(arguments: Moment.allCases, ["en", "zh-Hans"]) func aLineLeavesTheSkyAsItIs(_ moment: Moment, _ language: String) throws {
        let picture = try Picture(MomentLine(moment: moment), on: Self.glow, in: language), all = picture.gone(x: 0..<Self.wide, y: 0..<Self.high)
        let below = picture.gone(x: 0..<Self.wide, y: 190..<Self.high), left = picture.gone(x: 0..<30, y: 0..<Self.high), right = picture.gone(x: Self.wide - 30..<Self.wide, y: 0..<Self.high)
        #expect(all < 0.075)
        #expect(below < 0.005 && left < 0.02 && right < 0.02)
    }

    /// A tap on a button that does nothing at the moment would look like a broken one.
    @Test func aButtonThatCannotBePressedLooksLikeIt() throws {
        func brightest(isOff: Bool) throws -> Double {
            let button = Button {} label: { Text("farshore.share.again", bundle: .module) }.buttonStyle(OutlinePress()).disabled(isOff)
            return try Picture(button, on: 0.1, in: "en").light.max() ?? 0
        }
        let (on, off) = (try brightest(isOff: false), try brightest(isOff: true))
        #expect(on > 0.6 && off < on / 2 && off > 0.05, "\(on) and \(off)")
    }

    /// Where there is a second row it is because the line says so, however large the player
    /// has asked for letters to be. Left to itself the first thing the game ever says ended
    /// in two words on a row of their own.
    @Test(arguments: Moment.allCases, ["en", "zh-Hans", "zh-Hant"]) func aLineBreaksWhereItSaysSo(_ moment: Moment, _ language: String) throws {
        let table = try #require(Bundle.module.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
        let words = try #require((NSDictionary(contentsOf: table) as? [String: String])?["farshore.moment." + moment.rawValue])
        for size in [DynamicTypeSize.large, Theme.largestText] {
            let picture = try Picture(MomentLine(moment: moment), on: 0, in: language, size: size)
            let lit = (0..<picture.high).filter { row in picture.light[row * picture.wide..<(row + 1) * picture.wide].contains { $0 > 0.6 } }
            // Four points with nothing in them is more than there is inside of any letter.
            let rows = zip(lit, lit.dropFirst()).filter { $1 - $0 > 4 * Self.dotsToAPoint }.count + 1
            #expect(rows == words.split(separator: "\n").count && rows <= 2, "\(rows) rows at \(size)")
        }
    }

    /// **What the game stops for is there to its end,** on the smallest phone and with the largest letters as well: what to do about it is always the last of it.
    @Test(arguments: ["en", "zh-Hans", "zh-Hant"]) func aCardIsThereToItsEnd(_ language: String) throws {
        guard #available(iOS 18, *) else { return }
        for size in [DynamicTypeSize.large, Theme.largestText] {
            let cards = Lesson.allCases.filter { ![.walk, .look, .run].contains($0) }, seen = cards.map { Self.isCutOff(LessonCard(lesson: $0) {}, in: language, size: size) }
            let cut = zip(cards, seen).filter { $1 != false }.map { "\($0): \($1.map(String.init) ?? "nothing there")" }
            #expect(cards.count == 14 && cut.isEmpty, "at \(size): \(cut)")
        }
    }

    private final class Seen: @unchecked Sendable { var isCut: Bool? }
    /// Whether some of that text has had to be left out, on the smallest phone. `nil` if there is none at all.
    @available(iOS 18, *) private static func isCutOff(_ words: some View, in language: String, size: DynamicTypeSize) -> Bool? {
        Typeface.allCases.forEach { $0.register() }
        // On some of them the bar at the lower edge takes 21 points of it.
        let seen = Seen(), window = UIWindow(frame: CGRect(x: 0, y: 0, width: wide, height: high - 21))
        let host = UIHostingController(rootView: words.environment(\.locale, Locale(identifier: language)).environment(\.dynamicTypeSize, size).onPreferenceChange(Text.LayoutKey.self) { all in
            seen.isCut = all.isEmpty ? nil : all.contains { $0.layout.isTruncated }
        })
        // Or what is free is what an upright phone has.
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        return seen.isCut
    }
}
