import SwiftUI

/// A fan turned by Core Animation. `symbolEffect` redraws through SwiftUI every
/// frame, which cost over 10 % CPU; a layer animation runs in the render server.
struct FanIcon: NSViewRepresentable {
    /// Zero keeps the fan still.
    let turnsPerSecond: Double
    let isDimmed: Bool

    func makeNSView(context: Context) -> FanLayerView { FanLayerView() }

    func updateNSView(_ view: FanLayerView, context: Context) {
        view.alphaValue = isDimmed ? 0.55 : 1
        view.turnsPerSecond = turnsPerSecond
    }
}

final class FanLayerView: NSView {
    private let blades = CALayer()
    var turnsPerSecond = 0.0 {
        didSet { if turnsPerSecond != oldValue { spin() } }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        blades.contentsGravity = .center
        layer?.addSublayer(blades)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        blades.bounds = bounds
        blades.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let scale = window?.backingScaleFactor else { return }
        let symbol = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 22, weight: .regular).applying(.init(paletteColors: [.white])))
        blades.contentsScale = scale
        blades.contents = symbol?.layerContents(forContentsScale: scale)
        spin()
    }

    private func spin() {
        // Continue from the angle on screen, so that a speed change does not jump.
        let angle = blades.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
        blades.removeAnimation(forKey: "spin")
        guard turnsPerSecond > 0 else { return }
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = angle
        rotation.toValue = angle - 2 * .pi
        rotation.duration = 1 / turnsPerSecond
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        blades.add(rotation, forKey: "spin")
    }
}
