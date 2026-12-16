import UIKit

/// The DualShock 4 light bar: a thin glowing strip. It shows the color the PS4 reports for our controller.
final class LightbarView: UIView {
    enum Mode: Equatable {
        case off
        case waiting            // connecting / choosing a user: slow "breathing"
        case on
    }

    private var mode = Mode.off
    private var rgb: [Int] = []
    private static let pulseKey = "pulse"

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 3
        layer.shadowOffset = .zero
        layer.shadowRadius = 12
        apply()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds.insetBy(dx: -3, dy: -3), cornerRadius: 6).cgPath
    }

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
        guard mode != .off, peak > 0 else {
            backgroundColor = UIColor(white: 0.5, alpha: 0.25)
            layer.shadowOpacity = 0
            alpha = 1
            return
        }
        // A real LED still looks bright at low values, a screen does not: lift dim colors.
        let k = peak.squareRoot() / peak
        let color = UIColor(red: c[0] * k, green: c[1] * k, blue: c[2] * k, alpha: 1)
        backgroundColor = color
        layer.shadowColor = color.cgColor
        layer.shadowOpacity = 1
        alpha = 1
        if mode == .waiting {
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
