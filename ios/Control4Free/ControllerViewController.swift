import UIKit
import GameController

final class ControllerViewController: UIViewController {
    private unowned let app: AppController
    private var client: PS4Client { app.client }
    private let pad = ControllerView()
    private let menuButton = UIButton(type: .system)
    private let haptics = Haptics()
    private var rumbleWatchdog: Timer?
    private var rtt: Int?
    private var previousButtons = 0

    // Input manager for gamepad/keyboard
    private let inputManager = InputManager.shared

    // Edit mode
    private let editBar = UIView()
    private let nameLabel = UILabel()
    // Gyro quick panel
    private let gyroPanel = UIView()
    private let gyroModeControl = UISegmentedControl(items: [tr("Выкл", "Off"), tr("Левый стик", "Left Stick"), tr("Правый стик", "Right Stick")])
    private let gyroSensSlider = UISlider()
    private let gyroDeadSlider = UISlider()
    private let gyroSmoothSlider = UISlider()
    private let gyroSensValue = UILabel()
    private let gyroDeadValue = UILabel()
    private let gyroSmoothValue = UILabel()
    private let toastLabel = UILabel()
    private lazy var shapePanel = ShapePanel(pad: pad)
    // Touch camera quick panel
    private struct CamSpec {
        let key: String
        let title: String
        let min: Float
        let max: Float
        let step: Float
        let format: (Double) -> String
    }
    private let cameraPanel = UIView()
    private let cameraSwitch = UISwitch()
    private var camSpecs: [CamSpec] = []
    private var camSliders: [UISlider] = []
    private var camLabels: [UILabel] = []
    // Layout templates quick panel
    private let layoutPanel = UIView()
    private var layoutButtons: [UIButton] = []

    private var barTop: NSLayoutConstraint!
    private var barBottom: NSLayoutConstraint!

    private var tapHaptics: Bool {
        get { (UserDefaults.standard.object(forKey: "tapHaptics") as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "tapHaptics") }
    }

    init(app: AppController) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    // MARK: - Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        pad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pad)
        NSLayoutConstraint.activate([
            pad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pad.topAnchor.constraint(equalTo: view.topAnchor),
            pad.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        menuButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        menuButton.setTitleColor(Theme.ink(0.75), for: .normal)
        menuButton.backgroundColor = Theme.shade(0.35)
        menuButton.layer.cornerRadius = 11
        menuButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 10, bottom: 3, right: 10)
        menuButton.translatesAutoresizingMaskIntoConstraints = false
        menuButton.addTarget(self, action: #selector(menuTapped), for: .touchUpInside)
        view.addSubview(menuButton)
        NSLayoutConstraint.activate([
            menuButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            menuButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
        ])

        buildEditBar()
        buildGyroPanel()
        buildLayoutPanel()
        buildCameraPanel()
        buildToast()

        // Touch input goes to InputManager for merging
        pad.onState = { [weak self] state in
            guard let self = self else { return }
            if self.tapHaptics && (state.buttons & ~self.previousButtons) != 0 { self.haptics.tick() }

            // Check if gyro toggle button was pressed
            let gyroToggleBit = Kind.gyroToggle.bit
            let wasPressed = (self.previousButtons & gyroToggleBit) != 0
            let isPressed = (state.buttons & gyroToggleBit) != 0
            if !wasPressed && isPressed {
                self.inputManager.toggleGyroSteering()
            }

            self.previousButtons = state.buttons
            self.inputManager.updateTouchInput(state)
        }
        pad.onLayoutChange = { LayoutStore.save($0) }
        pad.onCamera = { rx, ry in InputManager.shared.setCameraSwipe(rx: rx, ry: ry) }
        pad.onSelection = { [weak self] kind in self?.selectionChanged(kind) }
        installHandlers()

        // Listen for layout changes from Settings/LayoutEditor
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(layoutDidChange),
            name: NSNotification.Name("LayoutDidChange"),
            object: nil
        )

        updateStatus()
    }

    /// (Re)attaches every callback this screen needs. Called on load and again when the game comes back
    /// from the in-game Settings, because switching screens clears the client's handlers.
    private func installHandlers() {
        pad.latchedKinds = inputManager.isGyroSteeringEnabled ? [.gyroToggle] : []
        inputManager.onGyroSteeringChange = { [weak self] on in
            self?.pad.latchedKinds = on ? [.gyroToggle] : []
            self?.syncGyroPanel()
        }

        // Merged input (touch + gamepad + keyboard) goes to PS4
        inputManager.onMergedInput = { [weak self] state in
            self?.client.setInput(state)
        }

        // Device connection callbacks
        inputManager.onGamepadStateChange = { [weak self] _ in self?.updateStatus() }
        inputManager.onKeyboardStateChange = { [weak self] _ in self?.updateStatus() }

        client.onStatus = { [weak self] _ in self?.updateStatus() }
        client.onState = { [weak self] _ in self?.updateStatus() }
        client.onRTT = { [weak self] value in self?.rtt = value; self?.updateStatus() }
        client.onRumble = { [weak self] padIndex, large, small in self?.rumble(pad: padIndex, large: large, small: small) }
        client.onPadLost = { [weak self] in self?.padLost() }
        client.onNotice = { [weak self] text in self?.showAlert(text) }
    }

    /// Called by AppController right before the in-game Settings take the screen. The connection is NOT touched:
    /// only the fingers are lifted (the PS4 gets a neutral state) and temporary panels are closed.
    func gameWillSuspend() {
        pad.cancelAllTouches()
        InputManager.shared.setCameraSwipe(rx: 128, ry: 128)
        rumbleWatchdog?.invalidate()
        haptics.stop()
        gyroPanel.isHidden = true
        layoutPanel.isHidden = true
        cameraPanel.isHidden = true
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Called by AppController when the game screen is back after the in-game Settings.
    func gameDidResume() {
        installHandlers()
        pad.reloadLayout()
        syncGyroPanel()
        syncCameraPanel()
        updateStatus()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    @objc private func settingsTapped() {
        app.openSettingsFromGame()
    }

    @objc private func layoutDidChange() {
        pad.reloadLayout()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        InputManager.shared.setCameraSwipe(rx: 128, ry: 128)
        UIApplication.shared.isIdleTimerDisabled = false
        rumbleWatchdog?.invalidate()
        haptics.stop()
    }

    // MARK: - Status and rumble

    private func updateLightbar() {
        let wanted = client.wantedPad
        let info = client.pads.first(where: { $0.pad == wanted })
        var rgb = info?.light ?? info?.color ?? []
        if rgb.isEmpty, let wanted = wanted { rgb = LightbarView.slotColor(wanted) }

        switch client.state {
        case .connected:
            switch info?.state {
            case "ready", "paused": pad.lightbar.show(.on, rgb: rgb)
            case "error", nil: pad.lightbar.show(.off, rgb: [])
            default: pad.lightbar.show(.waiting, rgb: rgb)
            }
        case .connecting, .reconnecting:
            pad.lightbar.show(.waiting, rgb: rgb.isEmpty ? [255, 255, 255] : rgb)
        default:
            pad.lightbar.show(.off, rgb: [])
        }
    }

    private func updateStatus() {
        updateLightbar()
        var text: String
        switch client.state {
        case .connected:
            if let wanted = client.wantedPad, let info = client.pads.first(where: { $0.pad == wanted }) {
                switch info.state {
                case "select": text = tr("Выберите пользователя на PS4", "Choose a user on the PS4")
                case "ready": text = info.user.isEmpty ? info.name : info.user
                case "paused": text = tr("Пауза", "Paused")
                case "error": text = tr("Ошибка PS4", "PS4 error")
                default: text = info.name
                }
            } else {
                text = "…"
            }
            if let rtt = rtt { text += " · \(rtt) " + tr("мс", "ms") }
        case .reconnecting, .connecting:
            text = tr("Переподключение…", "Reconnecting…")
        default:
            text = tr("Нет связи", "Offline")
        }

        // Device indicators
        var indicators = ""
        if inputManager.connectedGamepad != nil { indicators += " 🎮" }
        if inputManager.connectedKeyboard != nil { indicators += " ⌨" }
        if !indicators.isEmpty { text += indicators }

        menuButton.setTitle("● " + text + "   ⋯", for: .normal)
    }

    private func rumble(pad index: Int, large: Int, small: Int) {
        guard index == client.wantedPad else { return }
        // The vibration switch turns off the game's rumble too, not only the button ticks.
        guard tapHaptics else {
            rumbleWatchdog?.invalidate()
            haptics.stop()
            return
        }
        haptics.rumble(large: large, small: small)
        rumbleWatchdog?.invalidate()
        if large > 0 || small > 0 {
            // The PS4 repeats rumble every 200 ms; if it stops arriving, stop buzzing (docs/protocol.md).
            rumbleWatchdog = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: false) { [weak self] _ in
                self?.haptics.stop()
            }
        }
    }

    private func padLost() {
        haptics.stop()
        let alert = UIAlertController(title: nil,
                                      message: tr("PS4 освободила контроллер (пользователь вышел). Выберите его заново.",
                                                  "The PS4 released the controller (the user signed out). Choose it again."),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.app.showPads() })
        present(alert, animated: true)
    }

    private func showAlert(_ text: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    // MARK: - Menu

    @objc private func menuTapped() {
        let alert = UIAlertController(title: "Control4Free", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Редактировать кнопки", "Edit buttons"), style: .default) { [weak self] _ in
            self?.setEditing(true)
        })
        alert.addAction(UIAlertAction(title: tr("Раскладки…", "Layouts…"), style: .default) { [weak self] _ in
            self?.showLayoutPanel()
        })
        alert.addAction(UIAlertAction(title: tr("Сенсорная камера…", "Touch camera…"), style: .default) { [weak self] _ in
            self?.showCameraPanel()
        })
        alert.addAction(UIAlertAction(title: tr("Гироскоп…", "Gyroscope…"), style: .default) { [weak self] _ in
            self?.showGyroPanel()
        })
        alert.addAction(UIAlertAction(title: tr("Калибровать гироскоп", "Calibrate gyroscope"), style: .default) { [weak self] _ in
            self?.calibrateGyro()
        })
        let hapticsTitle = tapHaptics ? tr("Вибрация: вкл", "Vibration: on")
                                      : tr("Вибрация: выкл", "Vibration: off")
        alert.addAction(UIAlertAction(title: hapticsTitle, style: .default) { [weak self] _ in
            self?.tapHaptics.toggle()
            if self?.tapHaptics == false { self?.haptics.stop() }
        })
        alert.addAction(UIAlertAction(title: tr("Назначение клавиш", "Assigned keys"), style: .default) { [weak self] _ in
            self?.keymapTapped()
        })
        alert.addAction(UIAlertAction(title: tr("Настройки", "Settings"), style: .default) { [weak self] _ in
            self?.settingsTapped()
        })
        alert.addAction(UIAlertAction(title: tr("Сменить контроллер", "Change controller"), style: .default) { [weak self] _ in
            guard let self = self else { return }
            if let p = self.client.wantedPad { self.client.leave(p) }
            self.app.showPads()
        })
        alert.addAction(UIAlertAction(title: tr("Отключиться", "Disconnect"), style: .destructive) { [weak self] _ in
            self?.app.showConnect(autoConnect: false)
        })
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - Layout templates quick panel

    private func buildLayoutPanel() {
        layoutPanel.backgroundColor = Theme.shade(0.78)
        layoutPanel.layer.cornerRadius = 12
        layoutPanel.isHidden = true
        layoutPanel.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = tr("Раскладки", "Layouts")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = Theme.textPrimary

        let hint = UILabel()
        hint.text = tr("Нажмите, чтобы выбрать · удерживайте, чтобы переименовать", "Tap to switch · hold to rename")
        hint.font = .systemFont(ofSize: 11, weight: .medium)
        hint.textColor = Theme.ink(0.6)
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let done = UIButton(type: .system)
        done.setTitle(tr("Готово", "Done"), for: .normal)
        done.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        done.setTitleColor(Theme.onAccent, for: .normal)
        done.backgroundColor = Theme.accent
        done.layer.cornerRadius = 8
        done.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        done.setContentHuggingPriority(.required, for: .horizontal)
        done.addTarget(self, action: #selector(closeLayoutPanel), for: .touchUpInside)

        let spacer = UIView()
        let top = UIStackView(arrangedSubviews: [title, hint, spacer, done])
        top.axis = .horizontal
        top.spacing = 10
        top.alignment = .center

        layoutButtons = []
        var rows: [UIStackView] = []
        for r in 0..<2 {
            var buttons: [UIButton] = []
            for c in 0..<3 {
                let index = r * 3 + c
                let b = UIButton(type: .system)
                b.tag = index
                b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
                b.titleLabel?.numberOfLines = 2
                b.titleLabel?.textAlignment = .center
                b.setTitleColor(Theme.textPrimary, for: .normal)
                b.layer.cornerRadius = 10
                b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
                b.addTarget(self, action: #selector(layoutPicked(_:)), for: .touchUpInside)
                b.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(layoutLongPressed(_:))))
                layoutButtons.append(b)
                buttons.append(b)
            }
            let row = UIStackView(arrangedSubviews: buttons)
            row.axis = .horizontal
            row.spacing = 8
            row.distribution = .fillEqually
            rows.append(row)
        }

        let column = UIStackView(arrangedSubviews: [top] + rows)
        column.axis = .vertical
        column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false
        layoutPanel.addSubview(column)
        view.addSubview(layoutPanel)

        let guide = view.safeAreaLayoutGuide
        let width = layoutPanel.widthAnchor.constraint(equalToConstant: 640)
        width.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            layoutPanel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            layoutPanel.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -6),
            layoutPanel.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 8),
            layoutPanel.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -8),
            width,
            column.leadingAnchor.constraint(equalTo: layoutPanel.leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: layoutPanel.trailingAnchor, constant: -12),
            column.topAnchor.constraint(equalTo: layoutPanel.topAnchor, constant: 10),
            column.bottomAnchor.constraint(equalTo: layoutPanel.bottomAnchor, constant: -10),
        ])
        syncLayoutPanel()
    }

    /// Names and the highlight of the active template.
    private func syncLayoutPanel() {
        for b in layoutButtons {
            let active = b.tag == LayoutTemplates.activeIndex
            b.setTitle("\(b.tag + 1) · \(LayoutTemplates.name(b.tag))", for: .normal)
            b.backgroundColor = active ? Theme.accent : Theme.ink(0.14)
            b.setTitleColor(active ? Theme.onAccent : Theme.textPrimary, for: .normal)
        }
    }

    private func showLayoutPanel() {
        syncLayoutPanel()
        gyroPanel.isHidden = true
        cameraPanel.isHidden = true
        layoutPanel.isHidden = false
        view.bringSubviewToFront(layoutPanel)
    }

    @objc private func closeLayoutPanel() { layoutPanel.isHidden = true }

    @objc private func layoutPicked(_ sender: UIButton) {
        LayoutTemplates.select(sender.tag)   // the gamepad reloads through LayoutDidChange
        syncLayoutPanel()
        showToast(tr("Раскладка: ", "Layout: ") + LayoutTemplates.name(sender.tag))
    }

    @objc private func layoutLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let button = gesture.view as? UIButton else { return }
        let index = button.tag
        let alert = UIAlertController(title: tr("Название раскладки", "Layout name"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = LayoutTemplates.name(index)
            field.clearButtonMode = .whileEditing
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сохранить", "Save"), style: .default) { [weak self, weak alert] _ in
            LayoutTemplates.setName(alert?.textFields?.first?.text ?? "", at: index)
            self?.syncLayoutPanel()
        })
        present(alert, animated: true)
    }

    // MARK: - Touch camera quick panel

    private func buildCameraPanel() {
        cameraPanel.backgroundColor = Theme.shade(0.78)
        cameraPanel.layer.cornerRadius = 12
        cameraPanel.isHidden = true
        cameraPanel.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = tr("Сенсорная камера", "Touch camera")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = Theme.textPrimary
        title.setContentHuggingPriority(.required, for: .horizontal)

        let hint = UILabel()
        hint.text = tr("Ведите пальцем справа: скорость пальца = скорость камеры", "Swipe on the right: finger speed = camera speed")
        hint.font = .systemFont(ofSize: 11, weight: .medium)
        hint.textColor = Theme.ink(0.6)
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        cameraSwitch.onTintColor = Theme.accent
        cameraSwitch.thumbTintColor = Theme.onAccent
        cameraSwitch.addTarget(self, action: #selector(cameraSwitchChanged), for: .valueChanged)

        let done = UIButton(type: .system)
        done.setTitle(tr("Готово", "Done"), for: .normal)
        done.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        done.setTitleColor(Theme.onAccent, for: .normal)
        done.backgroundColor = Theme.accent
        done.layer.cornerRadius = 8
        done.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        done.setContentHuggingPriority(.required, for: .horizontal)
        done.addTarget(self, action: #selector(closeCameraPanel), for: .touchUpInside)

        let spacer = UIView()
        let top = UIStackView(arrangedSubviews: [title, hint, spacer, cameraSwitch, done])
        top.axis = .horizontal
        top.spacing = 10
        top.alignment = .center

        func pct(_ v: Double) -> String { String(format: "%.0f%%", v * 100) }
        camSpecs = [
            CamSpec(key: "sensX", title: tr("Чувствительность X", "Sensitivity X"), min: 0.2, max: 4, step: 0.1, format: { String(format: "%.1fx", $0) }),
            CamSpec(key: "sensY", title: tr("Чувствительность Y", "Sensitivity Y"), min: 0.2, max: 4, step: 0.1, format: { String(format: "%.1fx", $0) }),
            CamSpec(key: "accel", title: tr("Ускорение", "Acceleration"), min: 0, max: 1, step: 0.05, format: pct),
            CamSpec(key: "smoothing", title: tr("Плавность", "Smoothing"), min: 0, max: 0.9, step: 0.05, format: pct),
            CamSpec(key: "deadzone", title: tr("Мёртвая зона игры", "Game deadzone"), min: 0, max: 0.4, step: 0.02, format: pct),
            CamSpec(key: "zone", title: tr("Ширина зоны", "Zone width"), min: 0.3, max: 0.8, step: 0.05, format: pct),
        ]
        camSliders = []
        camLabels = []
        var groups: [UIStackView] = []
        for (index, spec) in camSpecs.enumerated() {
            let label = UILabel()
            label.text = spec.title
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = Theme.ink(0.85)
            let value = UILabel()
            value.font = .systemFont(ofSize: 12, weight: .semibold)
            value.textColor = Theme.textPrimary
            value.textAlignment = .right
            let head = UIStackView(arrangedSubviews: [label, value])
            let slider = UISlider()
            slider.minimumValue = spec.min
            slider.maximumValue = spec.max
            slider.tag = index
            slider.addTarget(self, action: #selector(cameraSliderChanged(_:)), for: .valueChanged)
            let g = UIStackView(arrangedSubviews: [head, slider])
            g.axis = .vertical
            g.spacing = 2
            camSliders.append(slider)
            camLabels.append(value)
            groups.append(g)
        }
        func row(_ items: [UIStackView]) -> UIStackView {
            let r = UIStackView(arrangedSubviews: items)
            r.axis = .horizontal
            r.spacing = 16
            r.distribution = .fillEqually
            return r
        }

        let column = UIStackView(arrangedSubviews: [top, row(Array(groups[0..<3])), row(Array(groups[3..<6]))])
        column.axis = .vertical
        column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false
        cameraPanel.addSubview(column)
        view.addSubview(cameraPanel)

        let guide = view.safeAreaLayoutGuide
        let width = cameraPanel.widthAnchor.constraint(equalToConstant: 680)
        width.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            cameraPanel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cameraPanel.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -6),
            cameraPanel.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 8),
            cameraPanel.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -8),
            width,
            column.leadingAnchor.constraint(equalTo: cameraPanel.leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: cameraPanel.trailingAnchor, constant: -12),
            column.topAnchor.constraint(equalTo: cameraPanel.topAnchor, constant: 10),
            column.bottomAnchor.constraint(equalTo: cameraPanel.bottomAnchor, constant: -10),
        ])
        syncCameraPanel()
    }

    private func cameraValue(_ key: String) -> Double {
        let st = TouchCamera.settings
        switch key {
        case "sensX": return st.sensX
        case "sensY": return st.sensY
        case "accel": return st.accel
        case "smoothing": return st.smoothing
        case "deadzone": return st.deadzone
        default: return Double(st.zone)
        }
    }

    private func syncCameraPanel() {
        cameraSwitch.isOn = TouchCamera.settings.enabled
        for (index, spec) in camSpecs.enumerated() {
            let v = cameraValue(spec.key)
            camSliders[index].value = Float(v)
            camSliders[index].isEnabled = cameraSwitch.isOn
            camLabels[index].text = spec.format(v)
        }
    }

    private func showCameraPanel() {
        syncCameraPanel()
        gyroPanel.isHidden = true
        layoutPanel.isHidden = true
        cameraPanel.isHidden = false
        view.bringSubviewToFront(cameraPanel)
    }

    @objc private func closeCameraPanel() { cameraPanel.isHidden = true }

    @objc private func cameraSwitchChanged() {
        TouchCamera.setEnabled(cameraSwitch.isOn)
        syncCameraPanel()
    }

    @objc private func cameraSliderChanged(_ sender: UISlider) {
        guard camSpecs.indices.contains(sender.tag) else { return }
        let spec = camSpecs[sender.tag]
        let snapped = (sender.value / spec.step).rounded() * spec.step
        TouchCamera.set(spec.key, Double(snapped))
        camLabels[sender.tag].text = spec.format(Double(snapped))
    }

    // MARK: - Gyro quick panel

    private func buildGyroPanel() {
        gyroPanel.backgroundColor = Theme.shade(0.78)
        gyroPanel.layer.cornerRadius = 12
        gyroPanel.isHidden = true
        gyroPanel.translatesAutoresizingMaskIntoConstraints = false

        // Row 1: title, mode, calibrate, close
        let title = UILabel()
        title.text = tr("Гироскоп", "Gyroscope")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = Theme.textPrimary
        title.setContentHuggingPriority(.required, for: .horizontal)

        gyroModeControl.selectedSegmentTintColor = Theme.accent
        gyroModeControl.setTitleTextAttributes([.foregroundColor: Theme.textPrimary, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)], for: .normal)
        gyroModeControl.setTitleTextAttributes([.foregroundColor: Theme.onAccent, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)], for: .selected)
        gyroModeControl.addTarget(self, action: #selector(gyroModeChanged), for: .valueChanged)

        func pill(_ title: String, _ action: Selector, accent: Bool = false) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.setTitleColor(Theme.textPrimary, for: .normal)
            b.backgroundColor = accent ? Theme.accent : Theme.ink(0.14)
            if accent { b.setTitleColor(Theme.onAccent, for: .normal) }
            b.layer.cornerRadius = 8
            b.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            b.setContentHuggingPriority(.required, for: .horizontal)
            b.addTarget(self, action: action, for: .touchUpInside)
            return b
        }
        let calibrate = pill(tr("Калибровать", "Calibrate"), #selector(calibrateTapped))
        let close = pill(tr("Готово", "Done"), #selector(closeGyroPanel), accent: true)

        let top = UIStackView(arrangedSubviews: [title, gyroModeControl, calibrate, close])
        top.axis = .horizontal
        top.spacing = 10
        top.alignment = .center

        // Row 2: sliders
        func group(_ name: String, _ slider: UISlider, _ value: UILabel, min: Float, max: Float, action: Selector) -> UIStackView {
            let label = UILabel()
            label.text = name
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = Theme.ink(0.85)
            value.font = .systemFont(ofSize: 12, weight: .semibold)
            value.textColor = Theme.textPrimary
            value.textAlignment = .right
            let head = UIStackView(arrangedSubviews: [label, value])
            head.axis = .horizontal
            slider.minimumValue = min
            slider.maximumValue = max
            slider.addTarget(self, action: action, for: .valueChanged)
            let g = UIStackView(arrangedSubviews: [head, slider])
            g.axis = .vertical
            g.spacing = 2
            return g
        }
        let sliders = UIStackView(arrangedSubviews: [
            group(tr("Чувствительность", "Sensitivity"), gyroSensSlider, gyroSensValue, min: 0.1, max: 3.0, action: #selector(gyroSensChanged)),
            group(tr("Мёртвая зона", "Deadzone"), gyroDeadSlider, gyroDeadValue, min: 0, max: 0.3, action: #selector(gyroDeadChanged)),
            group(tr("Сглаживание", "Smoothing"), gyroSmoothSlider, gyroSmoothValue, min: 0, max: 0.99, action: #selector(gyroSmoothChanged)),
        ])
        sliders.axis = .horizontal
        sliders.spacing = 16
        sliders.distribution = .fillEqually

        let column = UIStackView(arrangedSubviews: [top, sliders])
        column.axis = .vertical
        column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false
        gyroPanel.addSubview(column)
        view.addSubview(gyroPanel)

        let guide = view.safeAreaLayoutGuide
        let width = gyroPanel.widthAnchor.constraint(equalToConstant: 640)
        width.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            gyroPanel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            gyroPanel.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -6),
            gyroPanel.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 8),
            gyroPanel.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -8),
            width,
            column.leadingAnchor.constraint(equalTo: gyroPanel.leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: gyroPanel.trailingAnchor, constant: -12),
            column.topAnchor.constraint(equalTo: gyroPanel.topAnchor, constant: 10),
            column.bottomAnchor.constraint(equalTo: gyroPanel.bottomAnchor, constant: -10),
        ])
        syncGyroPanel()
    }

    /// Loads the current gyro state and values into the panel.
    private func syncGyroPanel() {
        gyroModeControl.selectedSegmentIndex = inputManager.isGyroSteeringEnabled ? (inputManager.gyroSteeringTarget == .left ? 1 : 2) : 0
        gyroSensSlider.value = Float(inputManager.gyroSteeringSensitivity)
        gyroDeadSlider.value = Float(inputManager.gyroSteeringDeadzone)
        gyroSmoothSlider.value = Float(inputManager.gyroSteeringSmoothing)
        updateGyroValueLabels()
    }

    private func updateGyroValueLabels() {
        gyroSensValue.text = String(format: "%.1fx", Double(gyroSensSlider.value))
        gyroDeadValue.text = String(format: "%.0f°", Double(gyroDeadSlider.value) * 180 / Double.pi)
        gyroSmoothValue.text = String(format: "%.0f%%", Double(gyroSmoothSlider.value) * 100)
    }

    private func showGyroPanel() {
        syncGyroPanel()
        layoutPanel.isHidden = true
        cameraPanel.isHidden = true
        gyroPanel.isHidden = false
        view.bringSubviewToFront(gyroPanel)
    }

    @objc private func closeGyroPanel() { gyroPanel.isHidden = true }

    @objc private func gyroModeChanged() {
        switch gyroModeControl.selectedSegmentIndex {
        case 1: inputManager.setGyroSteering(target: .left)
        case 2: inputManager.setGyroSteering(target: .right)
        default: inputManager.setGyroSteering(target: nil)
        }
    }

    @objc private func gyroSensChanged() {
        let v = (gyroSensSlider.value * 10).rounded() / 10
        inputManager.setGyroSteeringSensitivity(Double(v))
        updateGyroValueLabels()
    }

    @objc private func gyroDeadChanged() {
        let v = (gyroDeadSlider.value * 100).rounded() / 100
        inputManager.setGyroSteeringDeadzone(Double(v))
        updateGyroValueLabels()
    }

    @objc private func gyroSmoothChanged() {
        let v = (gyroSmoothSlider.value * 100).rounded() / 100
        inputManager.setGyroSteeringSmoothing(Double(v))
        updateGyroValueLabels()
    }

    @objc private func calibrateTapped() { calibrateGyro() }

    private func calibrateGyro() {
        inputManager.calibrateGyroSteeringZero()
        if tapHaptics { haptics.tick() }
        showToast(tr("Гироскоп откалиброван", "Gyroscope calibrated"))
    }

    // MARK: - Toast

    private func buildToast() {
        toastLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        toastLabel.textColor = Theme.textPrimary
        toastLabel.textAlignment = .center
        toastLabel.backgroundColor = Theme.shade(0.78)
        toastLabel.layer.cornerRadius = 14
        toastLabel.clipsToBounds = true
        toastLabel.alpha = 0
        toastLabel.isUserInteractionEnabled = false
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastLabel)
        NSLayoutConstraint.activate([
            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 36),
            toastLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),
        ])
    }

    private func showToast(_ text: String) {
        toastLabel.layer.removeAllAnimations()
        toastLabel.text = "   \(text)   "
        toastLabel.alpha = 0
        view.bringSubviewToFront(toastLabel)
        UIView.animate(withDuration: 0.15, animations: { self.toastLabel.alpha = 1 }) { finished in
            guard finished else { return }
            UIView.animate(withDuration: 0.25, delay: 1.4, options: [], animations: { self.toastLabel.alpha = 0 })
        }
    }

    // MARK: - Edit mode

    private func buildEditBar() {
        editBar.backgroundColor = Theme.shade(0.78)
        editBar.layer.cornerRadius = 12
        editBar.isHidden = true
        editBar.translatesAutoresizingMaskIntoConstraints = false

        func small(_ title: String, _ action: Selector) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.setTitleColor(Theme.textPrimary, for: .normal)
            b.setTitleColor(Theme.ink(0.3), for: .disabled)
            b.backgroundColor = Theme.ink(0.14)
            b.layer.cornerRadius = 8
            b.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            b.addTarget(self, action: action, for: .touchUpInside)
            return b
        }

        let done = small(tr("Готово", "Done"), #selector(doneTapped))
        done.backgroundColor = Theme.accent
        done.setTitleColor(Theme.onAccent, for: .normal)
        let add = small(tr("Добавить", "Add"), #selector(addTapped))
        let reset = small(tr("Сброс", "Reset"), #selector(resetTapped))
        let flip = small("⇅", #selector(flipTapped))
        let keymap = small("⌨", #selector(keymapTapped))
        let remove = small(tr("Убрать", "Remove"), #selector(removeTapped))
        remove.setTitleColor(Theme.destructive, for: .normal)
        remove.setTitleColor(Theme.ink(0.3), for: .disabled)
        removeButton = remove
        addControl = add

        nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = Theme.ink(0.85)
        nameLabel.text = tr("Выберите кнопку", "Pick a control")
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [done, add, reset, flip, keymap, nameLabel, remove])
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
        // The panel with size / shape / stretch sliders that floats next to the selected control
        view.addSubview(shapePanel)
        shapePanel.avoid = { [weak self] in self?.editBar.frame ?? .zero }
        pad.onSelectedFrameChange = { [weak self] in self?.shapePanel.layoutChanged() }
        selectionChanged(nil)
    }

    private var removeButton: UIButton?
    private var addControl: UIButton?

    private func setEditing(_ on: Bool) {
        pad.isEditing = on
        if on { gyroPanel.isHidden = true; layoutPanel.isHidden = true; cameraPanel.isHidden = true }
        editBar.isHidden = !on
        menuButton.isHidden = on
        if on { view.bringSubviewToFront(editBar) }
        shapePanel.refresh()
        updateAddEnabled()
    }

    private func selectionChanged(_ kind: Kind?) {
        if let kind = kind {
            nameLabel.text = kind.title
            removeButton?.isEnabled = true
        } else {
            nameLabel.text = tr("Выберите кнопку", "Pick a control")
            removeButton?.isEnabled = false
        }
        shapePanel.refresh()
        updateAddEnabled()
    }

    private func updateAddEnabled() { addControl?.isEnabled = !pad.hiddenKinds.isEmpty }

    @objc private func doneTapped() { setEditing(false) }

    @objc private func flipTapped() {
        let toTop = barBottom.isActive
        barBottom.isActive = !toTop
        barTop.isActive = toTop
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    @objc private func removeTapped() {
        pad.hideSelected()
        updateAddEnabled()
    }

    @objc private func keymapTapped() {
        let vc = KeyMappingViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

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
