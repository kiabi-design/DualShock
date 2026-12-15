import UIKit

/// Current app language override ("ru", "en", or nil for system default).
private var appLanguageOverride: String? {
    get { UserDefaults.standard.string(forKey: "appLanguage") }
    set { UserDefaults.standard.set(newValue, forKey: "appLanguage") }
}

/// Returns localized string. Uses manual override if set, otherwise system language.
func tr(_ ru: String, _ en: String) -> String {
    var lang = Locale.preferredLanguages.first ?? "en"
    if let saved = appLanguageOverride, saved == "ru" || saved == "en" { lang = saved }
    return lang.hasPrefix("ru") ? ru : en
}

/// Available app languages.
enum AppLanguage: String, CaseIterable {
    case system = "system"
    case ru = "ru"
    case en = "en"

    var title: String {
        switch self {
        case .system: return tr("Системный", "System")
        case .ru: return "Русский"
        case .en: return "English"
        }
    }

    var code: String? {
        switch self {
        case .system: return nil
        case .ru: return "ru"
        case .en: return "en"
        }
    }

    static var current: AppLanguage {
        let saved = UserDefaults.standard.string(forKey: "appLanguage")
        return AppLanguage(rawValue: saved ?? "system") ?? .system
    }

    func select() {
        if let code = code {
            UserDefaults.standard.set(code, forKey: "appLanguage")
        } else {
            UserDefaults.standard.removeObject(forKey: "appLanguage")
        }
    }
}

/// The two designs: black and white. Colors follow the interface style of the window, which is set from this
/// choice, so switching changes the whole app at once.
enum AppTheme: String {
    case dark, light

    private static let key = "appTheme"

    static var current: AppTheme {
        AppTheme(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .dark
    }

    var style: UIUserInterfaceStyle { self == .light ? .light : .dark }

    static func set(_ theme: AppTheme) {
        UserDefaults.standard.set(theme.rawValue, forKey: key)
        applyToWindow()
    }

    /// Sets the interface style (system controls, alerts and keyboards follow it) and the tint of the window.
    static func apply(to window: UIWindow?) {
        window?.overrideUserInterfaceStyle = current.style
        window?.tintColor = Theme.accent
    }

    static func applyToWindow() {
        apply(to: (UIApplication.shared.delegate as? AppDelegate)?.window)
    }
}

/// Black and white palette. Every color is dynamic: it resolves to the value of the active design.
enum Theme {
    private static func themed(dark: UIColor, light: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .light ? light : dark }
    }

    static let background = themed(dark: .black, light: .white)
    static let surface = themed(dark: UIColor(white: 0.07, alpha: 1), light: UIColor(white: 0.95, alpha: 1))
    static let surfaceElevated = themed(dark: UIColor(white: 0.10, alpha: 1), light: UIColor(white: 0.92, alpha: 1))
    static let surfaceHighlight = themed(dark: UIColor(white: 0.17, alpha: 1), light: UIColor(white: 0.86, alpha: 1))
    static let borderColor = themed(dark: UIColor(white: 1, alpha: 0.14), light: UIColor(white: 0, alpha: 0.12))
    static let textPrimary = themed(dark: .white, light: .black)
    static let textSecondary = themed(dark: UIColor(white: 1, alpha: 0.7), light: UIColor(white: 0, alpha: 0.65))
    static let textTertiary = themed(dark: UIColor(white: 1, alpha: 0.45), light: UIColor(white: 0, alpha: 0.45))
    static let switchOff = themed(dark: UIColor(white: 0.23, alpha: 1), light: UIColor(white: 0.82, alpha: 1))
    static let destructive = themed(dark: UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 1), light: UIColor(red: 0.85, green: 0.15, blue: 0.15, alpha: 1))
    /// The main emphasis color (filled buttons, selected items, switches): white in the black design, black in the white one.
    static let accent = themed(dark: .white, light: .black)
    /// Text and icons placed on top of the accent color.
    static let onAccent = themed(dark: .black, light: .white)
    static let warning = themed(dark: UIColor(red: 1, green: 0.78, blue: 0.4, alpha: 1), light: UIColor(red: 0.75, green: 0.45, blue: 0, alpha: 1))

    /// Foreground ink with the given opacity (white on black, black on white).
    static func ink(_ alpha: CGFloat) -> UIColor {
        themed(dark: UIColor(white: 1, alpha: alpha), light: UIColor(white: 0, alpha: alpha))
    }

    /// The opposite of ink: used for translucent panels laid over the game screen.
    static func shade(_ alpha: CGFloat) -> UIColor {
        themed(dark: UIColor(white: 0, alpha: alpha), light: UIColor(white: 1, alpha: alpha))
    }

    /// For CALayer colors: resolved for the active design.
    static func cg(_ color: UIColor) -> CGColor {
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: AppTheme.current.style)).cgColor
    }

    static var border: CGColor { cg(borderColor) }

    static func style(_ button: UIButton, filled: Bool) {
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        button.layer.cornerRadius = 12
        button.setTitleColor(filled ? onAccent : textPrimary, for: .normal)
        button.setTitleColor(ink(0.35), for: .disabled)
        button.backgroundColor = filled ? accent : ink(0.1)
    }
}

/// The complete state of one virtual DualShock 4, in the units the PS4 service expects.
struct PadState: Equatable {
    struct Touch: Equatable {
        var id: Int
        var x: Int   // 0...1919
        var y: Int   // 0...941
    }
    var buttons = 0
    var lx = 128, ly = 128, rx = 128, ry = 128
    var l2 = 0, r2 = 0
    var touches: [Touch] = []
}

/// Every on-screen control. Each one can be moved, resized and removed on its own.
enum Kind: String, CaseIterable {
    case up, right, down, left, triangle, circle, cross, square
    case l1, r1, l2, r2, l3, r3
    case share, options, ps, touchpad, leftStick, rightStick
    case gyroToggle  // Gyro steering on/off button

    /// Bit in the `buttons` mask (docs/protocol.md). Sticks have none.
    var bit: Int {
        switch self {
        case .share: return 0x0001
        case .l3: return 0x0002
        case .r3: return 0x0004
        case .options: return 0x0008
        case .up: return 0x0010
        case .right: return 0x0020
        case .down: return 0x0040
        case .left: return 0x0080
        case .l2: return 0x0100
        case .r2: return 0x0200
        case .l1: return 0x0400
        case .r1: return 0x0800
        case .triangle: return 0x1000
        case .circle: return 0x2000
        case .cross: return 0x4000
        case .square: return 0x8000
        case .ps: return 0x10000
        case .touchpad: return 0x100000
        case .gyroToggle: return 0x200000  // Custom bit for gyro toggle
        case .leftStick, .rightStick: return 0
        }
    }

    var isStick: Bool { self == .leftStick || self == .rightStick }

    /// Buttons that are drawn round unless the user changes it.
    var defaultRound: Bool {
        switch self {
        case .triangle, .circle, .cross, .square, .ps, .l3, .r3, .leftStick, .rightStick: return true
        default: return false
        }
    }

    /// Everything except the sticks (always round) and the touchpad (always a rectangle) can be round or square.
    var supportsShape: Bool { !isStick && self != .touchpad }
    /// A plain press-and-release control (a finger can slide from one to the next).
    var isButton: Bool { !isStick && self != .touchpad }

    var label: String {
        switch self {
        case .l1: return "L1"
        case .r1: return "R1"
        case .l2: return "L2"
        case .r2: return "R2"
        case .l3: return "L3"
        case .r3: return "R3"
        case .share: return "SHARE"
        case .options: return "OPTIONS"
        case .ps: return "PS"
        case .gyroToggle: return "GYRO"
        default: return ""
        }
    }

    var title: String {
        switch self {
        case .up: return tr("Вверх", "D-pad up")
        case .right: return tr("Вправо", "D-pad right")
        case .down: return tr("Вниз", "D-pad down")
        case .left: return tr("Влево", "D-pad left")
        case .triangle: return tr("Треугольник", "Triangle")
        case .circle: return tr("Круг", "Circle")
        case .cross: return tr("Крест", "Cross")
        case .square: return tr("Квадрат", "Square")
        case .l1: return "L1"
        case .r1: return "R1"
        case .l2: return "L2"
        case .r2: return "R2"
        case .l3: return "L3"
        case .r3: return "R3"
        case .share: return "Share"
        case .options: return "Options"
        case .ps: return "PS"
        case .touchpad: return tr("Тачпад", "Touchpad")
        case .leftStick: return tr("Левый стик", "Left stick")
        case .rightStick: return tr("Правый стик", "Right stick")
        case .gyroToggle: return tr("Гиро-руль", "Gyro Steering")
        }
    }

    /// Size in points at scale 1.
    var baseSize: CGSize {
        switch self {
        case .up, .right, .down, .left: return CGSize(width: 54, height: 54)
        case .triangle, .circle, .cross, .square: return CGSize(width: 60, height: 60)
        case .l1, .r1: return CGSize(width: 96, height: 44)
        case .l2, .r2: return CGSize(width: 96, height: 52)
        case .l3, .r3: return CGSize(width: 48, height: 48)
        case .share, .options: return CGSize(width: 70, height: 32)
        case .ps: return CGSize(width: 48, height: 48)
        case .touchpad: return CGSize(width: 280, height: 130)
        case .leftStick, .rightStick: return CGSize(width: 140, height: 140)
        case .gyroToggle: return CGSize(width: 70, height: 44)
        }
    }
}

/// Where one control sits: centre as a fraction of the screen's safe area, a size factor, and whether it's shown.
struct ElementLayout: Codable, Equatable {
    var cx: CGFloat
    var cy: CGFloat
    var scale: CGFloat
    var visible: Bool
    var opacity: CGFloat = 1   // Per-button opacity (0...1)
    var shape: String? = nil   // Template presets: "round", "square" or nil = the button's usual look
    var corner: CGFloat? = nil // Corner roundness set by hand: 0 = square, 1 = round; nil = not touched
    var stretch: CGFloat = 1   // >1 wider and lower, <1 narrower and taller (same area)

    init(cx: CGFloat, cy: CGFloat, scale: CGFloat, visible: Bool, opacity: CGFloat = 1,
         shape: String? = nil, corner: CGFloat? = nil, stretch: CGFloat = 1) {
        self.cx = cx
        self.cy = cy
        self.scale = scale
        self.visible = visible
        self.opacity = opacity
        self.shape = shape
        self.corner = corner
        self.stretch = stretch
    }

    private enum CodingKeys: String, CodingKey { case cx, cy, scale, visible, opacity, shape, corner, stretch }

    /// Older saved layouts miss the newer fields: they must still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cx = try c.decode(CGFloat.self, forKey: .cx)
        cy = try c.decode(CGFloat.self, forKey: .cy)
        scale = try c.decode(CGFloat.self, forKey: .scale)
        visible = try c.decode(Bool.self, forKey: .visible)
        opacity = try c.decodeIfPresent(CGFloat.self, forKey: .opacity) ?? 1
        shape = try c.decodeIfPresent(String.self, forKey: .shape)
        corner = try c.decodeIfPresent(CGFloat.self, forKey: .corner)
        stretch = try c.decodeIfPresent(CGFloat.self, forKey: .stretch) ?? 1
    }

    /// 0 = square corners ... 1 = fully round. Sticks are always round, the touchpad keeps its own look.
    func roundness(for kind: Kind) -> CGFloat {
        if kind.isStick { return 1 }
        if let corner = corner { return min(max(corner, 0), 1) }
        switch shape {
        case "round": return 1
        case "square": return 0
        default: return kind.defaultRound ? 1 : 0.45
        }
    }
}

enum LayoutStore {
    private static let key = "layout.v1"

    static func defaults() -> [Kind: ElementLayout] {
        let table: [(Kind, CGFloat, CGFloat)] = [
            (.l2, 0.07, 0.08), (.l1, 0.19, 0.08), (.r1, 0.81, 0.08), (.r2, 0.93, 0.08),
            (.share, 0.37, 0.09), (.options, 0.63, 0.09),
            (.gyroToggle, 0.50, 0.09),  // Top center, between share and options
            (.touchpad, 0.50, 0.36),
            (.up, 0.13, 0.28), (.left, 0.06, 0.42), (.right, 0.20, 0.42), (.down, 0.13, 0.56),
            (.triangle, 0.87, 0.28), (.square, 0.80, 0.42), (.circle, 0.94, 0.42), (.cross, 0.87, 0.56),
            (.leftStick, 0.32, 0.72), (.rightStick, 0.68, 0.72),
            (.ps, 0.50, 0.64), (.l3, 0.42, 0.88), (.r3, 0.58, 0.88),
        ]
        var result: [Kind: ElementLayout] = [:]
        for (kind, x, y) in table {
            result[kind] = ElementLayout(cx: x, cy: y, scale: 1, visible: true)
        }
        return result
    }

    static func load() -> [Kind: ElementLayout] {
        var layout = defaults()
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([String: ElementLayout].self, from: data) else { return layout }
        for (name, value) in saved {
            if let kind = Kind(rawValue: name) { layout[kind] = value }
        }
        return layout
    }

    static func save(_ layout: [Kind: ElementLayout]) {
        var raw: [String: ElementLayout] = [:]
        for (kind, value) in layout { raw[kind.rawValue] = value }
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: key)
            // Whatever is on screen belongs to the active template: edits are kept in its slot
            LayoutTemplates.storeActive(layout)
            NotificationCenter.default.post(name: NSNotification.Name("LayoutDidChange"), object: nil)
        }
    }
}


/// Six layout templates with their own names, switchable in settings and during the game.
/// The active template is the one on screen; every edit is stored into its slot.
enum LayoutTemplates {
    static let count = 6
    private static let activeKey = "layoutTemplates.active"
    private static let initKey = "layoutTemplates.initialized"

    static var activeIndex: Int {
        get { min(max(UserDefaults.standard.integer(forKey: activeKey), 0), count - 1) }
        set { UserDefaults.standard.set(min(max(newValue, 0), count - 1), forKey: activeKey) }
    }

    static func defaultName(_ i: Int) -> String {
        let names = [tr("Стандарт", "Standard"), tr("Шутер", "Shooter"), tr("Гонки", "Racing"),
                     tr("Платформер", "Platformer"), tr("Минимализм", "Minimal"), tr("Мой", "Custom")]
        return names[min(max(i, 0), count - 1)]
    }

    static func details(_ i: Int) -> String {
        let text = [tr("Полный геймпад", "Full gamepad"),
                    tr("GTA, Call of Duty: крупные стики, без тачпада", "GTA, Call of Duty: big sticks, no touchpad"),
                    tr("Крупные L2/R2, руль гироскопом", "Big L2/R2, steer with the gyro"),
                    tr("Крупные крестовина и кнопки, без стиков", "Big D-pad and buttons, no sticks"),
                    tr("Только нужное, полупрозрачно, круглые кнопки", "Only the essentials, translucent, round buttons"),
                    tr("Ваша собственная раскладка", "Your own layout")]
        return text[min(max(i, 0), count - 1)]
    }

    static func name(_ i: Int) -> String {
        if let custom = UserDefaults.standard.string(forKey: "layoutTemplates.name.\(i)"), !custom.isEmpty { return custom }
        return defaultName(i)
    }

    static func setName(_ name: String, at i: Int) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "layoutTemplates.name.\(i)"
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(String(trimmed.prefix(24)), forKey: key)
        }
    }

    private static func slotKey(_ i: Int) -> String { "layoutTemplates.layout.\(i)" }

    private static func encode(_ layout: [Kind: ElementLayout]) -> Data? {
        var raw: [String: ElementLayout] = [:]
        for (kind, value) in layout { raw[kind.rawValue] = value }
        return try? JSONEncoder().encode(raw)
    }

    private static func decode(_ data: Data) -> [Kind: ElementLayout]? {
        guard let saved = try? JSONDecoder().decode([String: ElementLayout].self, from: data) else { return nil }
        var layout = LayoutStore.defaults()
        for (name, value) in saved {
            if let kind = Kind(rawValue: name) { layout[kind] = value }
        }
        return layout
    }

    /// First use: template 1 takes over the layout the user already had, so nothing is lost.
    private static func ensureInitialized() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: initKey) else { return }
        d.set(true, forKey: initKey)
        if d.data(forKey: "layout.v1") != nil, let data = encode(LayoutStore.load()) {
            d.set(data, forKey: slotKey(0))
        }
    }

    static func layout(at i: Int) -> [Kind: ElementLayout] {
        ensureInitialized()
        if let data = UserDefaults.standard.data(forKey: slotKey(i)), let layout = decode(data) { return layout }
        return preset(i)
    }

    /// Called by LayoutStore.save: the layout on screen is stored into the active slot.
    static func storeActive(_ layout: [Kind: ElementLayout]) {
        ensureInitialized()
        if let data = encode(layout) { UserDefaults.standard.set(data, forKey: slotKey(activeIndex)) }
    }

    /// Makes a template the active one and puts it on screen (the gamepad reloads through LayoutDidChange).
    static func select(_ i: Int) {
        ensureInitialized()
        activeIndex = i
        LayoutStore.save(layout(at: i))
    }

    static func resetSlot(_ i: Int) {
        ensureInitialized()
        UserDefaults.standard.removeObject(forKey: slotKey(i))
        if i == activeIndex { LayoutStore.save(preset(i)) }
    }

    static func resetAll() {
        ensureInitialized()
        for i in 0..<count {
            UserDefaults.standard.removeObject(forKey: slotKey(i))
            UserDefaults.standard.removeObject(forKey: "layoutTemplates.name.\(i)")
        }
        select(0)
    }

    /// The factory look of each template.
    static func preset(_ i: Int) -> [Kind: ElementLayout] {
        var l = LayoutStore.defaults()
        func put(_ k: Kind, x: CGFloat? = nil, y: CGFloat? = nil, scale: CGFloat? = nil, shape: String? = nil) {
            guard var e = l[k] else { return }
            if let x = x { e.cx = x }
            if let y = y { e.cy = y }
            if let scale = scale { e.scale = scale }
            if let shape = shape { e.shape = shape }
            l[k] = e
        }
        func hide(_ kinds: Kind...) { for k in kinds { l[k]?.visible = false } }
        let buttons: [Kind] = [.up, .right, .down, .left, .triangle, .circle, .cross, .square,
                               .l1, .r1, .l2, .r2, .l3, .r3, .share, .options, .ps, .gyroToggle]

        switch i {
        case 1: // Shooter: big left stick low on the left, D-pad pulled in, no touchpad
            hide(.touchpad)
            put(.leftStick, x: 0.15, y: 0.70, scale: 1.1)
            put(.up, x: 0.31, y: 0.30, scale: 0.9); put(.left, x: 0.25, y: 0.42, scale: 0.9)
            put(.right, x: 0.37, y: 0.42, scale: 0.9); put(.down, x: 0.31, y: 0.54, scale: 0.9)
            put(.l3, x: 0.27, y: 0.90); put(.ps, x: 0.50, y: 0.30)
        case 2: // Racing: huge pedals, small sticks, everything else in the middle
            hide(.touchpad, .ps, .l3, .r3)
            put(.l2, x: 0.12, y: 0.62, scale: 1.7); put(.r2, x: 0.88, y: 0.62, scale: 1.9)
            put(.l1, x: 0.12, y: 0.20, scale: 1.2); put(.r1, x: 0.88, y: 0.20, scale: 1.4)
            put(.up, x: 0.44, y: 0.26, scale: 0.85); put(.left, x: 0.38, y: 0.38, scale: 0.85)
            put(.right, x: 0.50, y: 0.38, scale: 0.85); put(.down, x: 0.44, y: 0.50, scale: 0.85)
            put(.triangle, x: 0.66, y: 0.26, scale: 0.85); put(.square, x: 0.60, y: 0.38, scale: 0.85)
            put(.circle, x: 0.72, y: 0.38, scale: 0.85); put(.cross, x: 0.66, y: 0.50, scale: 0.85)
            put(.leftStick, x: 0.36, y: 0.78, scale: 0.8); put(.rightStick, x: 0.64, y: 0.78, scale: 0.8)
        case 3: // Platformer / fighting: big D-pad and face buttons, no sticks
            hide(.touchpad, .leftStick, .rightStick, .ps, .l3, .r3, .gyroToggle)
            for k in [Kind.up, .right, .down, .left] { put(k, scale: 1.3) }
            for k in [Kind.triangle, .circle, .cross, .square] { put(k, scale: 1.35) }
        case 4: // Minimal: only the essentials, round and translucent
            hide(.touchpad, .ps, .l3, .r3, .share, .gyroToggle)
            for k in buttons { put(k, shape: "round") }
            for k in Array(l.keys) { l[k]?.opacity = 0.55 }
        default: // 0 Standard, 5 Custom (starts as the standard layout)
            break
        }
        return l
    }
}


/// Swipe-to-look: the free area on the right part of the screen turns finger speed into camera speed
/// (the right stick on the PS4), like in mobile shooters. Values are stored in UserDefaults and read live.
enum TouchCamera {
    struct Settings {
        var enabled: Bool
        var zone: CGFloat      // share of the screen width, measured from the right edge
        var sensX: Double
        var sensY: Double
        var accel: Double      // 0 = linear ... 1 = strong acceleration curve
        var smoothing: Double  // 0 = raw ... 0.9 = soft
        var deadzone: Double   // how far past the game's own stick deadzone the camera starts
        var maxOutput: Double  // cap of the stick deflection
    }

    private static func key(_ name: String) -> String { "touchCamera." + name }

    private static func value(_ name: String, _ fallback: Double) -> Double {
        UserDefaults.standard.object(forKey: key(name)) != nil ? UserDefaults.standard.double(forKey: key(name)) : fallback
    }

    static var settings: Settings {
        let enabled = UserDefaults.standard.object(forKey: key("enabled")) as? Bool ?? true
        return Settings(enabled: enabled,
                        zone: CGFloat(min(max(value("zone", 0.5), 0.3), 0.8)),
                        sensX: min(max(value("sensX", 1.0), 0.2), 4),
                        sensY: min(max(value("sensY", 1.0), 0.2), 4),
                        accel: min(max(value("accel", 0.35), 0), 1),
                        smoothing: min(max(value("smoothing", 0.2), 0), 0.9),
                        deadzone: min(max(value("deadzone", 0.18), 0), 0.4),
                        maxOutput: min(max(value("maxOutput", 1.0), 0.4), 1))
    }

    static func set(_ name: String, _ number: Double) { UserDefaults.standard.set(number, forKey: key(name)) }
    static func setEnabled(_ on: Bool) { UserDefaults.standard.set(on, forKey: key("enabled")) }

    static func reset() {
        for name in ["enabled", "zone", "sensX", "sensY", "accel", "smoothing", "deadzone", "maxOutput"] {
            UserDefaults.standard.removeObject(forKey: key(name))
        }
    }
}
