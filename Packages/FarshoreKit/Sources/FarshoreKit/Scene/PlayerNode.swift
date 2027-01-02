import Foundation
import SceneKit
import simd

/// Where the player is, and the body they are wearing.
///
/// **No physics body** — the ground is a height function, so standing on it is
/// one sample rather than a simulation. That is far cheaper, exactly
/// reproducible, and it cannot fall through the world.
public final class PlayerNode: SCNNode {
    public private(set) var worldX: Double = 0
    public private(set) var worldZ: Double = 0

    /// Which way the body is pointing, in the same `(sin, cos)` world
    /// convention `LocomotionRules` documents. Distinct from `heading`, which
    /// is where the *camera* looks: walking backward relative to where you are
    /// looking still faces the body the way it is walking.
    public private(set) var facing: Double = 0
    /// Where they are to look, and how fast they are turning there, in radians per second.
    private var bearing = 0.0, turning = 0.0

    private(set) var person: Person?
    private(set) var velocity: SIMD2<Double> = .zero
    /// Metres a second that they really get on. A slope, the water or a rock in their way has a say in that, and none in how fast they mean to go.
    private(set) var pace = 0.0
    /// How far the ground has turned them aside from the way they want to go. It follows the
    /// steps slowly, because each of them finds its own way along a wall.
    private var aside = 0.0
    /// What there was to hear of them in the last frame.
    private(set) var heard = Person.Sounds()
    /// What they have been asked to do with their hands and are not done with, in that order.
    private(set) var errands: [Errand] = []
    /// What there was to hear of those in the last frame.
    private(set) var noises: [Noise] = []
    /// What they have put away whole in the last frame.
    private(set) var caught: [Catch] = []
    /// Whether their thumb was on the stick in the last frame.
    private var isPushed = false
    /// Where the edge of their axe goes into the tree that they cut down, in the world: where it did
    /// with the last stroke, and where it will with the next. Whoever knows the tree says so.
    var edge: (last: SIMD3<Float>, next: SIMD3<Float>)?
    /// Where the blade of their spade went in last from where they stand, in the world, and where the earth went from there.
    private var dug: Digging.Goal?
    /// What they aim their spear at, in the world. Whoever knows what is in the middle of the picture says so.
    var mark: SIMD3<Double>?
    /// The log that they have, and how it lay there. Or have just let go of: until their hands are beside them again.
    private var log: (name: LogName, lie: simd_float4x4, carrying: Carrying)?
    /// Where that is to be in a shelter, or was, as which part of it, and what it is put on, in the world.
    private var seat: Seat?
    struct Seat { let kind: Raising.Kind, lie: simd_float4x4, on: SIMD3<Float> }
    /// How high the water has been on them, and how wet that still is.
    private var tide = (line: -1000.0, wet: 0.0)

    public override init() {
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Changes bodies. The old one has to be taken out of the scene and not
    /// just forgotten: its parent holds on to it, so it would keep standing at
    /// the player's feet.
    func wear(_ person: Person?) {
        self.person?.node.removeFromParentNode()
        self.person = person
        guard let person else { return }
        addChildNode(person.node)
        person.node.simdOrientation = simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0))
        if bed != nil { layDown() }
        // Whoever comes instead of somebody who was just getting down beside a deer begins with that again.
        if let first = errands.first, first.prey != nil, !first.isReached { errands[0].isBegun = false }
    }

    public func place(x: Double, z: Double, facing: Double? = nil, on terrain: Terrain) {
        worldX = x
        worldZ = z
        velocity = .zero
        aside = 0
        (errands, noises, log, seat, bed) = ([], [], nil, nil, nil)
        person?.getUp()
        if let facing { self.facing = facing }
        (bearing, turning) = (self.facing, 0)
        person?.node.simdTransform = simd_float4x4(simd_quatf(angle: Float(self.facing), axis: SIMD3(0, 1, 0)))
        settle(on: terrain)
    }

    // MARK: - Asleep

    /// How the ground is that they lie on, in their own space: how much higher it is there than where they are, and which way is up. `nil` while
    /// they are on their feet.
    private var bed: (high: Float, up: SIMD3<Float>)?
    var isAsleep: Bool { bed != nil }
    /// The shelter that they are down in front of, and about to lie in.
    var isAtBed: Errand.Site? { errands.first.flatMap { $0.isBegun ? $0.bed : nil } }

    /// Asleep there, with their face that way, until they are put somewhere else.
    func lie(at spot: SIMD2<Double>, facing: Double, on terrain: Terrain) {
        place(x: spot.x, z: spot.y, facing: facing, on: terrain)
        let ahead = SIMD2(sin(facing), cos(facing)), left = SIMD2(ahead.y, -ahead.x)
        // Somebody lying down is on all of it at once. So they lie as it is on the whole, and not as it is under one spot.
        var (all, tilt, square) = (0.0, SIMD2<Double>.zero, SIMD2<Double>.zero)
        let alongs = [-0.7, -0.35, 0, 0.35, 0.7], acrosses = [-0.24, 0, 0.24], middle = Self.middle
        for along in alongs {
            for across in acrosses {
                let at = spot + left * (middle.x + along) + ahead * (middle.y + across), high = terrain.height(atX: at.x, z: at.y)
                all += high
                tilt += SIMD2(along, across) * high
                square += SIMD2(along * along, across * across)
            }
        }
        let slope = tilt / square, level = all / Double(alongs.count * acrosses.count) - simd_dot(slope, middle)
        bed = (Float(level - terrain.height(atX: spot.x, z: spot.y)), simd_normalize(SIMD3(Float(-slope.x), 1, Float(-slope.y))))
        layDown()
    }
    /// The middle of somebody who lies there, from where they are: so far to their left, and so far ahead.
    private static let middle = SIMD2(-0.04, 0.14)

    private func layDown() {
        guard let bed, let person else { return }
        person.lieDown()
        person.node.simdOrientation = simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0)) * simd_quatf(from: SIMD3(0, 1, 0), to: bed.up)
        person.node.simdPosition = SIMD3(0, bed.high, 0)
    }

    /// There, on one knee, and about to get up, so many seconds from now.
    func wakeUp(at spot: SIMD2<Double>, facing: Double, on terrain: Terrain, after seconds: Double) {
        place(x: spot.x, z: spot.y, facing: facing, on: terrain)
        person?.wakeUp(after: seconds)
    }

    /// How far ahead of their feet somebody's hands are, down on one knee.
    static let arm = 0.55
    /// How far off they kneel from something that is as high as their boots: so far, or as far as it takes for those.
    var kneeling: Double { max(Self.arm, person?.room ?? 0) }
    /// How fast they go up to something of themselves. It is only ever a few steps.
    private static let pace = 2.0
    /// How deep the water is at most where they get down on one knee. In deeper water what they
    /// left there floats at least as high as their knees.
    private static let shallow = 0.3

    /// The deer that they have their hands on.
    var prey: Kill? { errands.first.flatMap { $0.isReached || $0.isBegun && person?.hands == nil ? $0.prey : nil } }
    /// It is not there any more, or stays there after all.
    func leavePrey() { errands.removeAll { $0.prey != nil } }

    /// The animal that they have in their hands, and where that is.
    var held: (what: Catch, at: simd_float4x4)? {
        guard let whole = errands.first?.whole, let thing = person?.hands?.thing else { return nil }
        return (whole, thing.simdWorldTransform)
    }

    /// Does something with their hands, after whatever else they have been asked to do. What they
    /// are on their way to already they do not go to twice.
    func see(to errand: Errand) {
        guard errand.thing == nil || !errands.contains(where: { $0.thing == errand.thing && !$0.isReached }) else { return }
        // One more out of a rack is one more in the same hand.
        if let last = errands.indices.last, errands[last].take(errand) {
            if errands[last].isBegun, case .stow(let all)? = errands[last].act { person?.goOn(with: all) }
            return
        }
        errands.append(errand)
        errands[errands.count - 1].isInPassing = isPushed
        // Whoever looks on while a tree falls has something else to do now.
        if errands[0].isEnding { person?.finish() }
    }

    /// Whether they are cutting down a tree, or on their way to one, and are to go on with it. And the same for whatever they dig.
    var isFelling: Bool { errands.contains { $0.tree != nil && !$0.isEnding && !$0.isLeft } }
    var isDigging: Bool { errands.contains { $0.digs != nil && !$0.isEnding && !$0.isLeft } }

    /// That is enough. A stroke that is on its way they finish.
    func stop() {
        errands.removeAll { ($0.tree != nil || $0.digs != nil) && !$0.isBegun }
        guard let i = errands.firstIndex(where: { ($0.tree != nil || $0.digs != nil) && !$0.isEnding }) else { return }
        errands[i].isEnding = true
        person?.finish()
    }

    /// That tree is through, and falls. They look at that before they put the axe away, unless there is
    /// something else for them to do.
    func watch(_ name: Int) {
        errands.removeAll { $0.tree?.name == name && !$0.isBegun }
        guard let i = errands.firstIndex(where: { $0.tree?.name == name }) else { return }
        errands[i].isEnding = true
        person?.finish(watching: errands.count == 1)
    }

    // MARK: - With their spear

    /// They turn to `mark` and draw back their spear, as soon as they have a hand for it. If it is on its way onto their back they do from there.
    func aim() {
        errands.removeAll { $0.isThrow }
        see(to: .aiming())
    }

    /// Off with it. If they have not drawn it back by then they put it away.
    func letGo() { stopAiming { $0.letGo() } }
    func lower() { stopAiming { $0.lower() } }
    private func stopAiming(_ how: (Person) -> Void) {
        errands.removeAll { $0.isThrow && !$0.isBegun }
        guard let i = errands.firstIndex(where: \.isThrow) else { return }
        errands[i].isEnding = true
        person.map(how)
    }

    /// Whether they have been asked for that, and not to stop again, and have not walked off from it either.
    var isToThrow: Bool { errands.contains { $0.isThrow && !$0.isEnding && !$0.isLeft } }
    /// Whether they are at that, whether it would go off if they let go of it now, and whether they have and it is not away yet.
    var isAiming: Bool { errands.first.map { $0.isThrow && $0.isBegun && !$0.isEnding && !$0.isLeft } ?? false }
    var isReady: Bool { isAiming && person?.hands?.cast?.isReady == true }
    var isThrowing: Bool { person?.hands?.cast?.isThrowing == true }

    // MARK: - With a rod

    /// What they have to do with at the other end of the cord, and where that is: they look at it. `Hooking` knows both.
    var angles: (at: SIMD3<Double>, line: Fishing.Line)?

    /// They turn to there, and swing it out. If the rod is in their hands already they do that from there.
    func fish(toward spot: SIMD2<Double>) {
        errands.removeAll(where: \.isFishing)
        see(to: .fishing(toward: spot))
    }
    /// Whether they have been asked to, and have not walked off from it. Whether the rod is still in their hands then is up to `Hands.fisher`.
    var isToFish: Bool { errands.contains { $0.isFishing && !$0.isLeft } }

    /// Down, and staying there until they are put somewhere else.
    func fall() {
        (errands, noises, log, seat) = ([], [], nil, nil)
        // As far round as they get by themselves. Nobody who goes down goes on turning to where they wanted to go.
        bearing = facing + turning / FacingRules.Haste.steered.eager
        person?.perform(.fall)
    }

    // MARK: - With a log

    /// The one that they have. It is theirs from when their hands are at it until they let go of it.
    var carried: LogName? { log.flatMap { $0.carrying.isHeld ? $0.name : nil } }
    /// How it is in this picture, from its own space into the world. `nil` if there is nobody to be seen.
    var logLie: simd_float4x4? { person.flatMap { person in person.hands?.lie.map { person.node.simdWorldTransform * $0 } } }
    /// Whether the thinner end of it is at their right hand, or in front of them.
    var isThinRight: Bool? { log?.carrying.isThinRight }
    /// Where that end is as they let go of it, from the other one: across in front of them.
    var thinWay: SIMD3<Float>? { isThinRight.map { SIMD3(Float(cos(facing)), 0, Float(-sin(facing))) * ($0 ? -1 : 1) } }
    /// Whether their hands are full, from when they are asked to lift one until they are beside them again.
    var isHauling: Bool { log != nil || errands.contains { $0.haul != nil } }
    /// The same one, once it is on their shoulder and as long as they have not been asked for anything else.
    var shouldered: Carrying? { log.flatMap { $0.carrying.isUp && errands.isEmpty ? $0.carrying : nil } }

    /// What they are just about to do with it: they stand there, and somebody has to say whether they may.
    var getsRid: Errand.Haul? {
        guard let first = errands.first, first.isBegun, log?.carrying.isUp == true else { return nil }
        return first.haul
    }
    /// They may, or they keep it.
    func getRid(_ way: Carrying.Way) { log?.carrying.getRid(way) }
    func build(_ seat: Seat) {
        self.seat = seat
        getRid(.into(seat.kind))
        aimForTheSeat()
    }
    /// What the log that they have has hit in the last frame.
    private(set) var hits: [Raising.Hit] = []
    private func aimForTheSeat() {
        guard let seat, log?.carrying.isHeld == true else { return }
        let own = (person?.node.simdWorldTransform ?? simdWorldTransform).inverse
        log!.carrying.aim(seat.kind, own * seat.lie, on: simd_make_float3(own * SIMD4(seat.on, 1)))
    }
    func keepLog() { errands.removeAll { $0.haul != nil } }
    /// There is nothing on it any more: see `Woodcutting.catchUp`.
    func loseLog() { (log, seat) = (nil, nil) }

    /// Where they would come to a stop if they were to now.
    var halt: SIMD2<Double> { SIMD2(worldX, worldZ) + velocity * (LocomotionRules.answering / nimble) }

    /// How quickly they get going and come to a stop, of how quickly they do for a thumb. Left to themselves nobody is in such a hurry, and with
    /// a log on their shoulder, or a spear out in front of them, nobody can be.
    private var nimble: Double {
        if carried != nil || person?.hands?.cast?.isSwung == true || (person?.hands?.fisher?.drawn ?? 0) > 0.5 { return 0.35 }
        return isPushed || errands.isEmpty ? 1 : 0.55
    }
    /// Where they look, from the way they face: at what they are going to do, or else where the camera does.
    private func gaze(at errand: Errand?, _ heading: Double) -> Double {
        guard let errand else { return heading - facing }
        let way = errand.spot - SIMD2(worldX, worldZ)
        return simd_length(way) > 0.3 ? FacingRules.left(from: facing, to: FacingRules.bearing(of: way)) : 0
    }

    /// How they turn round, with that to do.
    private func haste(for errand: Errand?) -> FacingRules.Haste {
        if carried != nil { return .laden }
        if person?.hands?.cast?.isSwung == true { return .aiming }
        return errand == nil ? .steered : .unhurried
    }
    /// How much of what the thumb asks for their feet do. As long as a log takes both of their feet they stand, and nobody runs with
    /// one. What they are asked to do with it comes before the thumb, for a moment, and so does going to bed: they come to a stop for that. A crab does
    /// until their hands are on it, or until they let go of the stick: nobody walks off from it by being on their way to it.
    private var share: Double {
        if errands.contains(where: { $0.whole != nil && !$0.isReached && $0.isInPassing }) { return 0 }
        let first = errands.first, isAsked = (first?.waited ?? .infinity) < Self.patience
        if first?.bed != nil, isAsked { return 0 }
        // Out of the ground with it first, and then off.
        if person?.hands?.cast?.isStuck == true { return 0 }
        guard let carrying = log?.carrying, carrying.isHeld else { return 1 }
        return first?.haul != nil && isAsked ? 0 : carrying.pace * LogRules.pace / LocomotionRules.walkSpeed
    }
    private static let patience = 1.0

    /// The spot this far in front of the body.
    func ahead(_ distance: Double) -> (x: Double, z: Double) {
        (x: worldX + sin(facing) * distance, z: worldZ + cos(facing) * distance)
    }

    public func step(input: SIMD2<Double>, heading: Double, dt: Double, spent: Double? = nil, terrain: Terrain,
                     obstacles: Obstacles = .none) {
        guard bed == nil else {
            soak(spent ?? dt, terrain)
            (noises, caught, hits, pace) = ([], [], [], 0)
            heard = person?.live(travelled: 0, seconds: dt, gaze: 0) { _ in 0 } ?? Person.Sounds()
            return
        }
        isPushed = input != .zero
        if !isPushed { for i in errands.indices { errands[i].isInPassing = false } }
        let asked = LocomotionRules.displacement(input: input, heading: heading, dt: 1) * share
        (noises, caught) = ([], [])
        // Nobody is kept from walking off. What they had not got to yet they take in passing, and
        // what they have in their hand they put away as they go.
        if asked != .zero {
            Errand.quiet(&errands)
            for var errand in errands where !errand.isReached && !errand.goesOn && errand.haul == nil && errand.prey == nil && errand.whole == nil { noises += errand.go(on: 1) }
            // A tree is not something that can be taken in passing, and neither is a log, or an animal.
            errands.removeAll { $0.goesOn ? !$0.isBegun : !$0.isReached || $0.prey != nil }
            for i in errands.indices where errands[i].goesOn { errands[i].isLeft = true }
        }
        let wanted = asked == .zero ? onward(dt, terrain) : asked * LocomotionRules.readiness(for: LocomotionRules.turned(asked, by: aside), facing: facing)
        velocity = LocomotionRules.velocity(velocity, toward: wanted, dt: dt * nimble)
        let before = SIMD2(worldX, worldZ)
        // Only where a step ends is looked at. So a picture that took long is several short
        // steps: in a single one they could go right over the last bit of a cliff.
        let steps = max((dt * 30).rounded(.up), 0)
        var turn = 0.0
        if velocity != .zero { for _ in 0..<Int(steps) { turn = walk(dt / steps, terrain, obstacles) } }
        keepOff(obstacles, dt, terrain)
        // What the ground says was covered, not what the thumb asked for, so
        // that a slope, or a tree, slows the legs with the rest of them.
        let covered = SIMD2(worldX, worldZ) - before
        pace = dt > 0 ? min(simd_length(covered) / dt, simd_length(velocity)) : 0
        settle(on: terrain)
        soak(dt, terrain)

        // Turned by what is asked for, not by what is happening: somebody
        // reversing looks where they mean to go before their weight follows.
        // Only where the ground turns them aside do they look along it.
        aside += (turn - aside) * (1 - exp(-dt / 0.15))
        let ahead = asked == .zero ? errands.first { (!$0.isReached || person?.isBusy == true) && !$0.isLeft } : nil
        let toward = ahead.map { look(to: $0, from: before) } ?? LocomotionRules.turned(asked, by: aside)
        // Whoever only gives the stick a flick wants them to look over there.
        if toward != .zero { bearing = FacingRules.bearing(of: toward) }
        let faced = facing
        (facing, turning) = FacingRules.turn(facing, at: turning, to: bearing, haste(for: ahead), dt: dt)
        hits = log?.carrying.go(on: dt) ?? []
        if log?.carrying.isOver == true { (log, seat) = (nil, nil) }
        if log?.carrying.isUp == true { seat = nil }

        defer { finish() }
        guard let person else { return heard = Person.Sounds() }
        // Meaning to go is walking off. Not having come to a stop yet is not.
        if asked != .zero { person.leave() }
        person.node.simdOrientation = simd_quatf(angle: Float(facing), axis: SIMD3(0, 1, 0))
        let sine = sin(facing), cosine = cos(facing)
        // Until it is off the ground they do not take it along when they turn.
        if let log, log.carrying.isLying { self.log!.carrying.lies(person.node.simdWorldTransform.inverse * log.lie) }
        aimForTheSeat()
        // Looking at what they go for, they may be going away from it.
        let isBack = ahead != nil && simd_dot(covered, SIMD2(sine, cosine)) < 0
        let move = Boots.Move(by: SIMD2(covered.x * cosine - covered.y * sine, covered.x * sine + covered.y * cosine), turned: facing - faced, left: FacingRules.left(from: facing, to: bearing))
        heard = person.live(travelled: simd_length(covered) * (isBack ? -1 : 1), move: move, seconds: dt,
                            gaze: gaze(at: ahead, heading), aim: errands.first.flatMap { $0.isReached && $0.rack == nil ? nil : aim(for: $0, person, terrain) }, log: log?.carrying, on: rise(terrain))
        heard.noise.map { noises.append($0) }
        if heard.hasStruck, let digs = errands.first?.digs { goOn(from: digs.next, person, terrain) }
        guard let first = errands.first, !first.goesOn else { return }
        if heard.hasDrawn || heard.isAtIt { errands[0].isDrawn = true }
        if heard.isAtIt { errands[0].grasp.map { person.hands?.take($0) } }
        if heard.isAtIt { take(first, person) }
        if heard.isAtIt || errands[0].isReached { noises += errands[0].go(on: person.hands?.done ?? 1) }
    }

    /// How far the ground is above their feet, at a spot in their own space.
    private func rise(_ terrain: Terrain) -> (SIMD2<Float>) -> Float {
        let sine = sin(facing), cosine = cos(facing), place = SIMD2(worldX, worldZ), foot = terrain.height(atX: worldX, z: worldZ)
        return { spot in
            let x = place.x + Double(spot.x) * cosine + Double(spot.y) * sine
            let z = place.y - Double(spot.x) * sine + Double(spot.y) * cosine
            return Float(terrain.height(atX: x, z: z) - foot)
        }
    }

    /// If it is a log, it is theirs now.
    private func take(_ errand: Errand, _ person: Person?) {
        let own = (person?.node.simdWorldTransform ?? simdWorldTransform).inverse
        switch errand.haul {
        case .lifts(let name, let load, let lie)?: log = (name, lie, Carrying(load, lying: own * lie))
        case .takes(_, let name, let load, let seat, let isThinUp)?:
            log = (name, seat.lie, Carrying(load, outOf: seat.kind, lying: own * seat.lie, isThinUp: isThinUp, on: simd_make_float3(own * SIMD4(seat.on, 1))))
            self.seat = seat
        case .puts?, .burns?, .builds?, nil: break
        }
    }

    /// Done with the first of them: out of their hands and on their back in one and the same
    /// picture. With nobody to be seen there are no hands to wait for.
    private func finish() {
        // It is not they who say when a night is over, or when a deer is not there any more.
        guard let first = errands.first, first.isBegun, first.bed == nil, first.prey == nil, person?.hands?.isAtWork != true else { return }
        if let haul = first.haul {
            if haul.isLifting, log == nil { take(first, person) }
            // Rid of one they are when they have let go of it.
            if !haul.isLifting, carried != nil { return }
        }
        noises += errands[0].go(on: 1)
        first.whole.map { caught.append($0) }
        errands.removeFirst()
    }

    /// Where a tree is best that is so thick, from where they stand.
    private func stand(by thick: Double) -> SIMD2<Double> { person?.stand(by: thick) ?? SIMD2(0, Self.arm + thick) }

    /// Which way they turn for that: to it, or past it as much as it takes to have a tree at their right
    /// hand. From farther off they look where they go.
    private func look(to errand: Errand, from place: SIMD2<Double>) -> SIMD2<Double> {
        if errand.isThrow { return mark.map { SIMD2($0.x, $0.z) - place } ?? .zero }
        let way = errand.spot - place
        // They walk up to a shelter and look at it from there. The last step of the way may be one back.
        if let site = errand.site {
            let next = next(of: site, for: errand, from: place)
            return errand.isBegun || next.isAtIt ? way : next.way
        }
        // Until the earth is off the blade they stay as they are, also when the next stroke is somewhere else.
        if errand.digs?.isOnTheWay == true, person?.hasItAlong != true { return .zero }
        // Beside a log they turn to it, and until then they look where they go.
        if let stand = errand.stand, !errand.isBegun || errand.digs?.isOnTheWay == true, !Self.offset(from: place, to: stand, beside: errand.spot).isBeside { return stand - place }
        // What they dig is to the left of where they look.
        if errand.digs != nil { return LocomotionRules.turned(way, by: -DiggingRules.aside) }
        guard let thick = errand.tree?.thick else { return way }
        let best = stand(by: thick), near = 1 - simd_smoothstep(1.0, 1.6, simd_length(way))
        return LocomotionRules.turned(way, by: -atan2(best.x, best.y) * near)
    }

    /// Whether they have turned to what they are there for, with both of their feet. Nobody swings a spade round with them, and as long as somebody kneels or strikes
    /// their boots stay where they are: with the rest of them turned round over those their legs were wrung.
    private func looks(at errand: Errand, within: Double = 0.12) -> Bool {
        guard person?.isWrung != true else { return false }
        var there = errand
        there.stand = nil
        return abs(FacingRules.left(from: facing, to: FacingRules.bearing(of: look(to: there, from: SIMD2(worldX, worldZ))))) < within
    }

    /// Where their hands go for that.
    private func aim(for errand: Errand, _ person: Person, _ terrain: Terrain) -> Hands.Aim? {
        if let thick = errand.tree?.thick {
            guard let edge, !errand.isLeft else { return nil }
            func own(_ at: SIMD3<Float>) -> SIMD3<Float> { person.node.simdConvertPosition(at, from: nil) }
            return person.hands?.aim(from: own(edge.last), to: own(edge.next), thick: Float(thick))
        }
        if let digs = errand.digs {
            guard errand.isBegun, !digs.isOnTheWay, !errand.isLeft else { return nil }
            let next = goal(of: digs.next, person, terrain), last = dug ?? next
            func own(_ goal: Digging.Goal) -> Hands.Aim { Hands.Aim(at: person.node.simdConvertPosition(goal.at, from: nil), onto: person.node.simdConvertPosition(goal.onto, from: nil)) }
            return person.hands?.aim(from: own(last), to: own(next))
        }
        if errand.isThrow {
            guard let mark else { return nil }
            let right = SIMD2(-cos(facing), sin(facing)), hand = SIMD3(worldX + right.x * Self.hand.x, Double(position.y) + Self.hand.y, worldZ + right.y * Self.hand.x)
            let way = SIMD3<Float>(SpearRules.Flight(from: hand, toward: mark).velocity)
            return Hands.Aim(at: person.node.simdConvertPosition(SIMD3<Float>(mark), from: nil), along: person.node.simdConvertVector(way, from: nil))
        }
        if errand.isFishing { return angles.map { Hands.Aim(at: person.node.simdConvertPosition(SIMD3<Float>($0.at), from: nil), line: $0.line) } }
        if let rack = errand.rack {
            let lie = person.node.simdWorldTransform.inverse * Racks.lie(of: rack.view, level: RackRules.level(of: rack.rack.place, on: terrain))
            return Hands.Aim(at: simd_make_float3(lie.columns.3), lie: lie)
        }
        if let trap = errand.trap, trap.what != .empties {
            let lie = person.node.simdWorldTransform.inverse * Traps.lie(of: trap.trap, on: terrain)
            return Hands.Aim(at: simd_make_float3(lie.columns.3), lie: lie, isGoing: trap.what == .folds)
        }
        if let grasp = errand.grasp { return grasp.aim(for: person.node) }
        if let spear = errand.fetches {
            var aim = spear.aim(for: person.node)
            aim.lie = person.node.simdWorldTransform.inverse * spear.node.simdWorldTransform
            return aim
        }
        if case .lifts(_, let load, let lie)? = errand.haul {
            let own = person.node.simdWorldTransform.inverse * lie
            return Hands.Aim(at: simd_make_float3(own * SIMD4(load.at(0).at, 1)), log: Carrying(load, lying: own))
        }
        guard let reach = errand.reach else { return nil }
        // The edge of what they stand in is behind them. It is in front of them, too.
        let place = SIMD2(worldX, worldZ), way = errand.spot - place, away = max(simd_length(way), 1e-6), at = place + way / away * max(away - errand.edge + reach.into, Double(Hands.nearest))
        let spot = person.node.simdConvertPosition(SIMD3(Float(at.x), Float(terrain.surface(atX: at.x, z: at.y) + reach.above), Float(at.y)), from: nil)
        return Hands.Aim(at: spot, along: SIMD3(0, -0.25, 1), wide: Float(reach.aside))
    }

    /// Where the blade goes in for that stroke, with how high the ground is there now, and where the earth goes: in the world.
    private func goal(of stroke: Dig.Stroke, _ person: Person, _ terrain: Terrain) -> Digging.Goal {
        let foot = Float(terrain.height(atX: worldX, z: worldZ)), into = person.node.simdConvertPosition(SIMD3(Float(stroke.into.x), foot, Float(stroke.into.y)), from: nil)
        let high = foot + Digging.height(at: SIMD2(into.x, into.z), on: rise(terrain))
        return (SIMD3(Float(stroke.into.x), high, Float(stroke.into.y)), SIMD3(Float(stroke.onto.x), Float(terrain.height(atX: stroke.onto.x, z: stroke.onto.y)), Float(stroke.onto.y)))
    }

    /// The blade is in the ground. After the last stroke that was all, and for one that is somewhere else they go there with it.
    private func goOn(from stroke: Dig.Stroke, _ person: Person, _ terrain: Terrain) {
        dug = goal(of: stroke, person, terrain)
        errands[0].digs!.done += 1
        let digs = errands[0].digs!
        guard !errands[0].isEnding, !errands[0].isLeft else { return }
        guard !digs.isOver else {
            errands[0].isEnding = true
            return person.finish()
        }
        guard digs.next.stand != stroke.stand else { return }
        (errands[0].stand, errands[0].spot, errands[0].nearest, errands[0].stuck, errands[0].digs!.isOnTheWay) = (digs.next.stand, digs.middle, .infinity, 0, true)
        person.takeAlong()
    }

    /// Where their right hand lets go of a spear, from where they stand: so far to their right, and so far up.
    private static let hand = SIMD2(0.35, 1.75)

    /// How they go about what they have been asked to do, one thing after the other: up to it,
    /// as near as their hands need to be, and then down.
    ///
    /// - Returns: which way they walk for it, and how fast.
    private func onward(_ dt: Double, _ terrain: Terrain) -> SIMD2<Double> {
        guard var next = errands.first else { return .zero }
        if !next.isBegun || next.bed != nil { errands[0].waited += dt }
        // They throw what they have on it first.
        if let digs = next.digs, digs.isOnTheWay, !next.isEnding, !next.isLeft, person?.hasItAlong == true, let stand = next.stand { return onward(to: stand, dt, terrain) }
        guard !next.isBegun else { return .zero }
        if let site = next.site { return onward(round: site, dt, terrain) }
        if let stand = next.stand { return onward(to: stand, dt, terrain) }
        if let haul = next.haul { return onward(for: haul, dt, terrain) }
        // For that one place is as good as another.
        if next.tool != nil {
            let here = ahead(Self.arm)
            next.spot = SIMD2(here.x, here.z)
            errands[0].spot = next.spot
        }
        if next.isThrow {
            // On one knee they are not done yet with something else.
            if person?.isBusy != true || person?.hands?.cast != nil { begin(terrain) }
            return .zero
        }
        if next.isFishing {
            // They swing it out to where they look, and with both feet on the ground.
            if person?.isBusy != true || person?.hands?.fisher != nil, looks(at: next, within: 0.2), simd_length(velocity) < 0.2 { begin(terrain) }
            return .zero
        }
        let way = next.spot - SIMD2(worldX, worldZ), away = max(simd_length(way), 1e-6), speed = simd_length(velocity)
        // A fire has stones round it, and nobody gets down with a boot in those: from there they
        // step back. So they do from what they pull up, or they would stand on it. On anything else they may.
        let isStone = next.fire != nil || next.act == .roast, isTree = next.tree != nil
        let stand = next.tree.map { simd_length(self.stand(by: $0.thick)) } ?? next.edge + (isStone ? kneeling : Self.arm)
        let isNearer = abs(away - stand) < next.nearest - Self.pace / 4 * dt
        // As long as they turn round to it they do not try. Right on top of it there is no turning to it.
        let ahead = simd_dot(way / away, SIMD2(sin(facing), cos(facing)))
        (errands[0].nearest, errands[0].stuck) = isNearer ? (abs(away - stand), 0) : (next.nearest, next.stuck + (ahead > 0.7 || away < 0.05 ? dt : 0))
        // For less than a step nobody gets going, and nobody stops dead. Whatever is in their
        // way, they do not lean on it for long.
        let isSlow = speed < 0.5, on = speed * LocomotionRules.answering / nimble
        // A tree has to be where the axe comes down once they have come to a stand, whichever way they are still going.
        let rest = isTree ? simd_length(next.spot - halt) : away
        // Whoever takes a step back takes all of it.
        let isTooNear = isTree ? rest < stand - (simd_dot(velocity, way) < 0 ? 0 : 0.06) : (isStone || next.act == .pull || next.act == .plant) && away < stand - (isSlow ? 0.1 : on)
        let isTooFar = isTree ? rest > stand + (isSlow ? 0.06 : 0) : away > stand + (isSlow ? 0.1 : on)
        guard isTooNear || isTooFar, errands[0].stuck < 0.5 else {
            if isTree {
                // Somewhere else they would strike at the air. And whoever is down on one knee gets up first.
                if abs(rest - stand) > 0.2 { errands.removeFirst(); return .zero }
                if person?.isBusy == true || !looks(at: next) { return .zero }
                edge = nil
            } else if away > 0.05, !looks(at: next, within: person?.isBusy == true ? 0.45 : 0.12) {
                // **They turn to it first,** and get up for that if they are down. Right on top of it there is no turning to it.
                person?.leave()
                return .zero
            }
            begin(terrain)
            return .zero
        }
        person?.leave()
        if isTooNear { person?.stepBack(by: stand - away) }
        // Turning round comes first.
        return way / away * Self.pace * (isTooNear ? -0.5 : 1) * max(ahead, 0)
    }

    /// Down for the first of them. In the sea they stay on their feet, for what they have dropped there floats. A crab does not.
    private func begin(_ terrain: Terrain) {
        errands[0].isBegun = true
        if errands[0].digs != nil { (errands[0].digs!.isOnTheWay, dug) = (false, nil) }
        let isAfloat = errands[0].whole == nil && terrain.definition.seaLevel - Double(position.y) > Self.shallow
        if errands[0].act == .roast, let food = Supply.allCases.first(where: { errands[0].uses[$0] > 0 }) { person?.harness?.food = food }
        if let act = errands[0].act { person?.perform(act, isUpright: isAfloat) }
    }

    /// How far they are off where they stand for a log: so much too near to it, and whether they are beside the middle
    /// of it.
    private static func offset(from place: SIMD2<Double>, to stand: SIMD2<Double>, beside log: SIMD2<Double>) -> (tooNear: Double, isBeside: Bool) {
        let way = stand - place, out = simd_normalize(stand - log), near = simd_dot(way, out)
        return (near, simd_length(way - out * near) < 0.15)
    }

    /// The way to the next spot on their way round a shelter, and whether they look at it by then. At the end of the way they do, and what is left
    /// of it is a step to the side, or one back. That near they can do it as well, if there is something where they want to stand. With a log on
    /// their shoulder they do it from the last corner on: right in front of it that would sweep through what is there already. And whoever goes to bed
    /// does it from where they cannot get any nearer. With a log they also step back to the first corner, if that is behind them: nobody turns round for that.
    private func next(of site: Errand.Site, for errand: Errand, from place: SIMD2<Double>) -> (way: SIMD2<Double>, isLast: Bool, isAtIt: Bool) {
        let last = site.way.count - 1, way = site.way[min(errand.passed, last)] - place, isLast = errand.passed >= last, isStuck = errand.bed != nil && errand.stuck >= Self.enough
        let isBack = (isLast || log != nil) && Self.isBack(way, errand.spot - place)
        return (way, isLast, isStuck || isBack || isLast && (log != nil || simd_length(way) < Self.near))
    }
    private static let near = 0.3
    /// Seconds. Whoever has got no nearer for so long does not try any more.
    private static let enough = 0.5

    /// Whether they get there by a step back from what they look at.
    private static func isBack(_ off: SIMD2<Double>, _ sight: SIMD2<Double>) -> Bool {
        let far = simd_length(off)
        return far < 0.7 && simd_dot(off, simd_normalize(sight)) < -0.8 * far
    }

    /// Whether they are where they want to be, or cannot get any nearer to it. As long as they turn round they do not try.
    private func hasGot(to left: Double, _ ahead: Double, _ dt: Double) -> Bool {
        let isNearer = left < errands[0].nearest - LogRules.pace / 4 * dt
        (errands[0].nearest, errands[0].stuck) = isNearer ? (left, 0) : (errands[0].nearest, errands[0].stuck + (ahead > 0.7 ? dt : 0))
        return left <= 0 || errands[0].stuck >= Self.enough
    }

    /// The same for a shelter: round it to the front of it, with a log or without one.
    private func onward(round site: Errand.Site, _ dt: Double, _ terrain: Terrain) -> SIMD2<Double> {
        let place = SIMD2(worldX, worldZ), sight = SIMD2(sin(facing), cos(facing)), spot = errands[0].spot
        let last = site.way.count - 1, pace = log == nil ? Self.pace : LogRules.pace
        while errands[0].passed < last, simd_distance(site.way[errands[0].passed], place) < 0.3 { (errands[0].passed, errands[0].nearest, errands[0].stuck) = (errands[0].passed + 1, .infinity, 0) }
        let (way, isLast, isAtIt) = next(of: site, for: errands[0], from: place), away = max(simd_length(way), 1e-6), look = simd_normalize(spot - place)
        // With a log on their shoulder they turn round first, and go then: it is as long as all of it is wide.
        let turned = max(simd_dot(isAtIt ? look : way / away, sight), 0), ahead = log == nil ? turned : simd_smoothstep(0.85, 0.99, turned)
        guard !hasGot(to: isLast ? away - 0.05 : away, ahead, dt) else {
            // Not from anywhere: they would put it next to where it goes. To bed they can go from there. Nobody sees how they get in.
            if away > Self.near, errands[0].bed == nil {
                // A hare they can take out from any side.
                guard errands[0].trap?.what == .empties else { errands.removeFirst(); return .zero }
                errands[0].trap!.way = nil
                return .zero
            }
            if simd_dot(look, sight) > 0.995, simd_length(velocity) < 0.15 { begin(terrain) }
            return .zero
        }
        if log == nil { person?.leave() }
        if isAtIt, Self.isBack(way, look) { person?.stepBack(by: away) }
        // Nobody is as fast to the side or back as they are straight ahead.
        let slower: Double = isLast ? min(away / 0.3, 1) : 1, step: Double = isAtIt ? 0.6 + 0.4 * max(simd_dot(way / away, sight), 0) : 1, speed: Double = pace * slower * step * ahead
        return way / away * speed
    }

    /// The same for what they stand somewhere for: beside the middle of a log to lift it, or where they can get at their spear.
    private func onward(to stand: SIMD2<Double>, _ dt: Double, _ terrain: Terrain) -> SIMD2<Double> {
        let place = SIMD2(worldX, worldZ), sight = SIMD2(sin(facing), cos(facing)), spot = errands[0].spot
        let way = stand - place, away = max(simd_length(way), 1e-6), (tooNear, isBeside) = Self.offset(from: place, to: stand, beside: spot), isBack = isBeside && tooNear > 0
        let ahead = max(simd_dot(isBack ? simd_normalize(spot - place) : way / away, sight), 0)
        guard !hasGot(to: isBeside && abs(tooNear) < 0.1 ? 0 : away, ahead, dt) else {
            // Not from anywhere: their hands are where they are, and so is what they go for. Only at a deer it does not matter so much.
            if away < 0.3 {
                // For what they do on their feet they get up first.
                if errands[0].rack != nil, person?.isBusy == true { return .zero }
                if !isBeside || looks(at: errands[0]) { begin(terrain) }
            } else if errands[0].prey != nil { errands[0].stand = nil } else if errands[0].isBegun { stop() } else { errands.removeFirst() }
            return .zero
        }
        if !errands[0].isBegun { person?.leave() }
        if isBack { person?.stepBack(by: tooNear) }
        return way / away * (isBack ? Self.pace / 2 : min(Self.pace, away / 0.3)) * ahead
    }

    /// The same for a log that they have: up to a fire with it. To put it down they only turn round.
    private func onward(for haul: Errand.Haul, _ dt: Double, _ terrain: Terrain) -> SIMD2<Double> {
        let place = SIMD2(worldX, worldZ), sight = SIMD2(sin(facing), cos(facing)), spot = errands[0].spot
        let way = spot - place, away = max(simd_length(way), 1e-6), left = away - errands[0].edge - kneeling - 0.1, isFire = errands[0].edge > 0
        let ahead = simd_dot(way / away, sight)
        // They slow down before they are there: nobody stops dead with that on their shoulder.
        guard !isFire || hasGot(to: left - 0.06, ahead, dt) else { return way / away * LogRules.pace * min(left / 0.4, 1) * max(ahead, 0) }
        // From farther off it does not get there.
        guard !isFire || left < 0.35 else { errands.removeFirst(); return .zero }
        errands[0].isBegun = ahead > 0.98 && simd_length(velocity) < 0.3
        return .zero
    }

    /// The end of a log that is in front of them does not go through a trunk: it keeps them off it. The one behind them they do
    /// not see.
    private func keepOff(_ obstacles: Obstacles, _ dt: Double, _ terrain: Terrain) {
        guard let front = log?.carrying.front, log?.carrying.isUp == true else { return }
        let place = SIMD2(worldX, worldZ), sine = sin(facing), cosine = cos(facing), left = Double(front.x), ahead = Double(front.y) - Self.end
        let end = place + SIMD2(left * cosine + ahead * sine, ahead * cosine - left * sine), off = obstacles.step(from: end, to: end, body: Self.end, above: Self.over) - end, far = simd_length(off)
        guard far > 1e-9 else { return }
        let there = place + off / far * min(far, 3 * dt)
        guard obstacles.step(from: place, to: there) == there, LocomotionRules.canStand(atX: there.x, z: there.y, on: terrain) else { return }
        (worldX, worldZ) = (there.x, there.y)
    }
    /// How thick that end is, more or less, and what it goes over: whatever is not as high as their chest.
    private static let end = 0.13, over = 1.2

    /// One step, and by how much it had to turn aside.
    private func walk(_ dt: Double, _ terrain: Terrain, _ obstacles: Obstacles) -> Double {
        let start = SIMD2(worldX, worldZ), here = terrain.height(atX: worldX, z: worldZ), sea = terrain.definition.seaLevel
        let wading = LocomotionRules.wadingFactor(depth: sea - here)
        // Nobody gets onto a cliff on foot. Whoever is on one all the same can go anywhere.
        let isOnACliff = !LocomotionRules.canStand(atX: worldX, z: worldZ, on: terrain)
        // Out of your depth, you go along the shore instead of into the sea; and at a cliff
        // along the foot of it, or along the edge.
        for (way, turn) in LocomotionRules.ways(round: velocity * dt) {
            let length = (way.x * way.x + way.y * way.y).squareRoot()
            let factor = wading * LocomotionRules.slopeFactor(from: here, to: terrain.height(atX: start.x + way.x, z: start.y + way.y), over: length)
            let end = obstacles.step(from: start, to: start + way * factor)
            // Going round a trunk may bring them out behind where they are. They would only
            // come back again, and so on for as long as anybody pushes.
            guard simd_dot(end - start, velocity) > 0 else { continue }
            let there = terrain.height(atX: end.x, z: end.y)
            guard sea - there <= LocomotionRules.wadingDepth || there >= here,
                  isOnACliff || LocomotionRules.canStand(atX: end.x, z: end.y, on: terrain) else { continue }
            worldX = end.x
            worldZ = end.y
            return turn
        }
        return 0
    }

    /// Clothes darken where the water has been, and take a minute to dry.
    private func soak(_ dt: Double, _ terrain: Terrain) {
        let sea = terrain.definition.seaLevel, depth = sea - Double(position.y), was = tide.wet
        tide.wet = max(was - dt / 60, 0)
        if depth > 0.05 { tide = (max(depth, tide.wet > 0.2 ? tide.line : 0), 1) }
        guard was > 0 || tide.wet > 0 else { return }
        let look = SCNVector4(0, Float(Double(position.y) + tide.line), Float(tide.wet), 0)
        for material in (person?.materials ?? []) + (person?.harness?.cloth ?? []) where material.name != Person.hair {
            material.setValue(NSValue(scnVector4: look), forKey: "personLook")
        }
    }

    private func settle(on terrain: Terrain) {
        position = SCNVector3(Float(worldX), Float(terrain.height(atX: worldX, z: worldZ)), Float(worldZ))
    }
}
