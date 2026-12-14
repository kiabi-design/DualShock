import UIKit

/// Draws one on-screen control. Touch handling lives in ControllerView; this view only shows state.
final class ElementView: UIView {
    let kind: Kind
    var pressed = false { didSet { if pressed != oldValue { setNeedsDisplay() } } }
    var stick = CGPoint.zero { didSet { if stick != oldValue { setNeedsDisplay() } } }
    var fingers: [CGPoint] = [] { didSet { setNeedsDisplay() } }
    var highlighted = false { didSet { setNeedsDisplay() } }
    var editing = false { didSet { setNeedsDisplay() } }
    var opacity: CGFloat = 1 { didSet { if opacity != oldValue { setNeedsDisplay() } } }
    /// 0 = square corners ... 1 = round (sticks and the touchpad ignore it).
    var roundness: CGFloat = 0.45 { didSet { if roundness != oldValue { setNeedsDisplay() } } }

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ rect: CGRect) {
        let b = bounds.insetBy(dx: 2, dy: 2)
        let o = opacity
        let fill = UIColor(white: 1, alpha: (pressed ? 0.42 : 0.10) * o)
        let stroke = UIColor(white: 1, alpha: 0.7 * o)
        switch kind {
        case .leftStick, .rightStick: drawStick(b, stroke, o)
        case .touchpad: drawTouchpad(b, fill, stroke, o)
        case .triangle, .circle, .cross, .square: drawFace(b, fill, stroke, o)
        case .up, .right, .down, .left: drawDirection(b, fill, stroke, o)
        default: drawLabelled(b, fill, stroke, o)
        }
        if highlighted {
            outline(UIColor.yellow, width: 3, dashed: false)
        } else if editing {
            outline(UIColor(white: 1, alpha: 0.5), width: 1, dashed: true)
        }
    }

    private func outline(_ color: UIColor, width: CGFloat, dashed: Bool) {
        let box = bounds.insetBy(dx: 1, dy: 1)
        let p = kind.supportsShape ? body(box) : UIBezierPath(roundedRect: box, cornerRadius: 10)
        p.lineWidth = width
        if dashed { p.setLineDash([5, 4], count: 2, phase: 0) }
        color.setStroke()
        p.stroke()
    }

    /// The body of a button: corner radius follows the roundness slider (half of the short side = round).
    private func body(_ b: CGRect) -> UIBezierPath {
        UIBezierPath(roundedRect: b, cornerRadius: roundness * min(b.width, b.height) / 2)
    }

    private func circle(_ b: CGRect) -> UIBezierPath {
        let r = min(b.width, b.height) / 2
        return UIBezierPath(arcCenter: CGPoint(x: b.midX, y: b.midY), radius: r,
                            startAngle: 0, endAngle: .pi * 2, clockwise: true)
    }

    private func drawText(_ s: String, size: CGFloat, alpha: CGFloat) {
        guard !s.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: UIColor(white: 1, alpha: 0.9 * alpha),
        ]
        let text = s as NSString
        let sz = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: bounds.midX - sz.width / 2, y: bounds.midY - sz.height / 2), withAttributes: attrs)
    }

    private func drawStick(_ b: CGRect, _ stroke: UIColor, _ o: CGFloat) {
        let r = min(b.width, b.height) / 2
        let outer = circle(b)
        UIColor(white: 1, alpha: 0.06 * o).setFill()
        outer.fill()
        stroke.setStroke()
        outer.lineWidth = 2
        outer.stroke()
        let thumbR = r * 0.3
        let travel = r * 0.7
        let c = CGPoint(x: b.midX + stick.x * travel, y: b.midY + stick.y * travel)
        let thumb = UIBezierPath(arcCenter: c, radius: thumbR, startAngle: 0, endAngle: .pi * 2, clockwise: true)
        UIColor(white: 1, alpha: (stick == .zero ? 0.25 : 0.5) * o).setFill()
        thumb.fill()
        stroke.setStroke()
        thumb.lineWidth = 2
        thumb.stroke()
    }

    private func drawTouchpad(_ b: CGRect, _ fill: UIColor, _ stroke: UIColor, _ o: CGFloat) {
        let p = UIBezierPath(roundedRect: b, cornerRadius: 16)
        fill.setFill()
        p.fill()
        stroke.setStroke()
        p.lineWidth = 2
        p.stroke()
        if fingers.isEmpty { drawText("TOUCHPAD", size: 13, alpha: o) }
        for f in fingers {
            let c = CGPoint(x: b.minX + f.x * b.width, y: b.minY + f.y * b.height)
            let dot = UIBezierPath(arcCenter: c, radius: 16, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            UIColor(white: 1, alpha: 0.55 * o).setFill()
            dot.fill()
        }
    }

    private func drawFace(_ b: CGRect, _ fill: UIColor, _ stroke: UIColor, _ o: CGFloat) {
        let ring = body(b)
        fill.setFill()
        ring.fill()
        stroke.setStroke()
        ring.lineWidth = 2
        ring.stroke()

        let c = CGPoint(x: b.midX, y: b.midY)
        let g = min(b.width, b.height) * 0.22
        let glyph = UIBezierPath()
        let color: UIColor
        switch kind {
        case .triangle:
            color = UIColor(red: 0.25, green: 0.8, blue: 0.65, alpha: 1 * o)
            glyph.move(to: CGPoint(x: c.x, y: c.y - g))
            glyph.addLine(to: CGPoint(x: c.x + g * 0.95, y: c.y + g * 0.75))
            glyph.addLine(to: CGPoint(x: c.x - g * 0.95, y: c.y + g * 0.75))
            glyph.close()
        case .circle:
            color = UIColor(red: 0.95, green: 0.35, blue: 0.4, alpha: 1 * o)
            glyph.addArc(withCenter: c, radius: g, startAngle: 0, endAngle: .pi * 2, clockwise: true)
        case .cross:
            color = UIColor(red: 0.4, green: 0.6, blue: 1, alpha: 1 * o)
            glyph.move(to: CGPoint(x: c.x - g, y: c.y - g))
            glyph.addLine(to: CGPoint(x: c.x + g, y: c.y + g))
            glyph.move(to: CGPoint(x: c.x + g, y: c.y - g))
            glyph.addLine(to: CGPoint(x: c.x - g, y: c.y + g))
        default:
            color = UIColor(red: 0.9, green: 0.55, blue: 0.8, alpha: 1 * o)
            glyph.append(UIBezierPath(rect: CGRect(x: c.x - g, y: c.y - g, width: g * 2, height: g * 2)))
        }
        glyph.lineWidth = 3.5
        glyph.lineCapStyle = .round
        glyph.lineJoinStyle = .round
        color.setStroke()
        glyph.stroke()
    }

    private func drawDirection(_ b: CGRect, _ fill: UIColor, _ stroke: UIColor, _ o: CGFloat) {
        let box = body(b)
        fill.setFill()
        box.fill()
        stroke.setStroke()
        box.lineWidth = 2
        box.stroke()

        let s = min(b.width, b.height) * 0.2
        let arrow = UIBezierPath()
        arrow.move(to: CGPoint(x: 0, y: -s))
        arrow.addLine(to: CGPoint(x: s, y: s * 0.7))
        arrow.addLine(to: CGPoint(x: -s, y: s * 0.7))
        arrow.close()
        var angle: CGFloat = 0
        switch kind {
        case .right: angle = .pi / 2
        case .down: angle = .pi
        case .left: angle = -.pi / 2
        default: angle = 0
        }
        arrow.apply(CGAffineTransform(rotationAngle: angle))
        arrow.apply(CGAffineTransform(translationX: b.midX, y: b.midY))
        UIColor(white: 1, alpha: 0.8 * o).setFill()
        arrow.fill()
    }

    private func drawLabelled(_ b: CGRect, _ fill: UIColor, _ stroke: UIColor, _ o: CGFloat) {
        let round = roundness > 0.85
        let shape = body(b)
        fill.setFill()
        shape.fill()
        stroke.setStroke()
        shape.lineWidth = 2
        shape.stroke()
        let size = max(10, min(b.width, b.height) * (round ? 0.36 : 0.42))
        drawText(kind.label, size: size, alpha: o)
    }
}
