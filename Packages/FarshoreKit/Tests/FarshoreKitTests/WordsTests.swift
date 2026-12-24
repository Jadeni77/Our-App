import CoreText
import Foundation
import SwiftUI
import Testing
@testable import FarshoreKit

/// What the game says, in the three languages it says it in.
struct WordsTests {
    private static let languages = ["en", "zh-Hans", "zh-Hant"]

    private func words(_ language: String) throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    /// Every name that is put together as it is needed. The compiler cannot see
    /// one that is missing, and neither can Xcode: what is shown instead is the
    /// name itself, in large letters across the sky.
    private var composed: [String] {
        let moments = Moment.allCases.map { "farshore.moment." + $0.rawValue }
        let hints = [Lesson.walk, .look, .run].map { "farshore.hint." + $0.rawValue }
        let needs = Need.allCases.flatMap { need in
            ["farshore.need.\(need.rawValue).first"] + FeelingRules.Feeling.allCases.map { "farshore.feeling.\(need.rawValue).\($0)" }
        }
        let hours = FeelingRules.Hour.allCases.map { "farshore.hour." + $0.rawValue }
        let pictures = Settings.Picture.allCases.flatMap { ["farshore.picture." + $0.rawValue, "farshore.picture.\($0.rawValue).note"] }
        let guide = [false, true].flatMap { GuideList.lines(isLeftHanded: $0) }.map { "farshore.guide." + $0.key }
        return moments + hints + needs + hours + pictures + guide
    }

    @Test(arguments: languages) func everyNameThatIsPutTogetherIsSomething(_ language: String) throws {
        let words = try words(language)
        for name in composed { #expect(words[name]?.isEmpty == false, "\(name) in \(language)") }
    }

    @Test func nothingIsSaidInOneLanguageAndNotInAnother() throws {
        let english = try words("en")
        #expect(english.count > 60)
        for language in Self.languages.dropFirst() {
            let other = try words(language)
            #expect(Set(other.keys) == Set(english.keys), "\(language)")
            #expect(other.values.allSatisfy { !$0.isEmpty })
        }
    }

    /// **The lettering is cut down to the characters the game used when it was
    /// cut.** A new line with a new character in it is drawn with that one letter
    /// in another face, which nobody who does not read the language will notice.
    @Test(arguments: Typeface.allCases) func theLetteringHasEveryCharacter(_ face: Typeface) throws {
        face.register()
        let font = CTFontCreateWithName(face.rawValue as CFString, 20, nil)
        #expect(CTFontCopyPostScriptName(font) as String == face.rawValue, "it is not this font at all")
        var missing = Set<Character>()
        for language in Self.languages {
            for line in try words(language).values {
                for character in line where !character.isWhitespace {
                    var units = Array(String(character).utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
                    if !CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count) { missing.insert(character) }
                }
            }
        }
        #expect(missing.isEmpty, "run Tools/farshore-assets/type.py again for \(String(missing))")
    }

    /// **Every character of a Chinese line is as wide as every other one.** Left
    /// to itself the system puts half a character more after each comma and stop,
    /// which on a line across the sky looks like something has been left out.
    @MainActor
    @Test(arguments: languages.dropFirst()) func aChineseLineHasNoHolesInIt(_ language: String) throws {
        for name in composed.filter({ $0.hasPrefix("farshore.moment.") || $0.hasPrefix("farshore.need.") }) {
            let line = Text(named: name).lettering(50).fixedSize().environment(\.locale, Locale(identifier: language))
            let picture = ImageRenderer(content: line)
            picture.scale = 1
            let width = Double(try #require(picture.cgImage).width) / 50, letters = Double(try words(language)[name]?.count ?? 0)
            #expect(letters > 0 && abs(width - letters) < 0.1, "\(name): \(letters) characters, room for \(width)")
        }
    }
}

/// F9: nothing ships that is not written down, with where it came from and what
/// it may be used for.
struct ProvenanceTests {
    @Test func everyFileInTheGameIsWrittenDown() throws {
        let folder = try #require(Bundle.module.resourceURL)
        let list = try String(contentsOf: folder.appending(path: "ASSETS.md"), encoding: .utf8)
        // Everything between backticks that names a file, `*` and all.
        let named = list.split(separator: "`").map(String.init).filter { $0.contains(".") && !$0.contains(" ") }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { try !($0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory ?? false) }
            .map(\.lastPathComponent).filter { !["ASSETS.md", "Info.plist"].contains($0) }
        #expect(files.count > 20)
        for file in files { #expect(named.contains { fnmatch($0, file, 0) == 0 }, "\(file) is not in ASSETS.md") }
    }

    /// Both licences ask to go wherever the work goes, which is into the app and
    /// not only into the repository.
    @Test func theLicencesThatAskToBeCarriedAre() throws {
        let shown = LicencesList.texts.map { LicencesList.text($0.file) ?? "" }
        for said in ["Permission is hereby granted", "SIL OPEN FONT LICENSE"] { #expect(shown.contains { $0.contains(said) }, "\(said)") }
    }

    /// Nobody asks for it, and it is their work all the same: whoever recorded a
    /// sound the game plays is on the page that says whose work the game is,
    /// wherever it was found.
    @Test func everybodyWhoRecordedSomethingIsThanked() throws {
        let list = try String(contentsOf: try #require(Bundle.module.url(forResource: "ASSETS", withExtension: "md")), encoding: .utf8)
        let rows = list.split(separator: "\n").filter { $0.hasPrefix("| `sound-") }
        #expect(rows.count > 15)
        let recordists = rows.flatMap { row in
            let people = row.matches(of: /(?:Freesound \d+ —|`, by) ([\w.]+)/).map { String($0.1) }
            #expect(CreditsList.archives.contains { row.contains($0) }, "\(row)")
            // What the parks recorded has no name to it but theirs.
            #expect(!people.isEmpty || row.contains("National Park Service"), "nobody recorded \(row)")
            return people
        }
        #expect(Set(recordists) == Set(CreditsList.recordists))
        #expect(Set(CreditsList.recordists).count == CreditsList.recordists.count, "once each")
    }
}
