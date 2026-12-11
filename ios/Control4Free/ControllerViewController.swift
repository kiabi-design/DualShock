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
    private let slider = UISlider()
    private let opacitySlider = UISlider()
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
        menuButton.setTitleColor(UIColor(white: 1, alpha: 0.75), for: .normal)
        menuButton.backgroundColor = UIColor(white: 0, alpha: 0.35)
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
        pad.latchedKinds = inputManager.isGyroSteeringEnabled ? [.gyroToggle] : []
        inputManager.onGyroSteeringChange = { [weak self] on in
            self?.pad.latchedKinds = on ? [.gyroToggle] : []
        }
        pad.onLayoutChange = { LayoutStore.save($0) }
        pad.onSelection = { [weak self] kind in self?.selectionChanged(kind) }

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

        // Listen for layout changes from Settings/LayoutEditor
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(layoutDidChange),
            name: NSNotification.Name("LayoutDidChange"),
            object: nil
        )

        updateStatus()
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
        UIApplication.shared.isIdleTimerDisabled = false
        rumbleWatchdog?.invalidate()
        haptics.stop()
    }

    // MARK: - Status and rumble

    private func updateStatus() {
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
        let hapticsTitle = tapHaptics ? tr("Вибро на кнопках: вкл", "Button haptics: on")
                                      : tr("Вибро на кнопках: выкл", "Button haptics: off")
        alert.addAction(UIAlertAction(title: hapticsTitle, style: .default) { [weak self] _ in
            self?.tapHaptics.toggle()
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

    // MARK: - Edit mode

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
        let keymap = small("⌨", #selector(keymapTapped))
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

        // Opacity slider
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

        let row = UIStackView(arrangedSubviews: [done, add, reset, flip, keymap, nameLabel, slider, opacityLabel, opacitySlider, remove])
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

    private var removeButton: UIButton?
    private var addControl: UIButton?

    private func setEditing(_ on: Bool) {
        pad.isEditing = on
        editBar.isHidden = !on
        menuButton.isHidden = on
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

    @objc private func doneTapped() { setEditing(false) }

    @objc private func flipTapped() {
        let toTop = barBottom.isActive
        barBottom.isActive = !toTop
        barTop.isActive = toTop
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    @objc private func sliderChanged() {
        pad.setSelectedScale(CGFloat(slider.value))
    }

    @objc private func sliderDone() { pad.commitLayout() }

    @objc private func opacityChanged() {
        pad.setSelectedOpacity(CGFloat(opacitySlider.value))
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
