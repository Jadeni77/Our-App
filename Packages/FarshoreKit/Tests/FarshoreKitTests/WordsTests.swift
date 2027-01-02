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
        let needs = Need.allCases.flatMap { need in FeelingRules.Feeling.allCases.map { "farshore.feeling.\(need.rawValue).\($0)" } }
        let cards = Lesson.allCases.filter { ![.walk, .look, .run].contains($0) }.map { "farshore.need.\($0.rawValue).first" }
        let actions = Self.actions.map { "farshore.action." + $0.name }, missing = Game.Reply.Missing.allCases.map { "farshore.missing." + $0.rawValue } + SleepRules.Awake.allCases.map { "farshore.awake." + $0.rawValue }
            + DiggingRules.NotLevelled.allCases.map { "farshore.level." + $0.rawValue }
        // What holding does is only said where a tap does something else.
        let holds = Self.actions.filter { $0.isHeld && !$0.goesOn }.map { "farshore.action.\($0.name).hold" }, line = Fight.Note.allCases.map { "farshore.fishing." + $0.rawValue }
        let pack = Supply.allCases.flatMap { ["farshore.pack." + $0.rawValue, "farshore.pack.\($0.rawValue).of"] }
        let hours = FeelingRules.Hour.allCases.map { "farshore.hour." + $0.rawValue }
        let pictures = Settings.Picture.allCases.flatMap { ["farshore.picture." + $0.rawValue, "farshore.picture.\($0.rawValue).note"] }
        let guide = [false, true].flatMap { GuideList.lines(isLeftHanded: $0) }.map { "farshore.guide." + $0.key }
        return moments + hints + needs + cards + actions + missing + holds + line + pack + hours + pictures + guide + [false, true].map(Self.wakingUp) + Sharing.Step.allCases.map(\.line)
    }
    /// What somebody reads who has passed out.
    private static func wakingUp(atAShelter isHome: Bool) -> String {
        var island = IslandReport()
        island.isHomeAShelter = isHome
        return BlackoutView.body(island)
    }

    /// One of everything that can be on the button.
    private static let actions: [ContextualAction] = [
        .take(ForagePoint(id: 0, x: 0, z: 0, kind: .berries)), .take(ForagePoint(id: 0, x: 0, z: 0, kind: .spring)),
        .take(ForagePoint(id: 0, x: 0, z: 0, kind: .loose(.wood))), .take(ForagePoint(id: 0, x: 0, z: 0, kind: .loose(.stone))),
        .takeBack, .feed(UUID(), isOut: false), .feed(UUID(), isOut: true), .buildFire, .putOut(UUID(), isOut: false), .putOut(UUID(), isOut: true),
        .make(.axe), .make(.spear), .make(.spade), .make(.rod), .fish, .strike, .haul, .takeSpear, .takeMeat(0), .takeWhole(.crab(0)), .takeWhole(.hare(0)), .roast(UUID(), .meat), .roast(UUID(), .root), .take(ForagePoint(id: 0, x: 0, z: 0, kind: .vine)), .cutDown(0), .stop, .lift(LogName(tree: 0, n: 0)), .putDown, .burn(UUID(), isOut: false), .burn(UUID(), isOut: true),
        .buildShelter, .placeLog(UUID()), .takeLog(UUID()), .buildRack, .putIn(UUID(), .one(.wood)), .takeDown(UUID()), .buildTrap, .takeFromTrap(UUID()), .takeTrapDown(UUID()), .sleep(UUID()), .getUp, .dig, .level, .plant, .uproot(ForagePoint(id: -1, x: 0, z: 0, kind: .crop(isRipe: false)))
    ] + Supply.allCases.flatMap { [.takeOut(UUID(), $0), .takeLots(UUID(), $0)] }

    @Test(arguments: languages) func everyNameThatIsPutTogetherIsSomething(_ language: String) throws {
        let words = try words(language)
        for name in composed { #expect(words[name]?.isEmpty == false, "\(name) in \(language)") }
    }

    /// **Whoever passes out is told where they are going to wake up,** and that is not always at a fire.
    @Test(arguments: [("en", "fire", "shelter"), ("zh-Hans", "火", "木棚"), ("zh-Hant", "火", "木棚")]) func theyAreToldWhereTheyWakeUp(_ language: String, fire: String, shelter: String) throws {
        let words = try words(language), one = try #require(words[Self.wakingUp(atAShelter: false)]), other = try #require(words[Self.wakingUp(atAShelter: true)])
        #expect(one.contains(fire) && !one.contains(shelter), "\(one)")
        #expect(other.contains(shelter) && !other.contains(fire), "\(other)")
    }

    /// And every name that is written out in the code. It is read from the code itself, which
    /// is where it was before it was built.
    @Test func everyNameInTheCodeIsSomething() throws {
        let words = try words("en"), code = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/FarshoreKit").standardizedFileURL
        let files = try #require(FileManager.default.enumerator(at: code, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count > 60)
        var named = Set(composed)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for name in Self.namesWithRoomForSomething(in: text) {
                #expect(words[name] != nil, "\(name) in \(file.lastPathComponent)")
                named.insert(name)
            }
            for name in text.matches(of: /"(farshore\.[A-Za-z.]*[A-Za-z])"/).map({ String($0.1) }) {
                // How a picture is asked for, what the phone remembers, and queues.
                guard !["farshore.stage.ready", "farshore.stage.next", "farshore.landed", "farshore.settings", "farshore.wardrobe", "farshore.timber", "farshore.yard", "farshore.sound", "farshore.name", "farshore.island", "farshore.news"].contains(name) else { continue }
                #expect(words[name] != nil, "\(name) in \(file.lastPathComponent)")
                named.insert(name)
            }
        }
        #expect(Set(words.keys).subtracting(named).sorted() == [], "said nowhere")
    }

    /// Somebody's name is put into some of them. What the words are looked up by then has `%@` in every such place, and one too few or too many is as bad as another name.
    private static func namesWithRoomForSomething(in code: String) -> [String] {
        code.matches(of: /"farshore\.[A-Za-z.]*[A-Za-z] \\\(/).map { match in
            var name = "", depth = 0, rest = code[match.range.lowerBound...].dropFirst()
            while let letter = rest.first, depth > 0 || letter != "\"" {
                if depth == 0, rest.hasPrefix("\\(") {
                    name += "%@"
                    (depth, rest) = (1, rest.dropFirst(2))
                    continue
                }
                if depth == 0 { name.append(letter) } else if letter == "(" { depth += 1 } else if letter == ")" { depth -= 1 }
                rest = rest.dropFirst()
            }
            return name
        }
    }

    /// If something has to be done before an island goes on being kept the same, that is what is said. Everything else comes right by itself.
    @Test(arguments: [(CloudTrouble, Bool)]([(.noAccount, true), (.otherAccount, true), (.full, true), (.offline, false), (.busy(3), false), (.gone, false), (.other("?"), false)]))
    func whatOnlyTheyCanDoIsSaid(_ trouble: CloudTrouble, isTheirs: Bool) {
        for isHost in [true, false] { #expect(trouble.waiting(isHost: isHost) == (isTheirs ? trouble.line(isHost: isHost) : "farshore.share.waiting")) }
    }

    /// **Somebody's name goes into the sentence, and not into what that is looked up by.** What would be there then is "farshore.share.from Mei".
    @Test func aNameIsPartOfTheSentence() throws {
        func somebody(_ name: String, isHere: Bool, minutes: Double) -> SharedRecord.Member { .init(author: name, name: name, isHost: false, isHere: isHere, seenAt: now - minutes * 60) }
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(SharingList.invited(by: "Mei") == "Mei has invited you")
        #expect(CompanyLine.words([], now: now) == nil)
        #expect(CompanyLine.words([somebody("Mei", isHere: true, minutes: 1), somebody("Kim", isHere: false, minutes: 2)], now: now) == "Also on the island: Mei")
        #expect(CompanyLine.words([somebody("Mei", isHere: true, minutes: 1), somebody("Kim", isHere: true, minutes: 0)], now: now) == "Also on the island: Mei and Kim")
        // That was the game of somebody whose phone has gone flat.
        #expect(CompanyLine.words([somebody("Mei", isHere: true, minutes: 20), somebody("Kim", isHere: false, minutes: 30)], now: now) == "Mei was here 20 minutes ago")
        // The ones to choose from.
        let islands = Islands(in: try TemporaryStores.newStoreURL().deletingLastPathComponent())
        var other = try islands.new()
        #expect(islands.first.title == "Your own island" && other.title == "Another island")
        try other.keep(Share(place: .new(for: IslandDefinition.farshore02.assetName), host: "Mei"))
        #expect(other.title == "Mei's island")
    }

    /// Nobody writes a Chinese name with a gap after it, and nobody writes any other one in Chinese without.
    @Test(arguments: [("zh-Hans", "小梅的岛", "Jade 的岛", "小梅昨天来过", "小梅 5分钟前来过"), ("zh-Hant", "小梅的島", "Jade 的島", "小梅昨天來過", "小梅 5分鐘前來過")])
    func thereIsNoHoleBesideAName(_ language: String, chinese: String, other: String, yesterday: String, minutes: String) throws {
        let bundle = try #require(Bundle.module.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:))), locale = Locale(identifier: language), now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func island(_ name: String) -> String { SharingList.line("farshore.island.of \(name)", from: bundle) }
        func last(_ seconds: Double) -> String { SharingList.line("farshore.pause.company.last \("小梅") \(SharingList.ago(now - seconds, now: now, in: locale))", from: bundle) }
        #expect(island("小梅") == chinese)
        #expect(island("Jade") == other)
        #expect(last(86_400) == yesterday)
        #expect(last(300) == minutes)
    }

    /// Who is on the island with them, and when somebody was there last. A name and a time are put into it, and it is one sentence all the same.
    @Test(arguments: [("en", "Mei was here 5 minutes ago", "Mei was here yesterday"), ("zh-Hans", "Mei 5分钟前来过", "Mei 昨天来过"), ("zh-Hant", "Mei 5分鐘前來過", "Mei 昨天來過")])
    func whenSomebodyWasThereIsASentence(_ language: String, minutes: String, yesterday: String) throws {
        let words = try #require(try words(language)["farshore.pause.company.last %@ %@"]), now = Date(timeIntervalSinceReferenceDate: 800_000_000), locale = Locale(identifier: language)
        func said(_ seconds: Double) -> String { String(format: words, "Mei", SharingList.ago(now - seconds, now: now, in: locale)) }
        #expect(said(5 * 60 + 20) == minutes)
        #expect(said(86_400) == yesterday)
        // The other phone's clock may be ahead of this one, and nobody was there in a minute from now.
        #expect(said(-30) == said(60))
        #expect(said(2) == said(60))
    }

    /// The guide has numbers in it, and they are the rules' own.
    @Test(arguments: languages) func theGuideSaysWhatTheRulesSay(_ language: String) throws {
        let words = try words(language)
        func numbers(_ name: String) throws -> [Int] { try #require(words["farshore.guide." + name]).matches(of: /\d+/).compactMap { Int($0.0) } }
        #expect(try numbers("fire") == [FireRules.price.wood, FireRules.price.stone, PlacementRules.maxCampfires])
        #expect(try numbers("supplies") == [PackRules.most])
        #expect(try numbers("axe") == [Tool.axe.price.wood, Tool.axe.price.stone])
        #expect(try numbers("spear") == [Tool.spear.price.wood, Tool.spear.price.stone])
        #expect(try numbers("spade") == [Tool.spade.price.wood, Tool.spade.price.stone])
        #expect(try numbers("rod") == [Tool.rod.price.wood, Tool.rod.price.stone] && numbers("fish") == [PackRules.most])
        #expect(try numbers("meat") == [MeatRules.pieces, HareRules.pieces, CrabRules.pieces, PackRules.most])
        let meat = try #require(words["farshore.need.meat.first"])
        for pieces in [MeatRules.pieces, HareRules.pieces, CrabRules.pieces] { #expect(meat.contains(" \(pieces) "), "\(pieces)") }
        #expect(try numbers("logs") == [Int(LogRules.seconds / FireRules.secondsPerStick)])
        #expect(try numbers("shelter") == [ShelterRules.usual, ShelterRules.most])
        #expect(try #require(words["farshore.need.shelter.first"]).contains(" \(ShelterRules.usual) "))
        #expect(try numbers("rack") == [RackRules.price.wood, RackRules.price.stone])
        let rack = try #require(words["farshore.need.rack.first"])
        #expect(rack.matches(of: /\d+/).compactMap { Int($0.0) } == [RackRules.price.wood, RackRules.price.stone], "\(rack)")
        #expect(try numbers("trap") == [TrapRules.price.wood, HareRules.pieces, TrapRules.most])
        #expect(try #require(words["farshore.need.trap.first"]).contains(" \(TrapRules.price.wood) "))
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
    /// A figure is as narrow as the lettering has it.
    @MainActor
    @Test(arguments: languages.dropFirst()) func aChineseLineHasNoHolesInIt(_ language: String) throws {
        Typeface.light.register()
        let font = CTFontCreateWithName(Typeface.light.rawValue as CFString, 1, nil)
        func wide(_ row: Substring) -> Double {
            var units = Array(row.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
            CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count)
            return CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, nil, glyphs.count)
        }
        for name in composed.filter({ $0.hasPrefix("farshore.moment.") || $0.hasPrefix("farshore.need.") }) {
            let line = Text(named: name).lettering(50).fixedSize().environment(\.locale, Locale(identifier: language))
            let picture = ImageRenderer(content: line)
            picture.scale = 1
            let width = Double(try #require(picture.cgImage).width) / 50, rows = try #require(try words(language)[name]).split(separator: "\n")
            let letters = rows.map(wide).max() ?? 0
            #expect(letters > 0 && abs(width - letters) < 0.1, "\(name): \(letters) characters wide, room for \(width)")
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
            let people = row.matches(of: /(?:Freesound \d+ —|(?:Radio Aporee|Internet Archive) `[\w-]+` —|`, by) ([^,|]+?)(?:,| \|)/).map { String($0.1) }
            #expect(CreditsList.archives.contains { row.contains($0) }, "\(row)")
            // What the parks recorded has no name to it but theirs.
            #expect(!people.isEmpty || row.contains("National Park Service"), "nobody recorded \(row)")
            return people
        }
        #expect(Set(recordists) == Set(CreditsList.recordists))
        #expect(Set(CreditsList.recordists).count == CreditsList.recordists.count, "once each")
        // As many of them as there are recordings.
        #expect(recordists.count == list.matches(of: /Freesound \d+ —|`, by |(?:Radio Aporee|Internet Archive) `[\w-]+` —/).count)
    }

    /// **CC BY asks for four things**: who made it, where it is, what its licence is, and that it was changed. All of that is in the game, and
    /// the names are on the credits page besides.
    @Test func whoeverAsksToBeNamedIs() throws {
        let list = try String(contentsOf: try #require(Bundle.module.url(forResource: "ASSETS", withExtension: "md")), encoding: .utf8)
        // The deer are made from two works, and each of the two gulls and the hare from one.
        let works = list.split(separator: "\n").filter { $0.contains("| CC BY") }.map { row in
            row.matches(of: /"([^"]+)" by ([^,|`]+), at `(https:[^`]+)`/).map { (title: String($0.1), by: String($0.2), at: String($0.3)) }
        }
        #expect(works.map(\.count) == [2, 1, 1, 1], "\(works)")
        let said = try #require(LicencesList.texts.map(\.file).compactMap(LicencesList.text).first { $0.contains("Attribution 4.0") })
        for work in works.joined() {
            #expect(said.contains("\"\(work.title)\" by \(work.by)") && said.contains(work.at), "\(work)")
            #expect(CreditsList.animals.contains(work.by), "\(work.by)")
        }
        #expect(said.contains("https://creativecommons.org/licenses/by/4.0/") && said.contains("changed"))
    }

    /// Whoever scanned the fish gives it away and asks for nothing. They are on that page all the same.
    @Test func whoeverScannedTheFishIsThanked() throws {
        let list = try String(contentsOf: try #require(Bundle.module.url(forResource: "ASSETS", withExtension: "md")), encoding: .utf8)
        let row = try #require(list.split(separator: "\n").first { $0.hasPrefix("| `fish.mesh`") }), found = try #require(row.firstMatch(of: /" by ([^ ,|]+)/)), by = found.1.lowercased()
        #expect(CreditsList.animals.contains { $0.lowercased() == by }, "\(by)")
    }

    /// The strokes of an axe are theirs, and this is all that they ask for.
    @Test func carnegieMellonIsThanked() throws {
        let list = try String(contentsOf: try #require(Bundle.module.url(forResource: "ASSETS", withExtension: "md")), encoding: .utf8)
        #expect(list.contains(CreditsList.strokes) && CreditsList.strokes.contains("mocap.cs.cmu.edu") && CreditsList.strokes.contains("NSF EIA-0196217"))
    }
}
