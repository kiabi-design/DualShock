import UIKit

/// The DualShock 4 light bar, drawn as a soft glow from the top of the screen behind the controls.
/// It shows the color the PS4 reports for our controller.
final class LightbarView: UIView {
    enum Mode: Equatable {
        case off
        case waiting            // connecting / choosing a user: slow "breathing"
        case on
    }

    /// Settings switch, on by default.
    static let enabledKey = "lightbarEnabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var mode = Mode.off
    private var rgb: [Int] = []
    private static let pulseKey = "pulse"

    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        // An ellipse centred on the top edge: radius 60% of the width, 100% of the height.
        gradient.type = .radial
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 1.1, y: 1)
        gradient.locations = [0, 0.25, 0.55, 1]
        apply()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Default colors of controllers 1...4 on a PS4: blue, red, green, pink.
    static func slotColor(_ pad: Int) -> [Int] {
        let colors = [[0, 0, 255], [255, 0, 0], [0, 255, 0], [255, 0, 160]]
        return colors[min(max(pad, 0), colors.count - 1)]
    }

    func show(_ newMode: Mode, rgb newRGB: [Int]) {
        guard newMode != mode || newRGB != rgb else { return }
        mode = newMode
        rgb = newRGB
        apply()
    }

    private func apply() {
        layer.removeAnimation(forKey: Self.pulseKey)
        let c = rgb.count >= 3 ? rgb.prefix(3).map { CGFloat(min(max($0, 0), 255)) / 255 } : [0, 0, 0]
        let peak = c.max() ?? 0
        // Black means the light is switched off.
        let lit = mode != .off && peak > 0
        // A real LED still looks bright at low values, a screen does not: lift dim colors.
        let k = lit ? peak.squareRoot() / peak : 0
        let color = UIColor(red: c[0] * k, green: c[1] * k, blue: c[2] * k, alpha: 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)   // games change the color quickly: no implicit fade
        let strength: [CGFloat] = lit ? [0.95, 0.65, 0.25, 0.06] : [0, 0, 0, 0]
        gradient.colors = strength.map { color.withAlphaComponent($0).cgColor }
        CATransaction.commit()

        if lit && mode == .waiting {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.15
            pulse.duration = 0.9
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.isRemovedOnCompletion = false   // keep breathing after the app returns from background
            layer.add(pulse, forKey: Self.pulseKey)
        }
    }
}
