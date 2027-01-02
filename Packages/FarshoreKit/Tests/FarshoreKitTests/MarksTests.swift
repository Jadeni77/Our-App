import SceneKit
import Testing
@testable import FarshoreKit

/// What is shown on the island about what the button is for, and about what was left on it.
@MainActor
struct MarksTests {
    private let marks = Marks(), nowhere = BuildSpot(x: 0, z: 0, height: 0)
    private let fire = FirePosition(id: UUID(), x: 30, z: 40), bundle = SIMD2(100.0, 200)

    /// Long enough for what comes to have come and what goes to have gone.
    private func show(_ offer: Offer, tree: IslandThing? = nil, dropped: SIMD2<Double>? = nil, prey: Prey? = nil, whole: SIMD2<Double>? = nil, bed: SIMD2<Double>? = nil, spear: SIMD3<Double>? = nil, isHolding: Bool = false, level: SIMD2<Double>? = nil, from eye: SIMD3<Float> = .zero) {
        for frame in 0..<90 {
            marks.show(offer, at: nowhere, fires: [fire], tree: tree, dropped: dropped, prey: prey, whole: whole, bed: bed, spear: spear, isHolding: isHolding, level: level, eye: eye, seconds: Double(frame) / 30, dt: 1.0 / 30) { x, _ in x / 10 }
        }
    }

    private func isOver(_ node: SCNNode, _ x: Double, _ z: Double) -> Bool {
        let at = node.simdPosition, up = at.y - Float(x / 10)
        return node.opacity > 0.5 && abs(at.x - Float(x)) < 0.001 && abs(at.z - Float(z)) < 0.001 && up > 0.2 && up < 1.6
    }

    /// It is over the one thing that a tap would be about, whatever that is.
    @Test func theGlintIsOverWhatATapIsAbout() {
        show(Offer(tap: .take(ForagePoint(id: 1, x: 5, z: 6, kind: .loose(.wood)))))
        #expect(isOver(marks.glint, 5, 6))
        show(Offer(tap: .feed(fire.id, isOut: true)))
        #expect(isOver(marks.glint, fire.x, fire.z))
        show(Offer(tap: .takeBack), dropped: bundle)
        #expect(isOver(marks.glint, bundle.x, bundle.y))
        let tree = IslandThing(kind: .tall, x: 50, z: 70, turn: 0, scale: 2, variant: 0)
        show(Offer(tap: .cutDown(3), hold: .buildFire), tree: tree)
        #expect(isOver(marks.glint, 50, 70))
        // They are at it. There is no need to say which.
        show(Offer(tap: .stop), tree: tree)
        #expect(marks.glint.opacity < 0.01)
    }

    /// Where a sweet potato would go into the ground, close over that: one place in dug earth looks like the next. And over one that is not ripe, though it takes
    /// more than a tap.
    @Test func theGlintIsWhereSomethingWouldGrow() {
        show(Offer(tap: .plant), bed: SIMD2(20, 30))
        #expect(isOver(marks.glint, 20, 30) && marks.glint.simdPosition.y - 2 < 0.4)
        show(Offer(hold: .uproot(ForagePoint(id: -5, x: 24, z: 30, kind: .crop(isRipe: false)))))
        #expect(isOver(marks.glint, 24, 30))
        let young = marks.glint.simdPosition.y - 2.4
        // With both of them there it is over what a tap is about, and over the other one for whoever leans on the button.
        let both = Offer(tap: .plant, hold: .uproot(ForagePoint(id: -5, x: 24, z: 30, kind: .crop(isRipe: false))))
        show(both, bed: SIMD2(20, 30))
        #expect(isOver(marks.glint, 20, 30))
        show(both, bed: SIMD2(20, 30), isHolding: true)
        #expect(isOver(marks.glint, 24, 30))
        show(Offer(tap: .take(ForagePoint(id: -5, x: 24, z: 30, kind: .crop(isRipe: true)))))
        #expect(isOver(marks.glint, 24, 30) && marks.glint.simdPosition.y - 2.4 > young + 0.1)
        // Close over its leaves: those are up to 44 cm high.
        for kind in [ForagePoint.Kind.vine, .crop(isRipe: true)] {
            show(Offer(tap: .take(ForagePoint(id: 3, x: 24, z: 30, kind: kind))))
            #expect((0.5...0.7).contains(marks.glint.simdPosition.y - 2.4), "\(kind)")
        }
    }

    /// Nobody needs telling where a fire is that burns.
    @Test func aFireThatBurnsHasNone() {
        show(Offer(tap: .feed(fire.id, isOut: false), hold: .putOut(fire.id, isOut: false)))
        #expect(marks.glint.opacity < 0.01 && marks.ring.opacity < 0.01)
        show(Offer(tap: .feed(fire.id, isOut: false), hold: .putOut(fire.id, isOut: false)), isHolding: true)
        #expect(marks.ring.opacity > 0.9)
    }

    /// Round somebody who is about to make the ground level there is a bigger one, and it lies on whatever shape that is now.
    @Test func whatWillBeLevelHasARingAroundIt() throws {
        let middle = SIMD2(20.0, 21)
        func ring() throws -> (far: [Double], over: [Double]) {
            let points = try #require(marks.ring.geometry?.sources(for: .vertex).first).places
            return (points.map { hypot(Double($0.x) - middle.x, Double($0.z) - middle.y) }, points.map { Double($0.y) - Double($0.x) / 10 })
        }
        show(Offer(hold: .buildFire), level: middle)
        let (far, over) = try ring()
        #expect(marks.ring.opacity > 0.9)
        #expect(far.allSatisfy { abs($0 - DiggingRules.round) < 0.05 } && over.allSatisfy { $0 > 0.02 && $0 < 0.12 })
        // A fire in the same place gets one of its own size.
        marks.show(Offer(hold: .buildFire), at: BuildSpot(x: middle.x, z: middle.y, height: 0), fires: [], isHolding: true, eye: .zero, seconds: 0, dt: 1) { x, _ in x / 10 }
        let round = try ring().far
        #expect(round.allSatisfy { $0 > FireKit.radius && $0 < FireKit.radius + 0.3 })
        show(Offer(hold: .buildFire))
        #expect(marks.ring.opacity < 0.01)
    }

    /// So has the place where a rack would be, or the one that they are about to take down. It is about as wide as that, and not beside the fire.
    @Test func aRackHasARingAroundIt() throws {
        let middle = SIMD2(20.0, 21)
        for offer in [Offer(hold: .buildRack), Offer(hold: .takeDown(UUID()))] {
            for isHolding in [true, false] {
                for n in 0..<90 { marks.show(offer, at: nowhere, fires: [fire], isHolding: isHolding, rack: middle, eye: .zero, seconds: Double(n) / 30, dt: 1.0 / 30) { x, _ in x / 10 } }
                #expect(isHolding ? marks.ring.opacity > 0.9 : marks.ring.opacity < 0.01, "\(offer)")
                guard isHolding else { continue }
                let far = try #require(marks.ring.geometry?.sources(for: .vertex).first).places.map { hypot(Double($0.x) - middle.x, Double($0.z) - middle.y) }
                #expect(far.allSatisfy { $0 > Rack.half && $0 < Rack.half + 0.5 }, "\(offer)")
            }
        }
    }

    /// **Where a trap would stand there is the light,** low over the ground. Over one with a hare in it it hangs above the sticks, and round one that they are about to take down there is a ring, outside of it.
    @Test func aTrapIsShownAsWell() throws {
        let middle = SIMD2(20.0, 21), id = UUID()
        func show(_ offer: Offer, isHolding: Bool = false) {
            for n in 0..<90 { marks.show(offer, at: nowhere, fires: [fire], isHolding: isHolding, trap: middle, eye: .zero, seconds: Double(n) / 30, dt: 1.0 / 30) { x, _ in x / 10 } }
        }
        show(Offer(tap: .buildTrap, hold: .buildFire))
        #expect(isOver(marks.glint, middle.x, middle.y) && marks.glint.simdPosition.y - 2 < 0.3 && marks.ring.opacity < 0.01)
        show(Offer(tap: .takeFromTrap(id)))
        let up = Double(marks.glint.simdPosition.y) - 2, top = Double(try #require(TrapKit.sticks.map { max($0.from.y, $0.to.y) }.max()))
        #expect(isOver(marks.glint, middle.x, middle.y) && up > top + 0.1 && up < top + 0.3, "\(up) m up, and the top of it is at \(top) m")
        show(Offer(hold: .takeTrapDown(id)))
        #expect(marks.glint.opacity < 0.01 && marks.ring.opacity < 0.01)
        show(Offer(hold: .takeTrapDown(id)), isHolding: true)
        let far = try #require(marks.ring.geometry?.sources(for: .vertex).first).places.map { hypot(Double($0.x) - middle.x, Double($0.z) - middle.y) }
        #expect(marks.ring.opacity > 0.9 && far.allSatisfy { $0 > Trap.half * 2.0.squareRoot() + 0.1 && $0 < 1.1 })
    }

    /// **Where their float would come down there is the light,** low over the water.
    @Test func whereAFloatWouldComeDownIsShown() {
        let spot = SIMD2(20.0, 21)
        for n in 0..<90 { marks.show(Offer(tap: .fish), at: nowhere, fires: [fire], isHolding: false, water: spot, eye: .zero, seconds: Double(n) / 30, dt: 1.0 / 30) { x, _ in x / 10 } }
        #expect(isOver(marks.glint, spot.x, spot.y) && marks.glint.opacity > 0.3 && marks.glint.simdPosition.y > 2 && marks.glint.simdPosition.y < 2.3 && marks.ring.opacity < 0.01)
    }

    /// Ashes are easily lost in the grass, so it is over them for whoever comes with a log as well.
    @Test func aLogIsShownTheAshesThatItWouldLight() {
        show(Offer(tap: .burn(fire.id, isOut: true)))
        #expect(isOver(marks.glint, fire.x, fire.z))
        show(Offer(tap: .burn(fire.id, isOut: false)))
        #expect(marks.glint.opacity < 0.01)
    }

    /// From wherever on the island they are, and as large from a long way off as from close by.
    @Test func whatWasLeftHasASignOverIt() {
        show(.nothing)
        #expect(marks.sign.opacity < 0.01)
        show(.nothing, dropped: bundle, from: SIMD3(100, 11, 190))
        #expect(isOver(marks.sign, bundle.x, bundle.y))
        let near = marks.sign.simdScale.x / simd_distance(SIMD3(100, 11, 190), marks.sign.simdPosition)
        show(.nothing, dropped: bundle, from: SIMD3(400, 60, 500))
        let far = marks.sign.simdScale.x / simd_distance(SIMD3(400, 60, 500), marks.sign.simdPosition)
        #expect(abs(near - far) < 0.0001 && near > 0.03)
        #expect(marks.sign.geometry?.firstMaterial?.readsFromDepthBuffer == false, "there are trees and hills in between")
        show(.nothing)
        #expect(marks.sign.opacity < 0.01)
    }

    /// One that runs takes the light along, from the first picture on: it is not on its way there while the crab is somewhere else already.
    @Test func theGlintRunsWithACrab() {
        for step in 0..<10 {
            let at = SIMD2(40 + 0.03 * Double(step), 50)
            marks.show(Offer(tap: .takeWhole(.crab(1))), at: nowhere, fires: [], whole: at, isHolding: false, eye: .zero, seconds: Double(step) / 30, dt: 1.0 / 30) { x, _ in x / 10 }
            #expect(abs(marks.glint.simdPosition.x - Float(at.x)) < 1e-4 && abs(marks.glint.simdPosition.z - 50) < 1e-4)
        }
        show(Offer(tap: .takeWhole(.crab(1))), whole: SIMD2(40, 50))
        #expect(isOver(marks.glint, 40, 50))
        // Close over it: a crab is no higher than a hand is wide.
        let up = marks.glint.simdPosition.y - 4
        #expect(up > 0.25 && up < 0.42)
        show(.nothing, whole: SIMD2(40, 50))
        #expect(marks.glint.opacity < 0.01)
    }

    /// A hare lies in the grass, and the grass is as high as it is. The light is over both.
    @Test func theGlintOverAHareIsOverTheGrass() {
        show(Offer(tap: .takeWhole(.crab(1))), whole: SIMD2(40, 50))
        let low = marks.glint.simdPosition.y - 4
        show(Offer(tap: .takeWhole(.hare(1))), whole: SIMD2(40, 50))
        #expect(isOver(marks.glint, 40, 50))
        let up = marks.glint.simdPosition.y - 4
        #expect(up > low + 0.08 && up < 0.55, "\(up) m, and \(low) m over a crab")
    }

    /// A deer that lies there has the light over it. The spear in it is no other thing, and one that lies beside it is.
    @Test func whatIsInADeerIsPartOfIt() {
        let there = SIMD2(60.0, 90), spear = SIMD3(60.2, 7.3, 90)
        func deer(_ hasSpear: Bool) -> Prey { Prey(id: 3, spot: there, hasSpear: hasSpear) }
        show(Offer(tap: .takeMeat(3)), prey: deer(true), spear: spear, from: SIMD3(60, 8, 87))
        #expect(isOver(marks.glint, there.x, there.y) && marks.spear.opacity < 0.01)
        show(Offer(tap: .takeMeat(3)), prey: deer(false), spear: spear, from: SIMD3(60, 8, 87))
        #expect(isOver(marks.glint, there.x, there.y) && marks.spear.opacity > 0.5)
        // From farther off it is the spear that shows where it lies.
        show(.nothing, prey: deer(true), spear: spear, from: SIMD3(60, 8, 60))
        #expect(marks.glint.opacity < 0.01 && marks.spear.opacity > 0.5)
        // And nobody needs telling which fire they roast it on.
        show(Offer(tap: .roast(fire.id, .meat)))
        #expect(marks.glint.opacity < 0.01)
    }

    /// **And so has their spear**, over the upper end of it, whether or not they have left anything else. From the other end of the island nobody looks
    /// for it.
    @Test func theirSpearHasASignOverIt() {
        let spear = SIMD3(60.0, 7.3, 90)
        func isOverIt(_ node: SCNNode) -> Bool { node.opacity > 0.5 && simd_distance(SIMD2(node.simdPosition.x, node.simdPosition.z), SIMD2(60, 90)) < 0.001 && node.simdPosition.y > 7.4 && node.simdPosition.y < 7.9 }
        show(.nothing, dropped: bundle, spear: spear, from: SIMD3(60, 8, 70))
        #expect(isOverIt(marks.spear) && isOver(marks.sign, bundle.x, bundle.y))
        #expect(marks.spear.simdScale.x == marks.sign.simdScale.x / simd_distance(SIMD3(60, 8, 70), marks.sign.simdPosition) * simd_distance(SIMD3(60, 8, 70), marks.spear.simdPosition))
        // They are at it.
        show(Offer(tap: .takeSpear), spear: spear, from: SIMD3(60, 8, 87))
        #expect(marks.spear.opacity < 0.01 && isOverIt(marks.glint))
        show(.nothing, spear: spear, from: SIMD3(60, 8, 170))
        #expect(marks.spear.opacity < 0.01 && marks.glint.opacity < 0.01)
        show(.nothing, spear: spear, from: SIMD3(60, 8, 130))
        #expect(isOverIt(marks.spear))
        show(.nothing, from: SIMD3(60, 8, 130))
        #expect(marks.spear.opacity < 0.01)
    }

    /// One of them, and not one over the other.
    @Test func atTheThingItselfThereIsOnlyTheGlint() {
        show(Offer(tap: .takeBack), dropped: bundle)
        #expect(marks.sign.opacity < 0.01 && marks.glint.opacity > 0.5)
    }
}
