import UIKit
import GameController

/// Settings 2.0: proper sections — Gamepad, Keyboard, Layout, Haptics, Reset
final class SettingsViewController: UIViewController {
    private unowned let app: AppController
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let inputManager = InputManager.shared

    init(app: AppController) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { false }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Настройки", "Settings")
        view.backgroundColor = Theme.background

        setupTableView()
        setupNavigation()
    }

    private func setupTableView() {
        tableView.backgroundColor = Theme.background
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SettingsCell.self, forCellReuseIdentifier: "cell")
        tableView.register(SettingsHeaderView.self, forHeaderFooterViewReuseIdentifier: "header")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func setupNavigation() {
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: tr("Назад", "Back"),
            style: .done,
            target: self,
            action: #selector(backTapped)
        )
    }

    @objc private func backTapped() { app.showConnect(autoConnect: false) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData() // Refresh device connection status
    }
}

// MARK: - Table View Data Source & Delegate

extension SettingsViewController: UITableViewDataSource {
    enum Section: Int, CaseIterable {
        case gamepad = 0
        case keyboard = 1
        case layout = 2
        case haptics = 3
        case language = 4
        case mouse = 5
        case gyro = 6
        case reset = 7

        var title: String {
            switch self {
            case .gamepad: return tr("Геймпад", "Gamepad")
            case .keyboard: return tr("Клавиатура", "Keyboard")
            case .layout: return tr("Раскладка", "Layout")
            case .haptics: return tr("Виброотклик", "Haptics")
            case .language: return tr("Язык", "Language")
            case .mouse: return tr("Мышь", "Mouse")
            case .gyro: return tr("Гиро-руль", "Gyro Steering")
            case .reset: return tr("Сброс", "Reset")
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        Section(rawValue: section)?.title
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let sec = Section(rawValue: section) else { return 0 }
        switch sec {
        case .gamepad: return 3 // Connected gamepad status, Forget, Test
        case .keyboard: return 3 // Connected keyboard status, Key Mapping, Test
        case .layout: return 2 // Edit Layout, Reset Layout
        case .haptics: return 1 // Toggle
        case .language: return AppLanguage.allCases.count // Language options
        case .mouse: return 3 // Status, Mode, Test
        case .gyro: return 5 // Enabled, Sensitivity, Deadzone, Smoothing, Calibrate
        case .reset: return 1 // Reset All
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath) as! SettingsCell
        guard let sec = Section(rawValue: indexPath.section) else { return cell }

        switch sec {
        case .gamepad:
            switch indexPath.row {
            case 0:
                let name = inputManager.connectedGamepad?.vendorName ?? tr("Не подключен", "Not connected")
                cell.configure(title: tr("Подключено", "Connected"), subtitle: name, accessory: .status(inputManager.connectedGamepad != nil))
            case 1:
                cell.configure(title: tr("Забыть геймпад", "Forget Gamepad"), subtitle: tr("Отключить текущий геймпад", "Disconnect current gamepad"), accessory: .disclosure)
            case 2:
                cell.configure(title: tr("Тест геймпада", "Test Gamepad"), subtitle: tr("Проверить кнопки и стики", "Test buttons and sticks"), accessory: .disclosure)
            default: break
            }
        case .keyboard:
            switch indexPath.row {
            case 0:
                let status = inputManager.connectedKeyboard != nil ? tr("Подключена", "Connected") : tr("Не подключена", "Not connected")
                cell.configure(title: tr("Клавиатура", "Keyboard"), subtitle: status, accessory: .status(inputManager.connectedKeyboard != nil))
            case 1:
                cell.configure(title: tr("Настройка клавиш", "Key Mapping"), subtitle: tr("Назначить клавиши под кнопки", "Assign keys to buttons"), accessory: .disclosure)
            case 2:
                cell.configure(title: tr("Тест клавиатуры", "Test Keyboard"), subtitle: tr("Проверить назначения клавиш", "Test key assignments"), accessory: .disclosure)
            default: break
            }
        case .layout:
            switch indexPath.row {
            case 0:
                cell.configure(title: tr("Редактировать раскладку", "Edit Layout"), subtitle: tr("Перетаскивайте, меняйте размер и прозрачность", "Drag, resize, and change opacity"), accessory: .disclosure)
            case 1:
                cell.configure(title: tr("Сбросить раскладку", "Reset Layout"), subtitle: tr("Вернуть расположение и размеры по умолчанию", "Restore default positions and sizes"), accessory: .destructive)
            default: break
            }
        case .haptics:
            let on = (UserDefaults.standard.object(forKey: "tapHaptics") as? Bool) ?? true
            cell.configure(title: tr("Вибро на кнопках", "Button Haptics"), subtitle: on ? tr("Включено", "On") : tr("Выключено", "Off"), accessory: .toggle(on: on) { [weak self] newValue in
                UserDefaults.standard.set(newValue, forKey: "tapHaptics")
                self?.tableView.reloadRows(at: [indexPath], with: .none)
            })
        case .language:
            let lang = AppLanguage.allCases[indexPath.row]
            let isCurrent = (AppLanguage.current == lang)
            cell.configure(title: lang.title, subtitle: isCurrent ? tr("Текущий", "Current") : "", accessory: isCurrent ? .status(true) : .disclosure)
        case .mouse:
            switch indexPath.row {
            case 0:
                let name = inputManager.connectedMouse?.vendorName ?? tr("Не подключена", "Not connected")
                cell.configure(title: tr("Подключена", "Connected"), subtitle: name, accessory: .status(inputManager.connectedMouse != nil))
            case 1:
                let mode = InputManager.MouseMode(rawValue: UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter") ?? .shooter
                cell.configure(title: tr("Режим", "Mode"), subtitle: mode == .shooter ? tr("Шутер (R2/L2 на кнопках мыши)", "Shooter (R2/L2 on mouse buttons)") : tr("Гонки (L2/R2 на клавиатуре)", "Racing (L2/R2 on keyboard)"), accessory: .disclosure)
            case 2:
                cell.configure(title: tr("Тест мыши", "Test Mouse"), subtitle: tr("Проверить движение и кнопки", "Test movement and buttons"), accessory: .disclosure)
            default: break
            }
        case .reset:
            cell.configure(title: tr("Сбросить всё", "Reset All"), subtitle: tr("Раскладка, прозрачность, назначения клавиш", "Layout, opacity, key mappings"), accessory: .destructive)
        case .gyro:
            switch indexPath.row {
            case 0:
                cell.configure(title: tr("Включить гиро-руль", "Enable Gyro Steering"), subtitle: inputManager.isGyroSteeringEnabled ? tr("Включено", "On") : tr("Выключено", "Off"), accessory: .toggle(on: inputManager.isGyroSteeringEnabled) { [weak self] newValue in
                    self?.inputManager.setGyroSteeringEnabled(newValue)
                    self?.tableView.reloadRows(at: [indexPath], with: .none)
                })
            case 1:
                let sens = inputManager.gyroSteeringSensitivity
                cell.configure(title: tr("Чувствительность", "Sensitivity"), subtitle: String(format: "%.1fx", sens), accessory: .slider(value: Float(sens), min: 0.1, max: 3.0) { [weak self] newValue in
                    self?.inputManager.setGyroSteeringSensitivity(Double(newValue))
                    self?.tableView.reloadRows(at: [indexPath], with: .none)
                })
            case 2:
                let dz = inputManager.gyroSteeringDeadzone
                cell.configure(title: tr("Мёртвая зона", "Deadzone"), subtitle: String(format: "%.0f°", dz * 180 / .pi), accessory: .slider(value: Float(dz), min: 0, max: 0.3) { [weak self] newValue in
                    self?.inputManager.setGyroSteeringDeadzone(Double(newValue))
                    self?.tableView.reloadRows(at: [indexPath], with: .none)
                })
            case 3:
                let smooth = inputManager.gyroSteeringSmoothing
                cell.configure(title: tr("Сглаживание", "Smoothing"), subtitle: String(format: "%.0f%%", (1 - smooth) * 100), accessory: .slider(value: Float(smooth), min: 0, max: 0.99) { [weak self] newValue in
                    self?.inputManager.setGyroSteeringSmoothing(Double(newValue))
                    self?.tableView.reloadRows(at: [indexPath], with: .none)
                })
            case 4:
                cell.configure(title: tr("Калибровать ноль", "Calibrate Zero"), subtitle: tr("Текущее положение = прямо", "Current position = straight"), accessory: .disclosure)
            default: break
            }
        }
        return cell
    }
}

extension SettingsViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let sec = Section(rawValue: indexPath.section) else { return }

        switch sec {
        case .gamepad:
            switch indexPath.row {
            case 1: forgetGamepad()
            case 2: openGamepadTest()
            default: break
            }
        case .keyboard:
            switch indexPath.row {
            case 1: openKeyMapping()
            case 2: openKeyboardTest()
            default: break
            }
        case .layout:
            switch indexPath.row {
            case 0: openLayoutEditor()
            case 1: confirmResetLayout()
            default: break
            }
        case .language:
            let lang = AppLanguage.allCases[indexPath.row]
            lang.select()
            tableView.reloadSections(IndexSet(integer: Section.language.rawValue), with: .automatic)
            // Reload all sections to update localized strings
            tableView.reloadData()
            // Also update the navigation title
            title = tr("Настройки", "Settings")
        case .mouse:
            switch indexPath.row {
            case 1: toggleMouseMode()
            case 2: openMouseTest()
            default: break
            }
        case .reset:
            confirmResetAll()
        case .gyro:
            switch indexPath.row {
            case 4: inputManager.calibrateGyroSteeringZero()
            default: break
            }
        default: break
        }
    }

    // MARK: - Actions

    private func forgetGamepad() {
        guard inputManager.connectedGamepad != nil else { return }
        let alert = UIAlertController(
            title: tr("Забыть геймпад?", "Forget Gamepad?"),
            message: tr("Геймпад будет отключён. Переподключите его через системные настройки Bluetooth.", "The gamepad will be disconnected. Reconnect via system Bluetooth settings."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Забыть", "Forget"), style: .destructive) { [weak self] _ in
            self?.inputManager.forgetGamepad()
            self?.tableView.reloadSections(IndexSet(integer: Section.gamepad.rawValue), with: .automatic)
        })
        present(alert, animated: true)
    }

    private func openGamepadTest() {
        let vc = GamepadTestViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func openKeyMapping() {
        let vc = KeyMappingViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func openKeyboardTest() {
        let vc = KeyboardTestViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func toggleMouseMode() {
        let current = InputManager.MouseMode(rawValue: UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter") ?? .shooter
        let newMode: InputManager.MouseMode = current == .shooter ? .racing : .shooter
        newMode.select()
        tableView.reloadSections(IndexSet(integer: Section.mouse.rawValue), with: .automatic)
        showToast(newMode == .shooter ? tr("Режим: Шутер", "Mode: Shooter") : tr("Режим: Гонки", "Mode: Racing"))
    }

    private func openMouseTest() {
        let vc = MouseTestViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func openLayoutEditor() {
        let vc = LayoutEditorViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func confirmResetLayout() {
        let alert = UIAlertController(title: nil,
                                      message: tr("Вернуть расположение и размеры кнопок по умолчанию?",
                                                  "Restore the default button layout and sizes?"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сбросить", "Reset"), style: .destructive) { [weak self] _ in
            LayoutStore.save(LayoutStore.defaults())
            self?.showToast(tr("Раскладка сброшена", "Layout reset"))
        })
        present(alert, animated: true)
    }

    private func confirmResetAll() {
        let alert = UIAlertController(title: tr("Сбросить все настройки?", "Reset All Settings?"),
                                      message: tr("Это вернёт раскладку, прозрачность кнопок и назначения клавиш к стандартным.",
                                                  "This will reset layout, button opacity, and key mappings to defaults."),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сбросить всё", "Reset All"), style: .destructive) { [weak self] _ in
            LayoutStore.save(LayoutStore.defaults())
            InputManager.shared.setupDefaultKeyMapping()
            UserDefaults.standard.set(true, forKey: "tapHaptics")
            self?.tableView.reloadData()
            self?.showToast(tr("Все настройки сброшены", "All settings reset"))
        })
        present(alert, animated: true)
    }

    private func showToast(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = UIColor(white: 0, alpha: 0.8)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.alpha = 0
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -40),
            label.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
            label.heightAnchor.constraint(equalToConstant: 40),
        ])
        UIView.animate(withDuration: 0.2, animations: { label.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.2, delay: 1.5, options: [], animations: { label.alpha = 0 }) { _ in
                label.removeFromSuperview()
            }
        }
    }
}

// MARK: - Cells

private final class SettingsCell: UITableViewCell {
    enum Accessory {
        case disclosure
        case destructive
        case status(Bool)
        case toggle(on: Bool, action: (Bool) -> Void)
        case slider(value: Float, min: Float, max: Float, action: (Float) -> Void)
    }

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let statusView = UIView()
    private var toggleAction: ((Bool) -> Void)?
    private var toggle: UISwitch?
    private var sliderAction: ((Float) -> Void)?
    private var slider: UISlider?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = UIColor(white: 1, alpha: 0.05)
        selectionStyle = .default

        titleLabel.font = .systemFont(ofSize: 17, weight: .medium)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        subtitleLabel.font = .systemFont(ofSize: 14, weight: .regular)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.6)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(subtitleLabel)

        statusView.layer.cornerRadius = 6
        statusView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statusView)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -50),

            subtitleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -50),
            subtitleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),

            statusView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            statusView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            statusView.widthAnchor.constraint(equalToConstant: 12),
            statusView.heightAnchor.constraint(equalToConstant: 12),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        toggle?.removeFromSuperview()
        toggle = nil
        toggleAction = nil
        slider?.removeFromSuperview()
        slider = nil
        sliderAction = nil
        accessoryView = nil
        statusView.isHidden = true
    }

    func configure(title: String, subtitle: String, accessory: Accessory) {
        titleLabel.text = title
        subtitleLabel.text = subtitle

        switch accessory {
        case .disclosure:
            accessoryType = .disclosureIndicator
            statusView.isHidden = true
        case .destructive:
            titleLabel.textColor = UIColor(red: 1, green: 0.5, blue: 0.5, alpha: 1)
            accessoryType = .none
            statusView.isHidden = true
        case .status(let connected):
            accessoryType = .none
            statusView.isHidden = false
            statusView.backgroundColor = connected ? UIColor.systemGreen : UIColor(white: 1, alpha: 0.3)
        case .toggle(let on, let action):
            accessoryType = .none
            statusView.isHidden = true
            let sw = UISwitch()
            sw.isOn = on
            sw.onTintColor = Theme.accent
            sw.addTarget(self, action: #selector(toggleChanged), for: .valueChanged)
            toggleAction = action
            toggle = sw
            accessoryView = sw
        case .slider(let value, let min, let max, let action):
            accessoryType = .none
            statusView.isHidden = true
            let sl = UISlider()
            sl.minimumValue = min
            sl.maximumValue = max
            sl.value = value
            sl.minimumTrackTintColor = Theme.accent
            sl.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
            sliderAction = action
            slider = sl
            accessoryView = sl
            sl.widthAnchor.constraint(equalToConstant: 160).isActive = true
        }
    }

    @objc private func toggleChanged(_ sender: UISwitch) { toggleAction?(sender.isOn) }
    @objc private func sliderChanged(_ sender: UISlider) { sliderAction?(sender.value) }
}

private final class SettingsHeaderView: UITableViewHeaderFooterView {
    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        textLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        textLabel?.textColor = UIColor(white: 1, alpha: 0.5)
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Gamepad Test

private final class GamepadTestViewController: UIViewController {
    private let label = UILabel()
    private let inputManager = InputManager.shared
    private var timer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Тест геймпада", "Gamepad Test")
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: tr("Готово", "Done"),
            style: .done,
            target: self,
            action: #selector(doneTapped)
        )

        label.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        label.textColor = UIColor(white: 1, alpha: 0.9)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
        ])

        timer = Timer.scheduledTimer(withTimeInterval: 1/60, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        updateDisplay()
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
    }

    private func updateDisplay() {
        guard let gc = inputManager.connectedGamepad else {
            label.text = tr("Геймпад не подключен", "No gamepad connected")
            return
        }
        var lines = ["\(gc.vendorName ?? "Unknown")", ""]
        if let ext = gc.extendedGamepad {
            lines += [
                "L: (\(ext.leftThumbstick.xAxis.value.rounded(to: 2)), \(ext.leftThumbstick.yAxis.value.rounded(to: 2)))",
                "R: (\(ext.rightThumbstick.xAxis.value.rounded(to: 2)), \(ext.rightThumbstick.yAxis.value.rounded(to: 2)))",
                "D-pad: \(ext.dpad.up.isPressed ? "↑" : "")\(ext.dpad.down.isPressed ? "↓" : "")\(ext.dpad.left.isPressed ? "←" : "")\(ext.dpad.right.isPressed ? "→" : "")",
                "A:\(ext.buttonA.isPressed ? "●" : "○") B:\(ext.buttonB.isPressed ? "●" : "○") X:\(ext.buttonX.isPressed ? "●" : "○") Y:\(ext.buttonY.isPressed ? "●" : "○")",
                "L1:\(ext.leftShoulder.isPressed ? "●" : "○") R1:\(ext.rightShoulder.isPressed ? "●" : "○")",
                "L2:\(ext.leftTrigger.value.rounded(to: 2)) R2:\(ext.rightTrigger.value.rounded(to: 2))",
                "L3:\(ext.leftThumbstickButton?.isPressed ?? false ? "●" : "○") R3:\(ext.rightThumbstickButton?.isPressed ?? false ? "●" : "○")",
                "Menu:\(ext.buttonMenu.isPressed ? "●" : "○") Home:\(ext.buttonHome?.isPressed ?? false ? "●" : "○")"
            ]
        } else if let micro = gc.microGamepad {
            lines += [
                "DPad: (\(micro.dpad.xAxis.value.rounded(to: 2)), \(micro.dpad.yAxis.value.rounded(to: 2)))",
                "A:\(micro.buttonA.isPressed ? "●" : "○") X:\(micro.buttonX.isPressed ? "●" : "○")"
            ]
        }
        label.text = lines.joined(separator: "\n")
    }
}

private extension Float {
    func rounded(to places: Int) -> Float {
        let divisor = pow(10.0, Float(places))
        return (self * divisor).rounded() / divisor
    }
}

// MARK: - Keyboard Test

private final class KeyboardTestViewController: UIViewController {
    private let label = UILabel()
    private let textView = UITextView()
    private let inputManager = InputManager.shared

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Тест клавиатуры", "Keyboard Test")
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: tr("Готово", "Done"),
            style: .done,
            target: self,
            action: #selector(doneTapped)
        )

        let info = UILabel()
        info.text = tr("Нажимайте клавиши — появятся их коды и действия", "Press keys to see codes and actions")
        info.font = .systemFont(ofSize: 14, weight: .medium)
        info.textColor = UIColor(white: 1, alpha: 0.7)
        info.textAlignment = .center
        info.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(info)

        textView.backgroundColor = UIColor(white: 0, alpha: 0.5)
        textView.textColor = .white
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.isEditable = false
        textView.layer.cornerRadius = 10
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)

        NSLayoutConstraint.activate([
            info.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            info.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            info.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            textView.topAnchor.constraint(equalTo: info.bottomAnchor, constant: 12),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
        ])

        // Listen for keys
        // Handler signature: (GCKeyboardInput, GCKey, GCKeyCode, Bool)
        // GCKeyCode is the USB HID usage code type
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
            guard pressed, let self = self else { return }
            let code = self.keyCodeString(keyCode)
            let action = InputManager.shared.getKeyMapping()[code]?.title ?? tr("— не назначено —", "— unassigned —")
            let line = "\(code) → \(action)"
            DispatchQueue.main.async {
                self.textView.text = line + "\n" + self.textView.text
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = nil
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    private func keyCodeString(_ keyCode: GCKeyCode) -> String {
        let code = keyCode.rawValue
        switch code {
        case 0x04: return "KeyA"; case 0x05: return "KeyB"; case 0x06: return "KeyC";
        case 0x07: return "KeyD"; case 0x08: return "KeyE"; case 0x09: return "KeyF";
        case 0x0A: return "KeyG"; case 0x0B: return "KeyH"; case 0x0C: return "KeyI";
        case 0x0D: return "KeyJ"; case 0x0E: return "KeyK"; case 0x0F: return "KeyL";
        case 0x10: return "KeyM"; case 0x11: return "KeyN"; case 0x12: return "KeyO";
        case 0x13: return "KeyP"; case 0x14: return "KeyQ"; case 0x15: return "KeyR";
        case 0x16: return "KeyS"; case 0x17: return "KeyT"; case 0x18: return "KeyU";
        case 0x19: return "KeyV"; case 0x1A: return "KeyW"; case 0x1B: return "KeyX";
        case 0x1C: return "KeyY"; case 0x1D: return "KeyZ";
        case 0x1E: return "Digit1"; case 0x1F: return "Digit2"; case 0x20: return "Digit3";
        case 0x21: return "Digit4"; case 0x22: return "Digit5"; case 0x23: return "Digit6";
        case 0x24: return "Digit6"; case 0x25: return "Digit7"; case 0x26: return "Digit8";
        case 0x27: return "Digit9"; case 0x28: return "Enter";
        case 0x2A: return "Backspace"; case 0x2B: return "Tab"; case 0x2C: return "Space";
        case 0x2D: return "Minus"; case 0x2E: return "Equal"; case 0x2F: return "BracketLeft";
        case 0x30: return "BracketRight"; case 0x31: return "Backslash";
        case 0x33: return "Semicolon"; case 0x34: return "Quote"; case 0x35: return "Backquote";
        case 0x36: return "Comma"; case 0x37: return "Period"; case 0x38: return "Slash";
        case 0x39: return "CapsLock";
        case 0x3A: return "F1"; case 0x3B: return "F2"; case 0x3C: return "F3";
        case 0x3D: return "F4"; case 0x3E: return "F5"; case 0x3F: return "F6";
        case 0x40: return "F7"; case 0x41: return "F8"; case 0x42: return "F9";
        case 0x43: return "F10"; case 0x44: return "F11"; case 0x45: return "F12";
        case 0xE0: return "ControlLeft"; case 0xE1: return "ShiftLeft";
        case 0xE2: return "AltLeft"; case 0xE3: return "MetaLeft";
        case 0xE4: return "ControlRight"; case 0xE5: return "ShiftRight";
        case 0xE6: return "AltRight"; case 0xE7: return "MetaRight";
        case 0x50: return "ArrowLeft"; case 0x51: return "ArrowRight";
        case 0x52: return "ArrowDown"; case 0x53: return "ArrowUp";
        case 0x29: return "Escape";
        default: return "Key_\(code)"
        }
    }
}

// MARK: - Layout Editor (full-screen, like old Settings but with nav bar)

private final class LayoutEditorViewController: UIViewController {
    private let pad = ControllerView()
    private let editBar = UIView()
    private let nameLabel = UILabel()
    private let slider = UISlider()
    private let opacitySlider = UISlider()
    private var barTop: NSLayoutConstraint!
    private var barBottom: NSLayoutConstraint!
    private var removeButton: UIButton?
    private var addControl: UIButton?

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Редактор раскладки", "Layout Editor")
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: tr("Закрыть", "Close"),
            style: .done,
            target: self,
            action: #selector(closeTapped)
        )

        pad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pad)
        NSLayoutConstraint.activate([
            pad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pad.topAnchor.constraint(equalTo: view.topAnchor),
            pad.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        buildEditBar()

        pad.onSelection = { [weak self] kind in self?.selectionChanged(kind) }
        pad.onLayoutChange = { LayoutStore.save($0) }

        setEditing(true)
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func buildEditBar() {
        editBar.backgroundColor = UIColor(white: 0, alpha: 0.78)
        editBar.layer.cornerRadius = 12
        editBar.isHidden = true
        editBar.translatesAutoresizingMaskIntoConstraints = false

        func small(_ title: String, _ action: Selector) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.setTitleColor(.white, for: .normal)
            b.setTitleColor(UIColor(white: 1, alpha: 0.3), for: .disabled)
            b.backgroundColor = UIColor(white: 1, alpha: 0.14)
            b.layer.cornerRadius = 8
            b.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            b.addTarget(self, action: action, for: .touchUpInside)
            return b
        }

        let done = small(tr("Готово", "Done"), #selector(doneTapped))
        done.backgroundColor = Theme.accent
        let add = small(tr("Добавить", "Add"), #selector(addTapped))
        let reset = small(tr("Сброс", "Reset"), #selector(resetTapped))
        let flip = small("⇅", #selector(flipTapped))
        let remove = small(tr("Убрать", "Remove"), #selector(removeTapped))
        remove.setTitleColor(UIColor(red: 1, green: 0.5, blue: 0.5, alpha: 1), for: .normal)
        remove.setTitleColor(UIColor(white: 1, alpha: 0.3), for: .disabled)
        removeButton = remove
        addControl = add

        nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = UIColor(white: 1, alpha: 0.85)
        nameLabel.text = tr("Выберите кнопку", "Pick a control")
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)

        slider.minimumValue = 0.4
        slider.maximumValue = 2.6
        slider.value = 1
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderDone), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true

        let opacityLabel = UILabel()
        opacityLabel.font = .systemFont(ofSize: 13, weight: .medium)
        opacityLabel.textColor = UIColor(white: 1, alpha: 0.85)
        opacityLabel.text = tr("Прозрачность", "Opacity")
        opacityLabel.setContentHuggingPriority(.required, for: .horizontal)

        opacitySlider.minimumValue = 0
        opacitySlider.maximumValue = 1
        opacitySlider.value = Float(pad.selectedOpacity ?? 1)
        opacitySlider.addTarget(self, action: #selector(opacityChanged), for: .valueChanged)
        opacitySlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true

        let row = UIStackView(arrangedSubviews: [done, add, reset, flip, nameLabel, slider, opacityLabel, opacitySlider, remove])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        editBar.addSubview(row)
        view.addSubview(editBar)

        let guide = view.safeAreaLayoutGuide
        barTop = editBar.topAnchor.constraint(equalTo: guide.topAnchor, constant: 6)
        barBottom = editBar.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -6)
        let width = editBar.widthAnchor.constraint(equalToConstant: 700)
        width.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            editBar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            editBar.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 8),
            editBar.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -8),
            width,
            barBottom,
            row.leadingAnchor.constraint(equalTo: editBar.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: editBar.trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: editBar.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: editBar.bottomAnchor, constant: -8),
        ])
        selectionChanged(nil)
    }

    private func setEditing(_ on: Bool) {
        pad.isEditing = on
        editBar.isHidden = !on
        if on { view.bringSubviewToFront(editBar) }
        updateAddEnabled()
    }

    private func selectionChanged(_ kind: Kind?) {
        if let kind = kind {
            nameLabel.text = kind.title
            slider.isEnabled = true
            slider.value = Float(pad.selectedScale ?? 1)
            opacitySlider.isEnabled = true
            opacitySlider.value = Float(pad.selectedOpacity ?? 1)
            removeButton?.isEnabled = true
        } else {
            nameLabel.text = tr("Выберите кнопку", "Pick a control")
            slider.isEnabled = false
            opacitySlider.isEnabled = false
            opacitySlider.value = 1
            removeButton?.isEnabled = false
        }
        updateAddEnabled()
    }

    private func updateAddEnabled() { addControl?.isEnabled = !pad.hiddenKinds.isEmpty }

    @objc private func doneTapped() { dismiss(animated: true) }

    @objc private func flipTapped() {
        let toTop = barBottom.isActive
        barBottom.isActive = !toTop
        barTop.isActive = toTop
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    @objc private func sliderChanged() { pad.setSelectedScale(CGFloat(slider.value)) }
    @objc private func sliderDone() { pad.commitLayout() }

    @objc private func opacityChanged() { pad.setSelectedOpacity(CGFloat(opacitySlider.value)) }

    @objc private func removeTapped() { pad.hideSelected(); updateAddEnabled() }

    @objc private func addTapped() {
        let hidden = pad.hiddenKinds
        guard !hidden.isEmpty else { return }
        let sheet = UIAlertController(title: tr("Вернуть кнопку", "Bring a control back"), message: nil, preferredStyle: .actionSheet)
        for kind in hidden {
            sheet.addAction(UIAlertAction(title: kind.title, style: .default) { [weak self] _ in
                self?.pad.restore(kind)
                self?.updateAddEnabled()
            })
        }
        sheet.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = addControl ?? editBar
            pop.sourceRect = (addControl ?? editBar).bounds
        }
        present(sheet, animated: true)
    }

    @objc private func resetTapped() {
        let alert = UIAlertController(title: nil,
                                      message: tr("Вернуть расположение и размеры кнопок по умолчанию?",
                                                  "Restore the default button layout and sizes?"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сбросить", "Reset"), style: .destructive) { [weak self] _ in
            self?.pad.resetLayout()
            self?.updateAddEnabled()
        })
        present(alert, animated: true)
    }
}

// MARK: - Mouse Test

private final class MouseTestViewController: UIViewController {
    private let label = UILabel()
    private let inputManager = InputManager.shared

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Тест мыши", "Mouse Test")
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: tr("Готово", "Done"),
            style: .done,
            target: self,
            action: #selector(doneTapped)
        )

        label.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        label.textColor = UIColor(white: 1, alpha: 0.9)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
        ])

        Timer.scheduledTimer(withTimeInterval: 1/60, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        updateDisplay()
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    private func updateDisplay() {
        guard let mouse = inputManager.connectedMouse else {
            label.text = tr("Мышь не подключена", "No mouse connected")
            return
        }
        var lines = ["\(mouse.vendorName ?? "Unknown")", ""]
        let mode = InputManager.MouseMode(rawValue: UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter") ?? .shooter
        lines += [
            "Режим: \(mode == .shooter ? "Shooter" : "Racing")",
            "",
            "Правый стик (RX,RY): \(inputManager.mouseInput.rx), \(inputManager.mouseInput.ry)",
            "L2: \(inputManager.mouseInput.l2)  R2: \(inputManager.mouseInput.r2)",
            "Кнопки: \(String(inputManager.mouseInput.buttons, radix: 16))",
        ]
        if let mi = mouse.mouseInput {
            lines += [
                "",
                "L: \(mi.leftButton.isPressed ? "●" : "○")",
                "R: \(mi.rightButton?.isPressed == true ? "●" : "○")",
                "M: \(mi.middleButton?.isPressed == true ? "●" : "○")",
            ]
        }
        label.text = lines.joined(separator: "\n")
    }
}