import UIKit

/// The whole on-screen controller: lays out the controls, turns multi-touch into a PadState,
/// and (in edit mode) lets you drag, resize, hide and restore each control.
final class ControllerView: UIView, UIGestureRecognizerDelegate {
    var config: [Kind: ElementLayout] = LayoutStore.load()
    var onState: ((PadState) -> Void)?
    var onSelection: ((Kind?) -> Void)?
    var onLayoutChange: (([Kind: ElementLayout]) -> Void)?

    /// Reloads layout from persistent storage.
    func reloadLayout() {
        config = LayoutStore.load()
        setNeedsLayout()
    }

    private(set) var selected: Kind?
    private var elements: [Kind: ElementView] = [:]
    /// Back to front; touches hit the front-most visible control.
    private let order: [Kind] = [.touchpad, .leftStick, .rightStick, .l2, .r2, .l1, .r1,
                                 .up, .right, .down, .left, .triangle, .circle, .cross, .square,
                                 .share, .options, .gyroToggle, .ps, .l3, .r3]

    private struct Track {
        var kind: Kind?
        let slideable: Bool
        let startTime: TimeInterval
        let startPoint: CGPoint
        var point: CGPoint
        var maxMove: CGFloat = 0
        let fingerId: Int
    }
    private var tracks: [ObjectIdentifier: Track] = [:]
    private var fingerCounter = 0
    private var tapClickUntil: TimeInterval = 0
    private var lastEmitted = PadState()

    /// Elements drawn as active without a finger on them (the GYRO toggle while gyro steering is on).
    var latchedKinds: Set<Kind> = [] { didSet { refresh() } }
    private var editGestures: [UIGestureRecognizer] = []
    private var pinchStartScale: CGFloat = 1

    var isEditing = false {
        didSet {
            guard isEditing != oldValue else { return }
            tracks.removeAll()
            refresh()
            editGestures.forEach { $0.isEnabled = isEditing }
            elements.values.forEach { $0.editing = isEditing }
            select(nil)
        }
    }

    private static let opacityKey = "buttonOpacity"

    static var globalOpacity: CGFloat {
        get { CGFloat(UserDefaults.standard.float(forKey: opacityKey) == 0 ? 1 : UserDefaults.standard.float(forKey: opacityKey)) }
        set { UserDefaults.standard.set(Float(newValue), forKey: opacityKey) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        for kind in order {
            let v = ElementView(kind: kind)
            v.opacity = ControllerView.globalOpacity
            elements[kind] = v
            addSubview(v)
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        for g in [pan, pinch, tap] as [UIGestureRecognizer] {
            g.delegate = self
            g.isEnabled = false
            addGestureRecognizer(g)
            editGestures.append(g)
        }
    }

    func setGlobalOpacity(_ value: CGFloat) {
        let clamped = min(max(value, 0), 1)
        ControllerView.globalOpacity = clamped
        elements.values.forEach { $0.opacity = clamped }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // MARK: - Layout

    private var area: CGRect { bounds.inset(by: safeAreaInsets) }

    func frame(for kind: Kind) -> CGRect {
        guard let l = config[kind] else { return .zero }
        let a = area
        let size = CGSize(width: kind.baseSize.width * l.scale, height: kind.baseSize.height * l.scale)
        return CGRect(x: a.minX + a.width * l.cx - size.width / 2,
                      y: a.minY + a.height * l.cy - size.height / 2,
                      width: size.width, height: size.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for kind in order {
            guard let v = elements[kind] else { continue }
            v.frame = frame(for: kind)
            let layout = config[kind]
            v.isHidden = !(layout?.visible ?? true)
            v.opacity = layout?.opacity ?? 1
            v.setNeedsDisplay()
        }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func element(at p: CGPoint, buttonsOnly: Bool = false) -> Kind? {
        for kind in order.reversed() {
            guard config[kind]?.visible == true else { continue }
            if buttonsOnly && !kind.isButton { continue }
            if frame(for: kind).insetBy(dx: -4, dy: -4).contains(p) { return kind }
        }
        return nil
    }

    // MARK: - Playing

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isEditing else { return }
        for t in touches {
            let p = t.location(in: self)
            guard let kind = element(at: p) else { continue }
            fingerCounter = (fingerCounter + 1) % 128
            tracks[ObjectIdentifier(t)] = Track(kind: kind, slideable: kind.isButton, startTime: t.timestamp,
                                                startPoint: p, point: p, fingerId: fingerCounter)
        }
        refresh()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isEditing else { return }
        for t in touches {
            let key = ObjectIdentifier(t)
            guard var track = tracks[key] else { continue }
            let p = t.location(in: self)
            track.point = p
            track.maxMove = max(track.maxMove, hypot(p.x - track.startPoint.x, p.y - track.startPoint.y))
            if track.slideable { track.kind = element(at: p, buttonsOnly: true) }
            tracks[key] = track
        }
        refresh()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isEditing else { return }
        for t in touches {
            guard let track = tracks.removeValue(forKey: ObjectIdentifier(t)) else { continue }
            // A quick tap on the touchpad is a click of the pad.
            if track.kind == .touchpad, t.timestamp - track.startTime < 0.25, track.maxMove < 12 {
                tapClickUntil = ProcessInfo.processInfo.systemUptime + 0.09
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { [weak self] in self?.refresh() }
            }
        }
        refresh()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { tracks.removeValue(forKey: ObjectIdentifier(t)) }
        refresh()
    }

    private func clamp255(_ v: CGFloat) -> Int { min(max(Int(v.rounded()), 0), 255) }

    private func refresh() {
        var pressed = Set<Kind>()
        var sticks: [Kind: CGPoint] = [:]
        var padTouches: [(id: Int, p: CGPoint)] = []
        for (_, track) in tracks {
            guard let kind = track.kind else { continue }
            let f = frame(for: kind)
            switch kind {
            case .leftStick, .rightStick:
                let r = min(f.width, f.height) / 2 * 0.7
                var dx = (track.point.x - f.midX) / r
                var dy = (track.point.y - f.midY) / r
                let len = hypot(dx, dy)
                if len > 1 { dx /= len; dy /= len }
                sticks[kind] = CGPoint(x: dx, y: dy)
            case .touchpad:
                let nx = min(max((track.point.x - f.minX) / max(f.width, 1), 0), 1)
                let ny = min(max((track.point.y - f.minY) / max(f.height, 1), 0), 1)
                padTouches.append((id: track.fingerId, p: CGPoint(x: nx, y: ny)))
            default:
                pressed.insert(kind)
            }
        }
        padTouches.sort { $0.id < $1.id }
        let usedTouches = Array(padTouches.prefix(2))

        var s = PadState()
        for k in pressed { s.buttons |= k.bit }
        if pressed.contains(.l2) { s.l2 = 255 }
        if pressed.contains(.r2) { s.r2 = 255 }
        let clicking = ProcessInfo.processInfo.systemUptime < tapClickUntil
        if clicking { s.buttons |= Kind.touchpad.bit }
        if let p = sticks[.leftStick] { s.lx = clamp255(128 + p.x * 127); s.ly = clamp255(128 + p.y * 127) }
        if let p = sticks[.rightStick] { s.rx = clamp255(128 + p.x * 127); s.ry = clamp255(128 + p.y * 127) }
        s.touches = usedTouches.map {
            PadState.Touch(id: $0.id, x: Int($0.p.x * 1919), y: Int($0.p.y * 941))
        }

        for kind in order {
            elements[kind]?.pressed = pressed.contains(kind) || latchedKinds.contains(kind) || (kind == .touchpad && clicking)
        }
        elements[.leftStick]?.stick = sticks[.leftStick] ?? .zero
        elements[.rightStick]?.stick = sticks[.rightStick] ?? .zero
        elements[.touchpad]?.fingers = usedTouches.map { $0.p }

        if s != lastEmitted {
            lastEmitted = s
            onState?(s)
        }
    }

    // MARK: - Editing

    func select(_ kind: Kind?) {
        selected = kind
        for (k, v) in elements { v.highlighted = (k == kind) }
        onSelection?(kind)
    }

    var selectedScale: CGFloat? { selected.flatMap { config[$0]?.scale } }
    var selectedOpacity: CGFloat? { selected.flatMap { config[$0]?.opacity } }

    func setSelectedScale(_ scale: CGFloat) {
        guard let k = selected, var l = config[k] else { return }
        l.scale = min(max(scale, 0.4), 2.6)
        config[k] = l
        setNeedsLayout()
    }

    func setSelectedOpacity(_ opacity: CGFloat) {
        guard let k = selected, var l = config[k] else { return }
        l.opacity = min(max(opacity, 0), 1)
        config[k] = l
        setNeedsLayout()
    }

    func commitLayout() { onLayoutChange?(config) }

    func hideSelected() {
        guard let k = selected, var l = config[k] else { return }
        l.visible = false
        config[k] = l
        select(nil)
        setNeedsLayout()
        commitLayout()
    }

    var hiddenKinds: [Kind] { order.filter { config[$0]?.visible == false } }

    /// Brings a removed control back in the middle of the screen, selected, ready to drag.
    func restore(_ kind: Kind) {
        guard var l = config[kind] else { return }
        l.visible = true
        l.cx = 0.5
        l.cy = 0.5
        config[kind] = l
        setNeedsLayout()
        layoutIfNeeded()
        select(kind)
        commitLayout()
    }

    func resetLayout() {
        config = LayoutStore.defaults()
        select(nil)
        setNeedsLayout()
        commitLayout()
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            let loc = g.location(in: self)
            let t = g.translation(in: self)
            select(element(at: CGPoint(x: loc.x - t.x, y: loc.y - t.y)))
        case .changed:
            guard let k = selected, var l = config[k] else { return }
            let t = g.translation(in: self)
            g.setTranslation(.zero, in: self)
            let a = area
            l.cx = min(max(l.cx + t.x / max(a.width, 1), 0), 1)
            l.cy = min(max(l.cy + t.y / max(a.height, 1), 0), 1)
            config[k] = l
            setNeedsLayout()
        case .ended, .cancelled:
            if selected != nil { commitLayout() }
        default:
            break
        }
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began:
            pinchStartScale = selectedScale ?? 1
        case .changed:
            setSelectedScale(pinchStartScale * g.scale)
            onSelection?(selected)
        case .ended, .cancelled:
            if selected != nil { commitLayout() }
        default:
            break
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        select(element(at: g.location(in: self)))
    }
}
