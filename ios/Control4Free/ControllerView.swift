import UIKit

/// The whole on-screen controller: lays out the controls, turns multi-touch into a PadState,
/// and (in edit mode) lets you drag, resize, hide and restore each control.
final class ControllerView: UIView, UIGestureRecognizerDelegate {
    var config: [Kind: ElementLayout] = LayoutStore.load()
    var onState: ((PadState) -> Void)?
    var onSelection: ((Kind?) -> Void)?
    var onLayoutChange: (([Kind: ElementLayout]) -> Void)?
    /// Fired after every layout pass, so the shape panel can follow the selected control.
    var onSelectedFrameChange: (() -> Void)?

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

    // Touch camera (swipe): one finger that started in the free area of the right part of the screen
    var onCamera: ((Int, Int) -> Void)?
    private var camTouch: UITouch?
    private var camLast: CGPoint = .zero
    private var camSamples: [(t: TimeInterval, dx: CGFloat, dy: CGFloat)] = []
    private var camDt: TimeInterval = 0.008
    private var camLink: CADisplayLink?
    private var camOutX = 128
    private var camOutY = 128

    /// Elements drawn as active without a finger on them (the GYRO toggle while gyro steering is on).
    var latchedKinds: Set<Kind> = [] { didSet { refresh() } }
    private var editGestures: [UIGestureRecognizer] = []
    let lightbar = LightbarView()
    private var pinchStartScale: CGFloat = 1

    var isEditing = false {
        didSet {
            guard isEditing != oldValue else { return }
            tracks.removeAll()
            stopCamera()
            refresh()
            editGestures.forEach { $0.isEnabled = isEditing }
            elements.values.forEach { $0.editing = isEditing }
            // Fingers that are down when edit mode starts would never be released (touchesEnded is ignored while editing).
            if isEditing { cancelAllTouches() }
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
        addSubview(lightbar)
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
        var size = CGSize(width: kind.baseSize.width * l.scale, height: kind.baseSize.height * l.scale)
        if kind.supportsShape {
            // Stretch keeps the area: wider = lower, narrower = taller
            let ratio = max(0.5, min(2, l.stretch)).squareRoot()
            size = CGSize(width: size.width * ratio, height: size.height / ratio)
        }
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
            v.roundness = layout?.roundness(for: kind) ?? (kind.defaultRound ? 1 : 0.45)
            v.setNeedsDisplay()
        }
        layoutLightbar()
        onSelectedFrameChange?()
    }

    /// On the top edge of the touchpad, like on the controller; top center if the touchpad is removed.
    private func layoutLightbar() {
        if config[.touchpad]?.visible == true {
            let f = frame(for: .touchpad)
            lightbar.frame = CGRect(x: f.minX + f.width * 0.2, y: f.minY - 1, width: f.width * 0.6, height: 6)
        } else {
            lightbar.frame = CGRect(x: area.midX - 60, y: area.minY + 4, width: 120, height: 6)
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
            guard let kind = element(at: p) else {
                // Free area: on the right part of the screen this finger becomes the camera
                beginCamera(t, at: p)
                continue
            }
            fingerCounter = (fingerCounter + 1) % 128
            tracks[ObjectIdentifier(t)] = Track(kind: kind, slideable: kind.isButton, startTime: t.timestamp,
                                                startPoint: p, point: p, fingerId: fingerCounter)
        }
        refresh()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isEditing else { return }
        if let ct = camTouch, touches.contains(ct) { collectCameraSamples(ct, event) }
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
        if let ct = camTouch, touches.contains(ct) { stopCamera() }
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
        if let ct = camTouch, touches.contains(ct) { stopCamera() }
        for t in touches { tracks.removeValue(forKey: ObjectIdentifier(t)) }
        refresh()
    }

    private func clamp255(_ v: CGFloat) -> Int { min(max(Int(v.rounded()), 0), 255) }

    // MARK: - Touch camera (swipe to look)

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopCamera() }
    }

    /// A finger that starts in the free area (not on any control) of the right part of the screen is the camera.
    /// It stays the camera until it is lifted: it never presses the controls it slides over, and controls
    /// that were touched first are never turned into the camera. Other fingers press buttons as usual.
    private func beginCamera(_ t: UITouch, at p: CGPoint) {
        let st = TouchCamera.settings
        guard st.enabled, !isEditing, camTouch == nil else { return }
        guard p.x >= bounds.width * (1 - st.zone) else { return }
        camTouch = t
        camLast = p
        camSamples.removeAll()
        camDt = 0.008
        guard camLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(cameraTick))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        } else {
            link.preferredFramesPerSecond = 0
        }
        link.add(to: .main, forMode: .common)
        camLink = link
    }

    /// Every intermediate touch position (up to 120 per second) goes in, so fast swipes stay precise.
    private func collectCameraSamples(_ t: UITouch, _ event: UIEvent?) {
        let points = event?.coalescedTouches(for: t) ?? [t]
        var lastTime = camSamples.last?.t
        for c in points {
            let p = c.location(in: self)
            let dx = p.x - camLast.x
            let dy = p.y - camLast.y
            camLast = p
            if dx == 0 && dy == 0 { continue }
            camSamples.append((t: c.timestamp, dx: dx, dy: dy))
            if let last = lastTime {
                let gap = c.timestamp - last
                if gap > 0.002 && gap < 0.05 { camDt += (gap - camDt) * 0.2 }   // how often this screen reports touches
            }
            lastTime = c.timestamp
        }
    }

    private func stopCamera() {
        camTouch = nil
        camSamples.removeAll()
        camLink?.invalidate()
        camLink = nil
        if camOutX != 128 || camOutY != 128 {
            camOutX = 128
            camOutY = 128
            onCamera?(128, 128)
        }
    }

    /// Finger speed (points per second over a short window) -> camera speed. When the finger stops, the
    /// camera stops with it: no recent movement means no deflection at all.
    @objc private func cameraTick() {
        guard camTouch != nil else { return }
        let st = TouchCamera.settings
        let now = ProcessInfo.processInfo.systemUptime
        let window = max(0.016 + st.smoothing * 0.06, camDt * 2.2)
        camSamples.removeAll { now - $0.t > window }

        var vx = 0.0
        var vy = 0.0
        if let last = camSamples.last, now - last.t <= max(0.03, camDt * 2.5) {
            var sx = 0.0
            var sy = 0.0
            for sample in camSamples { sx += Double(sample.dx); sy += Double(sample.dy) }
            vx = sx / window
            vy = sy / window
        }

        func axis(_ speed: Double, _ sensitivity: Double) -> Double {
            let magnitude = abs(speed)
            guard magnitude > 6 else { return 0 }                      // sensor noise
            let normalized = magnitude / 1500.0 * sensitivity          // 1500 pt/s = full deflection at 1.0x
            let curved = min(1.0, pow(normalized, 1.0 + st.accel * 0.8))
            let lift = min(1.0, curved / 0.05)                         // fade in, so tiny movements do not jump
            let out = (st.deadzone * lift + curved * (1 - st.deadzone)) * st.maxOutput
            return speed < 0 ? -out : out
        }

        let x = 128 + Int((axis(vx, st.sensX) * 127).rounded())
        let y = 128 + Int((axis(vy, st.sensY) * 127).rounded())
        if x != camOutX || y != camOutY {
            camOutX = x
            camOutY = y
            onCamera?(x, y)
        }
    }

    /// Releases every virtual button, stick and touch (screen change, edit mode, app going inactive).
    /// The neutral state is sent to the PS4 at once, so nothing stays pressed.
    func cancelAllTouches() {
        stopCamera()
        tracks.removeAll()
        tapClickUntil = 0
        refresh()
    }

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

    var selectedSupportsShape: Bool { selected?.supportsShape ?? false }

    var selectedRoundness: CGFloat? {
        guard let k = selected, let l = config[k] else { return nil }
        return l.roundness(for: k)
    }

    var selectedStretch: CGFloat? { selected.flatMap { config[$0]?.stretch } }

    func setSelectedRoundness(_ value: CGFloat) {
        guard let k = selected, k.supportsShape, var l = config[k] else { return }
        l.corner = min(max(value, 0), 1)
        config[k] = l
        setNeedsLayout()
    }

    func setSelectedStretch(_ value: CGFloat) {
        guard let k = selected, k.supportsShape, var l = config[k] else { return }
        l.stretch = min(max(value, 0.5), 2)
        config[k] = l
        setNeedsLayout()
    }

    /// Gives every button the shape (roundness and stretch) of the selected one.
    func applySelectedShapeToAll() {
        guard let k = selected, k.supportsShape, let source = config[k] else { return }
        let corner = source.roundness(for: k)
        for other in order where other.supportsShape {
            guard var l = config[other] else { continue }
            l.corner = corner
            l.stretch = source.stretch
            config[other] = l
        }
        setNeedsLayout()
        commitLayout()
    }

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
        config = LayoutTemplates.preset(LayoutTemplates.activeIndex)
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


/// Small panel that floats next to the selected control while editing: size, shape (square to round) and stretch.
/// Drag a slider and the control changes right away.
final class ShapePanel: UIView {
    private unowned let pad: ControllerView
    /// The area the panel must stay clear of (the edit bar).
    var avoid: (() -> CGRect)?

    private let titleLabel = UILabel()
    private let sizeSlider = UISlider()
    private let opacitySlider = UISlider()
    private let roundSlider = UISlider()
    private let stretchSlider = UISlider()
    private let sizeValue = UILabel()
    private let opacityValue = UILabel()
    private let roundValue = UILabel()
    private let stretchValue = UILabel()
    private let applyAll = UIButton(type: .system)
    private let panelSize = CGSize(width: 236, height: 258)

    init(pad: ControllerView) {
        self.pad = pad
        super.init(frame: CGRect(origin: .zero, size: panelSize))
        backgroundColor = Theme.shade(0.82)
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = Theme.cg(Theme.ink(0.18))
        isHidden = true

        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = Theme.textPrimary

        sizeSlider.minimumValue = 0.4
        sizeSlider.maximumValue = 2.6
        opacitySlider.minimumValue = 0.1
        opacitySlider.maximumValue = 1
        roundSlider.minimumValue = 0
        roundSlider.maximumValue = 1
        stretchSlider.minimumValue = -1   // stretch = 2^value: 0.5 ... 1 ... 2
        stretchSlider.maximumValue = 1
        sizeSlider.addTarget(self, action: #selector(sizeChanged), for: .valueChanged)
        opacitySlider.addTarget(self, action: #selector(opacityChanged), for: .valueChanged)
        roundSlider.addTarget(self, action: #selector(roundChanged), for: .valueChanged)
        stretchSlider.addTarget(self, action: #selector(stretchChanged), for: .valueChanged)
        for slider in [sizeSlider, opacitySlider, roundSlider, stretchSlider] {
            slider.addTarget(self, action: #selector(commit), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        }

        applyAll.setTitle(tr("Эта форма — всем кнопкам", "Use this shape for all"), for: .normal)
        applyAll.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        applyAll.setTitleColor(Theme.textPrimary, for: .normal)
        applyAll.setTitleColor(Theme.ink(0.3), for: .disabled)
        applyAll.backgroundColor = Theme.ink(0.14)
        applyAll.layer.cornerRadius = 8
        applyAll.heightAnchor.constraint(equalToConstant: 30).isActive = true
        applyAll.addTarget(self, action: #selector(applyAllTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [
            titleLabel,
            group(tr("Размер", "Size"), sizeValue, sizeSlider),
            group(tr("Прозрачность", "Opacity"), opacityValue, opacitySlider),
            group(tr("Форма: квадрат ↔ круг", "Shape: square ↔ round"), roundValue, roundSlider),
            group(tr("Растяжение", "Stretch"), stretchValue, stretchSlider),
            applyAll,
        ])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func group(_ name: String, _ value: UILabel, _ slider: UISlider) -> UIStackView {
        let label = UILabel()
        label.text = name
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = Theme.ink(0.85)
        value.font = .systemFont(ofSize: 12, weight: .semibold)
        value.textColor = Theme.textPrimary
        value.textAlignment = .right
        value.setContentHuggingPriority(.required, for: .horizontal)
        let head = UIStackView(arrangedSubviews: [label, value])
        let g = UIStackView(arrangedSubviews: [head, slider])
        g.axis = .vertical
        g.spacing = 2
        return g
    }

    // MARK: Showing

    /// Selection or edit mode changed.
    func refresh() {
        guard pad.isEditing, let kind = pad.selected else {
            isHidden = true
            return
        }
        isHidden = false
        titleLabel.text = kind.title
        let supports = kind.supportsShape
        roundSlider.isEnabled = supports
        stretchSlider.isEnabled = supports
        applyAll.isEnabled = supports
        syncValues()
        reposition()
        superview?.bringSubviewToFront(self)
    }

    /// The selected control moved or changed size.
    func layoutChanged() {
        guard !isHidden else { return }
        syncValues()
        reposition()
    }

    private var isDragging: Bool { sizeSlider.isTracking || opacitySlider.isTracking || roundSlider.isTracking || stretchSlider.isTracking }

    private func syncValues() {
        if !sizeSlider.isTracking { sizeSlider.value = Float(pad.selectedScale ?? 1) }
        if !opacitySlider.isTracking { opacitySlider.value = Float(pad.selectedOpacity ?? 1) }
        if !roundSlider.isTracking { roundSlider.value = Float(pad.selectedRoundness ?? 0.45) }
        if !stretchSlider.isTracking { stretchSlider.value = Float(log2(Double(pad.selectedStretch ?? 1))) }
        updateLabels()
    }

    private func updateLabels() {
        sizeValue.text = String(format: "%.1fx", Double(sizeSlider.value))
        opacityValue.text = String(format: "%.0f%%", Double(opacitySlider.value) * 100)
        roundValue.text = String(format: "%.0f%%", Double(roundSlider.value) * 100)
        stretchValue.text = String(format: "%.1f", pow(2.0, Double(stretchSlider.value)))
    }

    /// Next to the selected control (right side if there is room, otherwise left), clear of the edit bar.
    private func reposition() {
        // While a slider is being dragged the panel stays where it is, so it does not run away from the finger
        guard !isHidden, !isDragging, let host = superview, let kind = pad.selected else { return }
        let target = pad.convert(pad.frame(for: kind), to: host)
        let bounds = host.bounds
        let safe = host.safeAreaInsets
        let gap: CGFloat = 12
        let minX = bounds.minX + safe.left + 8
        let maxX = bounds.maxX - safe.right - 8 - panelSize.width
        var x = target.maxX + gap
        if x > maxX { x = target.minX - gap - panelSize.width }
        x = min(max(x, minX), maxX)
        let minY = bounds.minY + safe.top + 8
        let maxY = bounds.maxY - safe.bottom - 8 - panelSize.height
        var y = min(max(target.midY - panelSize.height / 2, minY), maxY)
        var rect = CGRect(origin: CGPoint(x: x, y: y), size: panelSize)
        if let bar = avoid?(), !bar.isEmpty, rect.intersects(bar) {
            y = bar.midY > bounds.midY ? bar.minY - 6 - panelSize.height : bar.maxY + 6
            rect.origin.y = min(max(y, minY), maxY)
        }
        frame = rect
    }

    // MARK: Sliders

    @objc private func sizeChanged() {
        pad.setSelectedScale(CGFloat(sizeSlider.value))
        updateLabels()
    }

    @objc private func opacityChanged() {
        pad.setSelectedOpacity(CGFloat(opacitySlider.value))
        updateLabels()
    }

    @objc private func roundChanged() {
        pad.setSelectedRoundness(CGFloat(roundSlider.value))
        updateLabels()
    }

    @objc private func stretchChanged() {
        pad.setSelectedStretch(CGFloat(pow(2.0, Double(stretchSlider.value))))
        updateLabels()
    }

    @objc private func commit() {
        pad.commitLayout()
        reposition()
    }

    @objc private func applyAllTapped() {
        pad.applySelectedShapeToAll()
    }
}
