import SceneKit
import SwiftUI

/// The window the island is seen through. It owns nothing: the scene, the
/// camera and the loop are the engine's, which was there before this and is
/// there after it.
struct IslandSceneView: UIViewRepresentable {
    let engine: IslandEngine
    /// Stopped, it goes on showing the last frame and costs nothing.
    let isRunning: Bool
    let picture: Settings.Picture
    /// What the engine has found it can keep up with.
    let sharpness: Double

    func makeCoordinator() -> Readiness { Readiness() }

    final class Readiness { var isPrepared = false }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = engine.scene
        view.pointOfView = engine.camera
        view.delegate = engine
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = UIColor(Theme.ink)
        view.isUserInteractionEnabled = false
        // A picture, with nothing in it to be read out. Hidden from SwiftUI's side
        // as well, but whatever drives the app from outside asks the view itself,
        // and SceneKit would answer by walking the trees while they are being
        // moved about.
        view.accessibilityElements = []
        #if DEBUG
        view.showsStatistics = Stage.current?["stats"] != nil
        #endif
        // Every shader compiled and every texture on the graphics chip before the
        // first frame is asked for, while the loading screen is still moving.
        let readiness = context.coordinator
        view.prepare([engine.scene]) { [weak view] _ in
            DispatchQueue.main.async {
                readiness.isPrepared = true
                view?.isPlaying = true
                view?.rendersContinuously = true
            }
        }
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        view.preferredFramesPerSecond = picture.framesPerSecond
        let finest = view.traitCollection.displayScale > 0 ? view.traitCollection.displayScale : 3
        let scale = finest * (picture == .sharp ? 1 : sharpness)
        if abs(view.contentScaleFactor - scale) > 0.01 { view.contentScaleFactor = scale }
        guard context.coordinator.isPrepared, view.rendersContinuously != isRunning else { return }
        view.isPlaying = isRunning
        view.rendersContinuously = isRunning
    }
}
