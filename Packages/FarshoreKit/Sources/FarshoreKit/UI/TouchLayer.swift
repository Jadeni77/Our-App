import SwiftUI
import UIKit

/// The two thumbs.
///
/// UIKit's own touches and not SwiftUI's gestures, for one reason that matters:
/// a gesture that is taken away — a call, a swipe from the edge of the screen —
/// is never told it has ended, and a stick that is never let go of walks you
/// into the sea.
///
/// It draws its own stick, in layers, so that a thumb moving sixty times a
/// second is not the interface being laid out sixty times a second.
struct TouchLayer: UIViewRepresentable {
    let game: Game
    let isLeftHanded: Bool

    func makeUIView(context: Context) -> TouchView { TouchView(game: game) }
    func updateUIView(_ view: TouchView, context: Context) { view.isLeftHanded = isLeftHanded }
    static func dismantleUIView(_ view: TouchView, coordinator: ()) { view.letGo() }
}

final class TouchView: UIView {
    var isLeftHanded = false
    private let game: Game
    private var walking: (touch: UITouch, stick: ThumbStick)?
    private var looking: (touch: UITouch, finger: LookFinger)?
    private var wasRunning = false

    private let ring = CAShapeLayer(), knob = CAShapeLayer(), way = CAShapeLayer()
    /// How much of the width answers to the walking thumb.
    private static let walkingShare = 0.42

    init(game: Game) {
        self.game = game
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        let reach = ThumbStick.reach
        ring.path = CGPath(ellipseIn: CGRect(x: -reach, y: -reach, width: reach * 2, height: reach * 2), transform: nil)
        ring.fillColor = UIColor.black.withAlphaComponent(0.13).cgColor
        ring.lineWidth = 1
        knob.path = CGPath(ellipseIn: CGRect(x: -21, y: -21, width: 42, height: 42), transform: nil)
        knob.shadowOpacity = 0.3
        knob.shadowRadius = 6
        knob.shadowOffset = .zero
        // An arc on the rim, on the side you are going: lit when you run.
        way.path = CGPath(ellipseIn: .zero, transform: nil)
        let arc = CGMutablePath()
        arc.addArc(center: .zero, radius: reach, startAngle: -.pi / 2 - 0.5, endAngle: -.pi / 2 + 0.5, clockwise: false)
        way.path = arc
        way.fillColor = nil
        way.lineWidth = 3
        way.lineCap = .round
        for layer in [ring, way, knob] {
            layer.opacity = 0
            self.layer.addSublayer(layer)
        }
        paint()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private func paint() {
        let bone = UIColor(Theme.bone)
        ring.strokeColor = bone.withAlphaComponent(0.36).cgColor
        knob.fillColor = bone.withAlphaComponent(0.88).cgColor
        way.strokeColor = UIColor(Theme.ember).cgColor
    }

    // MARK: - Touches

    private func point(_ touch: UITouch) -> SIMD2<Double> {
        let at = touch.location(in: self)
        return SIMD2(at.x, at.y)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let at = point(touch), across = at.x / max(bounds.width, 1)
            let isWalkingSide = isLeftHanded ? across > 1 - Self.walkingShare : across < Self.walkingShare
            if isWalkingSide, walking == nil {
                walking = (touch, ThumbStick(at: at))
                wasRunning = false
                show(true)
            } else if looking == nil {
                looking = (touch, LookFinger(at: at, when: touch.timestamp))
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === walking?.touch {
                walking?.stick.move(to: point(touch))
                follow()
            } else if touch === looking?.touch, let moved = looking?.finger.move(to: point(touch), when: touch.timestamp) {
                game.turn(by: moved)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === looking?.touch, let finger = looking?.finger {
                looking = nil
                game.stopTurning(at: finger.speed(when: touch.timestamp))
            } else if touch === walking?.touch {
                stopWalking()
            }
        }
    }

    /// Taken away and not let go: nothing is flung, and nothing goes on.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === looking?.touch {
                looking = nil
                game.stopTurning(at: .zero)
            } else if touch === walking?.touch {
                stopWalking()
            }
        }
    }

    func letGo() {
        looking = nil
        if walking != nil { stopWalking() }
    }

    private func stopWalking() {
        walking = nil
        game.push(.zero)
        show(false)
    }

    // MARK: - The stick

    private func follow() {
        guard let stick = walking?.stick else { return }
        game.push(stick.push)
        if stick.isRunning != wasRunning {
            wasRunning = stick.isRunning
            if wasRunning { game.haptics.play(.light) }
        }
        place(stick)
    }

    private func place(_ stick: ThumbStick) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = CGPoint(x: stick.middle.x, y: stick.middle.y)
        way.position = ring.position
        knob.position = CGPoint(x: stick.thumb.x, y: stick.thumb.y)
        let push = stick.push
        way.transform = CATransform3DMakeRotation(atan2(push.x, push.y), 0, 0, 1)
        CATransaction.commit()
        way.opacity = stick.isRunning ? 1 : 0
    }

    private func show(_ isShown: Bool) {
        if let stick = walking?.stick { place(stick) }
        CATransaction.begin()
        CATransaction.setAnimationDuration(isShown ? 0.12 : 0.35)
        ring.opacity = isShown ? 1 : 0
        knob.opacity = isShown ? 1 : 0
        if !isShown { way.opacity = 0 }
        CATransaction.commit()
    }
}
