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

enum Theme {
    static let background = UIColor(red: 2 / 255, green: 11 / 255, blue: 31 / 255, alpha: 1)
    static let accent = UIColor(red: 0.12, green: 0.4, blue: 0.95, alpha: 1)
    static let warning = UIColor(red: 1, green: 0.78, blue: 0.4, alpha: 1)

    static func style(_ button: UIButton, filled: Bool) {
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        button.layer.cornerRadius = 12
        button.setTitleColor(.white, for: .normal)
        button.setTitleColor(UIColor(white: 1, alpha: 0.35), for: .disabled)
        button.backgroundColor = filled ? accent : UIColor(white: 1, alpha: 0.1)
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
    var opacity: CGFloat = 1  // Per-button opacity (0...1), added v2 — default 1 for backward compat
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
            NotificationCenter.default.post(name: NSNotification.Name("LayoutDidChange"), object: nil)
        }
    }
}
