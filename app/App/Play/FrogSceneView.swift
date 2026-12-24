import SpriteKit
import SwiftUI

/// Shows the play field. Used in the place of SwiftUI's SpriteView: with `.allowsTransparency` that one stayed plain
/// grey in every screenshot although the scene was running. Here the view is opaque (the scene draws the pond picture
/// itself, see `FrogScene.setBackdrop`), and the scene is presented once the view has a real size.
struct FrogSceneView: UIViewRepresentable {
    let scene: FrogScene
    var isPaused = false

    func makeUIView(context: Context) -> FrogSKView {
        let view = FrogSKView(frame: CGRect(x: 0, y: 0, width: 390, height: 500))
        view.waiting = scene
        scene.isHeld = isPaused
        return view
    }

    func updateUIView(_ view: FrogSKView, context: Context) {
        scene.isHeld = isPaused
    }

    static func dismantleUIView(_ view: FrogSKView, coordinator: ()) {
        view.waiting = nil
        view.presentScene(nil)
    }
}

final class FrogSKView: SKView {
    /// Presented as soon as the view is in a window and has a size.
    var waiting: FrogScene?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        allowsTransparency = false
        ignoresSiblingOrder = true
        // 60 steady frames. iPhones give a game more only with a special key in Info.plist, which this app does not have.
        preferredFramesPerSecond = 60
        isMultipleTouchEnabled = true
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FrogSKView is only made in code")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        presentIfReady()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        presentIfReady()
    }

    private func presentIfReady() {
        guard let scene = waiting, window != nil, bounds.width > 40, bounds.height > 40 else { return }
        waiting = nil
        presentScene(scene)
    }
}
