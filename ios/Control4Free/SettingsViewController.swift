import UIKit
import GameController

/// Pages of the settings: a short list of sections on the main page, every section is its own page.
enum SettingsPage {
    case root, connection, controls, gyroscope, devices, general

    var title: String {
        switch self {
        case .root: return tr("Настройки", "Settings")
        case .connection: return tr("Подключение", "Connection")
        case .controls: return tr("Управление", "Controls")
        case .gyroscope: return tr("Гироскоп", "Gyroscope")
        case .devices: return tr("Устройства", "Devices")
        case .general: return tr("Общие", "General")
        }
    }
}

/// Titles of the section pages (used by the main list).
private enum PageText {
    static var connection: String { SettingsPage.connection.title }
    static var controls: String { SettingsPage.controls.title }
    static var gyroscope: String { SettingsPage.gyroscope.title }
    static var devices: String { SettingsPage.devices.title }
    static var general: String { SettingsPage.general.title }
}

/// Settings: a main list of sections; each section opens as its own page. Swipe from the left edge goes back.
final class SettingsViewController: UIViewController, UIGestureRecognizerDelegate {
    private unowned let app: AppController
    private let page: SettingsPage
    /// Opened from inside a game: "back" returns to the running game instead of disconnecting.
    private let returnToGame: Bool
    private let inputManager = InputManager.shared

    // UI
    private let scrollView = SettingsScrollView()
    private let contentStack = UIStackView()
    private var topBar = UIView()
    private var toastLabel: UILabel?

    // Section cards (for search filtering)
    private var sectionCards: [SectionCard] = []

    // Direct references to live-updated views (no fragile index lookups)
    private var statusLabel: UILabel?
    private var statusDot: UIView?
    private var rttLabel: UILabel?
    private var rowsByTag: [Int: RowView] = [:]

    // Live update timer
    private var statusTimer: Timer?

    // RTT from PS4Client
    private var rtt: Int?

    init(app: AppController, page: SettingsPage = .root, returnToGame: Bool = false) {
        self.app = app
        self.page = page
        self.returnToGame = returnToGame
        super.init(nibName: nil, bundle: nil)
    }

    /// Settings live inside a navigation controller (its bar is hidden, the pages have their own top bar),
    /// which gives the swipe-from-the-edge "back" gesture between pages.
    static func makeHost(app: AppController, returnToGame: Bool = false) -> UIViewController {
        let nav = UINavigationController(rootViewController: SettingsViewController(app: app, returnToGame: returnToGame))
        nav.setNavigationBarHidden(true, animated: false)
        nav.view.backgroundColor = Theme.background
        return nav
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { statusTimer?.invalidate() }

    override var prefersStatusBarHidden: Bool { false }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        buildUI()
        setupClientCallbacks()
        startStatusUpdates()
        if page == .root {
            // Main page: swipe from the left edge returns to the connection screen
            let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwiped(_:)))
            edge.edges = .left
            view.addGestureRecognizer(edge)
        }
    }

    @objc private func edgeSwiped(_ gesture: UIScreenEdgePanGestureRecognizer) {
        if gesture.state == .ended { backTapped() }
    }

    // The navigation bar is hidden, so the system swipe-back needs this delegate to stay enabled.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === navigationController?.interactivePopGestureRecognizer {
            return (navigationController?.viewControllers.count ?? 0) > 1
        }
        return true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.interactivePopGestureRecognizer?.delegate = self
        setupClientCallbacks()
        refreshDeviceStatus()
        startStatusUpdates()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopStatusUpdates()
    }

    private func setupClientCallbacks() {
        app.client.onRTT = { [weak self] value in
            self?.rtt = value
            self?.refreshDeviceStatus()
        }
    }

    // MARK: - UI Construction

    private func buildUI() {
        // Scroll view
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        scrollView.showsVerticalScrollIndicator = false
        scrollView.delaysContentTouches = false   // controls react immediately, no 150 ms lag
        scrollView.canCancelContentTouches = true // rows can still be dragged to scroll
        view.addSubview(scrollView)

        // Content stack
        contentStack.axis = .vertical
        contentStack.spacing = 0
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: guide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: guide.bottomAnchor),

            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])

        populateContent()
    }

    /// Fills the stack with top bar, banner and all sections. Every string goes through tr() here,
    /// so calling this again (see rebuildContent) re-evaluates the whole screen in the current language.
    private func populateContent() {
        topBar = UIView()
        buildTopBar()
        contentStack.addArrangedSubview(topBar)

        if page == .root || page == .connection {
            let connBanner = buildConnectionBanner()
            contentStack.addArrangedSubview(connBanner)
            contentStack.setCustomSpacing(8, after: connBanner)
        }

        buildAllSections()

        // Bottom padding
        let bottomPad = UIView()
        bottomPad.heightAnchor.constraint(equalToConstant: 24).isActive = true
        contentStack.addArrangedSubview(bottomPad)

        // Toast label (hidden initially)
        buildToastLabel()
    }

    /// Throws the whole screen away and builds it again (language change, "reset all").
    private func rebuildContent() {
        let offset = scrollView.contentOffset
        for v in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        toastLabel?.removeFromSuperview()
        toastLabel = nil
        sectionCards.removeAll()
        rowsByTag.removeAll()
        populateContent()
        view.layoutIfNeeded()
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        scrollView.contentOffset = CGPoint(x: 0, y: min(offset.y, maxY))
    }

    private func buildTopBar() {
        topBar.backgroundColor = Theme.surfaceElevated.withAlphaComponent(0.92)
        topBar.layer.borderWidth = 1 / UIScreen.main.scale
        topBar.layer.borderColor = Theme.border
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let backBtn = UIButton(type: .system)
        backBtn.setTitle("‹ " + (page == .root ? tr("Назад", "Back") : SettingsPage.root.title), for: .normal)
        backBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        backBtn.setTitleColor(Theme.onAccent, for: .normal)
        backBtn.backgroundColor = Theme.accent
        backBtn.layer.cornerRadius = 20
        backBtn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        backBtn.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        backBtn.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = page.title
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = Theme.textPrimary

        let rightItem: UIView
        if page == .root {
            rightItem = makeIconButton(systemName: "info.circle", action: #selector(showInfo))
        } else {
            let spacer = UIView()
            spacer.widthAnchor.constraint(equalToConstant: 32).isActive = true
            rightItem = spacer
        }

        let rightStack = UIStackView(arrangedSubviews: [rightItem])
        rightStack.axis = .horizontal
        rightStack.spacing = 8
        rightStack.alignment = .center

        titleLabel.textAlignment = .center
        backBtn.setContentHuggingPriority(.required, for: .horizontal)
        backBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
        rightStack.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let hStack = UIStackView(arrangedSubviews: [backBtn, titleLabel, rightStack])
        hStack.axis = .horizontal
        hStack.alignment = .center
        hStack.spacing = 12
        hStack.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(hStack)

        NSLayoutConstraint.activate([
            topBar.heightAnchor.constraint(equalToConstant: 56),

            hStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            hStack.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            hStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
        ])
    }

    private func makeIconButton(systemName: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setImage(UIImage(systemName: systemName)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        btn.tintColor = Theme.textPrimary
        btn.backgroundColor = Theme.surface.withAlphaComponent(0.5)
        btn.layer.cornerRadius = 16
        btn.layer.borderWidth = 1 / UIScreen.main.scale
        btn.layer.borderColor = Theme.border
        btn.widthAnchor.constraint(equalToConstant: 32).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 32).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func buildConnectionBanner() -> UIView {
        let card = makeCard()

        let iconView = UIView()
        iconView.backgroundColor = Theme.accent.withAlphaComponent(0.15)
        iconView.layer.cornerRadius = 8
        iconView.translatesAutoresizingMaskIntoConstraints = false
        let icon = UIImageView(image: UIImage(systemName: "gamecontroller.fill")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)))
        icon.tintColor = Theme.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        iconView.addSubview(icon)

        let titleLabel = UILabel()
        titleLabel.text = tr("Статус подключения", "Connection Status")
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary

        let statusLabel = UILabel()
        statusLabel.tag = 100 // for updates
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = Theme.textTertiary

        let leftStack = UIStackView(arrangedSubviews: [titleLabel, statusLabel])
        leftStack.axis = .vertical
        leftStack.spacing = 2

        let hStack = UIStackView(arrangedSubviews: [iconView, leftStack])
        hStack.axis = .horizontal
        hStack.alignment = .center
        hStack.spacing = 10

        let dot = UIView()
        dot.tag = 101
        dot.layer.cornerRadius = 4
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        let rttLabel = UILabel()
        rttLabel.tag = 102
        rttLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        rttLabel.textColor = Theme.textSecondary
        rttLabel.text = "—"

        let changeBtn = makeIconButton(systemName: "arrow.clockwise", action: #selector(changeControllerTapped))

        let rightStack = UIStackView(arrangedSubviews: [dot, rttLabel, changeBtn])
        rightStack.axis = .horizontal
        rightStack.alignment = .center
        rightStack.spacing = 8

        let mainStack = UIStackView(arrangedSubviews: [hStack, rightStack])
        mainStack.axis = .horizontal
        mainStack.alignment = .center
        mainStack.distribution = .equalSpacing
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(mainStack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),
            icon.centerXAnchor.constraint(equalTo: iconView.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),

            mainStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            mainStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            mainStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
        ])

        // Store references for updates
        self.statusLabel = statusLabel
        self.statusDot = dot
        self.rttLabel = rttLabel

        return card
    }

    private func buildAllSections() {
        switch page {
        case .root: buildRootSections()
        case .connection: buildConnectionSections()
        case .controls: buildControlsSections()
        case .gyroscope: buildGyroscopeSections()
        case .devices: buildDevicesSections()
        case .general: buildGeneralSections()
        }
        refreshDeviceStatus()
        refreshGyroRows()
    }

    private func addSection(_ title: String, rows: [UIView]) {
        let section = SectionCard(card: makeCard(), title: title, rows: rows)
        sectionCards.append(section)
        addSectionToStack(section)
    }

    // MARK: Pages

    private func buildRootSections() {
        addSection(tr("Разделы", "Sections"), rows: [
            makeCategoryRow(icon: "wifi", title: PageText.connection, subtitle: tr("Автоподключение, сеть, порт", "Auto-connect, network, port"), tag: 20),
            makeCategoryRow(icon: "square.grid.2x2.fill", title: PageText.controls, subtitle: tr("Вибро, раскладка кнопок", "Haptics, button layout"), tag: 21),
            makeCategoryRow(icon: "rotate.3d", title: PageText.gyroscope, subtitle: gyroSummary(), tag: 22),
            makeCategoryRow(icon: "gamecontroller.fill", title: PageText.devices, subtitle: tr("Геймпад, клавиатура, мышь", "Gamepad, keyboard, mouse"), tag: 23),
            makeCategoryRow(icon: "gearshape.fill", title: PageText.general, subtitle: tr("Язык, логирование, сброс", "Language, logging, reset"), tag: 24),
        ])
    }

    private func buildConnectionSections() {
        addSection(tr("Сеть", "Network"), rows: [
            makeSwitchRow(icon: "arrow.clockwise.circle", title: tr("Автоподключение", "Auto-connect"), subtitle: tr("Подключаться к последнему IP при запуске", "Connect to last IP on launch"), key: "autoConnect", defaultOn: true),
            makeBadgeRow(icon: "wifi", title: tr("Локальная сеть", "Local Network"), subtitle: tr("Доступ к устройствам в Wi-Fi", "Access to devices on Wi-Fi"), badgeText: tr("Разрешён", "Allowed"), badgeColor: .systemGreen),
            makeRow(icon: "cable.connector", title: tr("UDP порт", "UDP Port"), subtitle: "4264 (WebRTC data channel)", valueBadge: "4264"),
        ])
    }

    private func buildControlsSections() {
        addSection(tr("Сенсорная камера", "Touch camera"), rows: [
            makeSwitchRow(icon: "hand.draw", title: tr("Свайп справа — камера", "Swipe to look"), subtitle: tr("Свободное место справа: скорость пальца = скорость камеры. Не мешает кнопкам и гироскопу", "Free area on the right: finger speed = camera speed. Does not get in the way of buttons or the gyro"), key: "touchCamera.enabled", defaultOn: true, onChange: { [weak self] _ in
                self?.refreshTouchCameraRows()
            }),
            makeSliderRow(icon: "arrow.left.and.right", title: tr("Чувствительность X", "Sensitivity X"), key: "touchCamera.sensX", min: 0.2, max: 4, step: 0.1, defaultValue: 1, format: { String(format: "%.1fx", Double($0)) }, tag: 40),
            makeSliderRow(icon: "arrow.up.and.down", title: tr("Чувствительность Y", "Sensitivity Y"), key: "touchCamera.sensY", min: 0.2, max: 4, step: 0.1, defaultValue: 1, format: { String(format: "%.1fx", Double($0)) }, tag: 41),
            makeSliderRow(icon: "bolt.fill", title: tr("Ускорение", "Acceleration"), key: "touchCamera.accel", min: 0, max: 1, step: 0.05, defaultValue: 0.35, format: { String(format: "%.0f%%", Double($0) * 100) }, tag: 42),
            makeSliderRow(icon: "waveform", title: tr("Плавность", "Smoothing"), key: "touchCamera.smoothing", min: 0, max: 0.9, step: 0.05, defaultValue: 0.2, format: { String(format: "%.0f%%", Double($0) * 100) }, tag: 43),
            makeSliderRow(icon: "scope", title: tr("Мёртвая зона игры", "Game deadzone"), key: "touchCamera.deadzone", min: 0, max: 0.4, step: 0.02, defaultValue: 0.18, format: { String(format: "%.0f%%", Double($0) * 100) }, tag: 44),
            makeSliderRow(icon: "gauge", title: tr("Макс. скорость", "Max speed"), key: "touchCamera.maxOutput", min: 0.4, max: 1, step: 0.05, defaultValue: 1, format: { String(format: "%.0f%%", Double($0) * 100) }, tag: 45),
            makeSliderRow(icon: "rectangle.righthalf.inset.filled", title: tr("Ширина зоны", "Zone width"), key: "touchCamera.zone", min: 0.3, max: 0.8, step: 0.05, defaultValue: 0.5, format: { String(format: "%.0f%%", Double($0) * 100) }, tag: 46),
        ])
        refreshTouchCameraRows()
        addSection(tr("Камера", "Camera"), rows: [
            makeSwitchRow(icon: "arrow.up.and.down", title: tr("Инверсия камеры по вертикали", "Invert camera vertically"), subtitle: tr("Для гироскопа, мыши и стика камеры", "For gyro, mouse and the camera stick"), key: "cameraInvertY", defaultOn: false, onChange: { [weak self] isOn in
                guard let self = self else { return }
                self.inputManager.setCameraInvert(x: self.inputManager.cameraInvertX, y: isOn)
            }),
            makeSwitchRow(icon: "arrow.left.and.right", title: tr("Инверсия камеры по горизонтали", "Invert camera horizontally"), subtitle: tr("Для гироскопа, мыши и стика камеры", "For gyro, mouse and the camera stick"), key: "cameraInvertX", defaultOn: false, onChange: { [weak self] isOn in
                guard let self = self else { return }
                self.inputManager.setCameraInvert(x: isOn, y: self.inputManager.cameraInvertY)
            }),
        ])
        addSection(tr("Экранный геймпад", "On-screen gamepad"), rows: [
            makeSwitchRow(icon: "iphone.gen3.radiowaves.left.and.right", title: tr("Вибрация", "Vibration"), subtitle: tr("Кнопки экрана и отдача из игры", "Screen buttons and game rumble"), key: "tapHaptics", defaultOn: true),
            makeSwitchRow(icon: "lightbulb", title: tr("Подсветка DualShock 4", "DualShock 4 light bar"), subtitle: tr("Свечение за кнопками цветом контроллера", "Glow behind the buttons in the controller color"), key: LightbarView.enabledKey, defaultOn: true),
        ])
        addSection(tr("Шаблоны раскладки", "Layout templates"), rows: (0..<LayoutTemplates.count).map { makeTemplateRow($0) })
        addSection(tr("Раскладка", "Layout"), rows: [
            makeRow(icon: "pencil.and.ruler.fill", title: tr("Редактировать раскладку", "Edit Layout"), subtitle: tr("Перетаскивание, размер, прозрачность кнопок", "Drag, resize, button opacity"), hasChevron: true, action: #selector(openLayoutEditor)),
            makeDestructiveRow(icon: "arrow.counterclockwise", title: tr("Сбросить раскладку", "Reset Layout"), subtitle: tr("По умолчанию", "Default"), action: #selector(confirmResetLayout)),
        ])
    }

    private func buildGyroscopeSections() {
        addSection(tr("Гироскоп телефона", "Phone gyroscope"), rows: [
            makeSelectRow(icon: "rotate.3d", title: tr("Гироскоп", "Gyroscope"),
                          options: [tr("Выкл", "Off"), tr("Левый стик", "Left Stick"), tr("Правый стик", "Right Stick")],
                          selectedIndex: gyroSelectionIndex()) { [weak self] index in
                switch index {
                case 1: self?.inputManager.setGyroSteering(target: .left)
                case 2: self?.inputManager.setGyroSteering(target: .right)
                default: self?.inputManager.setGyroSteering(target: nil)
                }
                self?.refreshGyroRows()
            },
            makeRow(icon: "plus.circle", title: tr("Калибровать ноль", "Calibrate Zero"), subtitle: tr("Текущее положение телефона = прямо", "Current phone position = straight"), hasChevron: true, action: #selector(calibrateGyro)),
        ])
        addSection(tr("Параметры", "Parameters"), rows: [
            makeSliderRow(icon: "slider.horizontal.3", title: tr("Чувствительность", "Sensitivity"), key: "gyroSteeringSensitivity", min: 0.1, max: 3.0, step: 0.1, defaultValue: 1.0, format: { String(format: "%.1fx", Double($0)) }, tag: 10),
            makeSliderRow(icon: "scope", title: tr("Мёртвая зона", "Deadzone"), key: "gyroSteeringDeadzone", min: 0, max: 0.3, step: 0.01, defaultValue: 0.05, format: { String(format: "%.0f°", Double($0) * 180 / Double.pi) }, tag: 11),
            makeSliderRow(icon: "waveform", title: tr("Сглаживание", "Smoothing"), key: "gyroSteeringSmoothing", min: 0, max: 0.99, step: 0.01, defaultValue: 0.85, format: { String(format: "%.0f%%", Double($0) * 100) }, tag: 12),
        ])
        addSection(tr("Геймпад", "Gamepad"), rows: [
            makeRow(icon: "gamecontroller", title: tr("Гироскоп геймпада", "Gamepad Gyroscope"), subtitle: tr("Устройства → Геймпад", "Devices → Gamepad"), hasChevron: true, action: #selector(openGamepadSettings)),
        ])
    }

    private func buildDevicesSections() {
        addSection(tr("Устройства ввода", "Input devices"), rows: [
            makeDeviceRow(icon: "gamecontroller.fill", title: tr("Геймпад", "Gamepad"), subtitle: tr("Не подключен", "Not connected"), tag: 1, hasChevron: true, action: #selector(openGamepadSettings)),
            makeDeviceRow(icon: "keyboard.fill", title: tr("Клавиатура", "Keyboard"), subtitle: tr("Не подключена", "Not connected"), tag: 2, hasChevron: true, action: #selector(openKeyboardSettings)),
            makeDeviceRow(icon: "cursorarrow.click", title: tr("Мышь", "Mouse"), subtitle: tr("Не подключена", "Not connected"), tag: 3, hasChevron: true, valueBadge: mouseModeText(), action: #selector(cycleMouseMode)),
        ])
        addSection(tr("Клавиатура", "Keyboard"), rows: [
            makeSwitchRow(icon: "keyboard", title: tr("WASD → левый стик", "WASD → Left Stick"), subtitle: tr("Выкл: WASD работает как крестовина", "Off: WASD works as the D-pad"), key: "keyboardWASDStick", defaultOn: true, onChange: { [weak self] isOn in
                self?.inputManager.setKeyboardWASDStick(isOn)
            }),
            makeRow(icon: "list.bullet", title: tr("Назначенные клавиши", "Assigned Keys"), subtitle: tr("Стандартная раскладка как в GTA V на ПК", "Default layout like GTA V on PC"), hasChevron: true, action: #selector(openKeyboardSettings)),
        ])
        addSection(tr("Проверка", "Check"), rows: [
            makeRow(icon: "slider.horizontal.3", title: tr("Тест ввода / Оборудования", "Input / Hardware Test"), subtitle: nil, hasChevron: true, action: #selector(openInputTest)),
        ])
    }

    private func buildGeneralSections() {
        addSection(tr("Оформление", "Appearance"), rows: [
            makeSelectRow(icon: "circle.lefthalf.filled", title: tr("Тема", "Theme"),
                          options: [tr("Чёрная", "Black"), tr("Белая", "White")],
                          selectedIndex: AppTheme.current == .dark ? 0 : 1) { [weak self] index in
                AppTheme.set(index == 0 ? .dark : .light)
                // The window switched its style; rebuild the open pages so borders and shadows follow too
                DispatchQueue.main.async {
                    self?.rebuildAllPages()
                    self?.showToast(tr("Тема изменена", "Theme changed"))
                }
            },
        ])
        let languages = AppLanguage.allCases
        addSection(tr("Язык", "Language"), rows: [
            makeSelectRow(icon: "globe", title: tr("Язык интерфейса", "Interface Language"),
                          options: languages.map { $0.title },
                          selectedIndex: languages.firstIndex(of: AppLanguage.current) ?? 0) { [weak self] index in
                guard languages.indices.contains(index) else { return }
                let language = languages[index]
                guard language != AppLanguage.current else { return }
                language.select()
                // Let the menu finish dismissing, then redraw every open page in the new language.
                DispatchQueue.main.async {
                    self?.rebuildAllPages()
                    self?.showToast(tr("Язык изменён", "Language changed"))
                }
            },
        ])
        addSection(tr("Дополнительно", "Advanced"), rows: [
            makeSwitchRow(icon: "doc.text.fill", title: tr("Логирование", "Logging"), subtitle: tr("Сохранять логи для отладки", "Save logs for debugging"), key: "loggingEnabled", defaultOn: false),
            makeRow(icon: "info.circle", title: tr("Версия приложения", "App Version"), subtitle: "\(appVersion) (build \(appBuild))", valueBadge: appVersion),
        ])
        addSection(tr("Сброс", "Reset"), rows: [
            makeDestructiveRow(icon: "trash.fill", title: tr("Сбросить всё", "Reset All"), subtitle: tr("Раскладка, прозрачность, назначения клавиш, настройки гиро", "Layout, opacity, key mappings, gyro settings"), action: #selector(confirmResetAll)),
        ])
    }

    private func makeTemplateRow(_ i: Int) -> UIView {
        let active = i == LayoutTemplates.activeIndex
        let row = RowView()
        row.tag = 30 + i
        row.iconImage = UIImage(systemName: active ? "checkmark.circle.fill" : "circle")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = active ? Theme.accent : Theme.textTertiary
        row.title = "\(i + 1). " + LayoutTemplates.name(i)
        row.subtitle = LayoutTemplates.details(i)
        row.valueBadge = active ? tr("Активна", "Active") : nil
        row.valueBadgeColor = Theme.accent
        row.showsChevron = true
        row.highlightable = true
        row.addTarget(self, action: #selector(templateTapped(_:)), for: .touchUpInside)
        return row
    }

    @objc private func templateTapped(_ sender: UIControl) {
        let index = sender.tag - 30
        guard (0..<LayoutTemplates.count).contains(index) else { return }
        let alert = UIAlertController(title: "\(index + 1). " + LayoutTemplates.name(index),
                                      message: LayoutTemplates.details(index),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Применить", "Use"), style: .default) { [weak self] _ in
            LayoutTemplates.select(index)
            self?.rebuildContent()
            self?.showToast(tr("Раскладка: ", "Layout: ") + LayoutTemplates.name(index))
        })
        alert.addAction(UIAlertAction(title: tr("Переименовать", "Rename"), style: .default) { [weak self] _ in
            self?.renameTemplate(index)
        })
        alert.addAction(UIAlertAction(title: tr("Сбросить к исходной", "Reset to default"), style: .destructive) { [weak self] _ in
            LayoutTemplates.resetSlot(index)
            self?.rebuildContent()
            self?.showToast(tr("Шаблон сброшен", "Template reset"))
        })
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    private func renameTemplate(_ index: Int) {
        let alert = UIAlertController(title: tr("Название раскладки", "Layout name"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = LayoutTemplates.name(index)
            field.clearButtonMode = .whileEditing
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сохранить", "Save"), style: .default) { [weak self, weak alert] _ in
            LayoutTemplates.setName(alert?.textFields?.first?.text ?? "", at: index)
            self?.rebuildContent()
        })
        present(alert, animated: true)
    }

    private func makeCategoryRow(icon: String, title: String, subtitle: String, tag: Int) -> UIView {
        let row = RowView()
        row.tag = tag
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.accent
        row.title = title
        row.subtitle = subtitle
        row.showsChevron = true
        row.highlightable = true
        row.addTarget(self, action: #selector(categoryTapped(_:)), for: .touchUpInside)
        rowsByTag[tag] = row
        return row
    }

    private func addSectionToStack(_ section: SectionCard) {
        let titleLabel = UILabel()
        titleLabel.text = section.title
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = Theme.textTertiary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let sectionStack = UIStackView(arrangedSubviews: [titleLabel, section.card])
        sectionStack.axis = .vertical
        sectionStack.spacing = 8
        sectionStack.translatesAutoresizingMaskIntoConstraints = false
        sectionStack.tag = sectionCards.count // for search

        contentStack.addArrangedSubview(sectionStack)
        contentStack.setCustomSpacing(18, after: sectionStack)

        objc_setAssociatedObject(sectionStack, "sectionCard", section, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(sectionStack, "titleLabel", titleLabel, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    // MARK: - Row Builders

    private func makeCard() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 16
        card.layer.borderWidth = 1 / UIScreen.main.scale
        card.layer.borderColor = Theme.border
        card.clipsToBounds = true
        return card
    }

    private func makeRow(icon: String, title: String, subtitle: String?, hasChevron: Bool = false, valueBadge: String? = nil, action: Selector? = nil) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.subtitle = subtitle
        row.showsChevron = hasChevron
        row.valueBadge = valueBadge
        row.valueBadgeColor = Theme.textSecondary
        if let action = action {
            row.addTarget(self, action: action, for: .touchUpInside)
            row.highlightable = true
        }
        return row
    }

    private func makeDestructiveRow(icon: String, title: String, subtitle: String?, action: Selector) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.destructive
        row.title = title
        row.titleColor = Theme.destructive
        row.subtitle = subtitle
        row.addTarget(self, action: action, for: .touchUpInside)
        row.highlightable = true
        return row
    }

    private func makeDeviceRow(icon: String, title: String, subtitle: String, tag: Int, hasChevron: Bool, valueBadge: String? = nil, action: Selector?) -> UIView {
        let row = RowView()
        row.tag = tag
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.subtitle = subtitle
        row.showsStatusDot = true
        row.statusDotColor = Theme.textTertiary
        row.showsChevron = hasChevron
        row.valueBadge = valueBadge
        row.valueBadgeColor = Theme.textSecondary
        if let action = action {
            row.addTarget(self, action: action, for: .touchUpInside)
            row.highlightable = true
        }
        rowsByTag[tag] = row
        return row
    }

    private func makeBadgeRow(icon: String, title: String, subtitle: String?, badgeText: String, badgeColor: UIColor) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.subtitle = subtitle
        row.badgeColor = badgeColor
        row.badgeText = badgeText
        return row
    }

    private func makeSwitchRow(icon: String, title: String, subtitle: String, key: String, defaultOn: Bool, onChange: ((Bool) -> Void)? = nil) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.subtitle = subtitle
        row.switchKey = key
        row.switchDefaultOn = defaultOn
        row.switchOnChange = onChange
        row.showsSwitch = true
        row.highlightable = true // tapping anywhere on the row flips the switch
        row.configure()
        return row
    }

    private func makeSliderRow(icon: String, title: String, key: String, min: Float, max: Float, step: Float, defaultValue: Float, format: @escaping (Float) -> String, tag: Int) -> UIView {
        let row = RowView()
        row.tag = tag
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.sliderKey = key
        row.sliderMin = min
        row.sliderMax = max
        row.sliderStep = step
        row.sliderDefault = defaultValue
        row.sliderFormat = format
        row.showsSlider = true
        row.configure()
        rowsByTag[tag] = row
        return row
    }

    private func makeSelectRow(icon: String, title: String, options: [String], selectedIndex: Int, onChange: @escaping (Int) -> Void) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.selectOptions = options
        row.selectIndex = selectedIndex
        row.selectOnChange = onChange
        row.showsSelect = true
        row.configure()
        return row
    }

    // MARK: - Actions

    @objc private func backTapped() {
        if page == .root {
            if returnToGame { app.returnToGame() } else { app.showConnect(autoConnect: false) }
        } else {
            navigationController?.popViewController(animated: true)
        }
    }

    @objc private func categoryTapped(_ sender: UIControl) {
        let target: SettingsPage
        switch sender.tag {
        case 20: target = .connection
        case 21: target = .controls
        case 22: target = .gyroscope
        case 23: target = .devices
        default: target = .general
        }
        navigationController?.pushViewController(SettingsViewController(app: app, page: target, returnToGame: returnToGame), animated: true)
    }

    /// Language and "Reset all" change texts/values on every page that is already open.
    private func rebuildAllPages() {
        let pages = navigationController?.viewControllers.compactMap { $0 as? SettingsViewController } ?? [self]
        for p in pages { p.rebuildContent() }
    }

    private func gyroSummary() -> String {
        guard inputManager.isGyroSteeringEnabled else { return tr("Выкл", "Off") }
        return inputManager.gyroSteeringTarget == .left ? tr("Левый стик", "Left Stick") : tr("Правый стик", "Right Stick")
    }

    @objc private func showInfo() { showToast("Control4Free \(appVersion) · build \(appBuild)") }

    private var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    private var appBuild: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    @objc private func changeControllerTapped() {
        if let pad = app.client.wantedPad { app.client.leave(pad) }
        app.showPads()
    }

    /// Settings -> Devices -> Gamepad: status, the gamepad's own gyroscope, test screen.
    @objc private func openGamepadSettings() {
        let nav = UINavigationController(rootViewController: GamepadSettingsViewController())
        nav.overrideUserInterfaceStyle = .dark
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }
    @objc private func openKeyboardSettings() { openKeyMapping() }
    @objc private func cycleMouseMode() {
        let current = InputManager.MouseMode(rawValue: UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter") ?? .shooter
        let newMode: InputManager.MouseMode = current == .shooter ? .racing : .shooter
        newMode.select()
        refreshDeviceStatus()
        showToast(newMode == .shooter ? tr("Режим: Шутер", "Mode: Shooter") : tr("Режим: Гонки", "Mode: Racing"))
    }
    @objc private func openInputTest() { openGamepadTest() }

    @objc private func openLayoutEditor() {
        let vc = LayoutEditorViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func openKeyMapping() {
        let vc = KeyMappingViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func openGamepadTest() {
        let vc = GamepadTestViewController()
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

    private func openMouseTest() {
        let vc = MouseTestViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    @objc private func confirmResetLayout() {
        let alert = UIAlertController(title: nil,
                                      message: tr("Вернуть активную раскладку («\(LayoutTemplates.name(LayoutTemplates.activeIndex))») к исходной?",
                                                  "Restore the active layout (“\(LayoutTemplates.name(LayoutTemplates.activeIndex))”) to its default?"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сбросить", "Reset"), style: .destructive) { [weak self] _ in
            LayoutTemplates.resetSlot(LayoutTemplates.activeIndex)
            self?.rebuildContent()
            self?.showToast(tr("Раскладка сброшена", "Layout reset"))
        })
        present(alert, animated: true)
    }

    @objc private func calibrateGyro() {
        inputManager.calibrateGyroSteeringZero()
        showToast(tr("Ноль откалиброван: текущее положение = прямо", "Zero calibrated: current position = straight"))
    }

    @objc private func confirmResetAll() {
        let alert = UIAlertController(title: tr("Сбросить все настройки?", "Reset All Settings?"),
                                      message: tr("Это вернёт раскладку, прозрачность кнопок и назначения клавиш к стандартным.",
                                                  "This will reset layout, button opacity, and key mappings to defaults."),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сбросить всё", "Reset All"), style: .destructive) { [weak self] _ in
            LayoutTemplates.resetAll()
            TouchCamera.reset()
            InputManager.shared.setupDefaultKeyMapping()
            InputManager.shared.resetGyroSteeringSettings()
            InputManager.shared.setCameraInvert(x: false, y: false)
            InputManager.shared.setKeyboardWASDStick(true)
            UserDefaults.standard.set(true, forKey: "tapHaptics")
            UserDefaults.standard.set(true, forKey: LightbarView.enabledKey)
            // Rebuild so every switch and slider shows the restored values.
            self?.rebuildAllPages()
            self?.showToast(tr("Все настройки сброшены", "All settings reset"))
        })
        present(alert, animated: true)
    }

    // MARK: - Refresh

    private func refreshDeviceStatus() {
        // Connection banner
        if let statusLabel = statusLabel, let dot = statusDot, let rttLabel = rttLabel {
            let state = app.client.state
            switch state {
            case .connected:
                statusLabel.text = "\(tr("Подключено", "Connected")) · PS4: \(app.client.host)"
                dot.backgroundColor = UIColor.systemGreen
                dot.layer.shadowColor = UIColor.systemGreen.cgColor
                dot.layer.shadowRadius = 6
                dot.layer.shadowOpacity = 0.6
                dot.layer.shadowOffset = .zero
            case .connecting, .reconnecting:
                statusLabel.text = tr("Подключение…", "Connecting…")
                dot.backgroundColor = UIColor.systemYellow
                dot.layer.shadowColor = UIColor.systemYellow.cgColor
                dot.layer.shadowRadius = 6
                dot.layer.shadowOpacity = 0.6
                dot.layer.shadowOffset = .zero
            default:
                statusLabel.text = tr("Нет связи", "Offline")
                dot.backgroundColor = Theme.textTertiary
                dot.layer.shadowOpacity = 0
            }

            if let rtt = rtt {
                rttLabel.text = "\(rtt) " + tr("мс", "ms")
            } else {
                rttLabel.text = "—"
            }
        }

        // Device rows
        updateDeviceRow(tag: 1, device: inputManager.connectedGamepad)
        updateDeviceRow(tag: 2, device: inputManager.connectedKeyboard)
        updateDeviceRow(tag: 3, device: inputManager.connectedMouse)
        if let mouseRow = rowsByTag[3] {
            let text = mouseModeText()
            if mouseRow.valueBadge != text { mouseRow.valueBadge = text }
        }
        refreshGyroRows()
        if let gyroRow = rowsByTag[22] {
            let summary = gyroSummary()
            if gyroRow.subtitle != summary { gyroRow.subtitle = summary }
        }
    }

    private func updateDeviceRow(tag: Int, device: GCDevice?) {
        guard let row = rowsByTag[tag] else { return }
        let text: String
        if let device = device {
            text = device.vendorName ?? (tag == 2 ? tr("Подключена", "Connected") : tr("Подключен", "Connected"))
            row.statusDotColor = UIColor.systemGreen
        } else {
            text = tag == 2 ? tr("Не подключена", "Not connected") : tr("Не подключен", "Not connected")
            row.statusDotColor = Theme.textTertiary
        }
        if row.subtitle != text { row.subtitle = text }
    }

    /// Sliders of the touch camera are dimmed while the feature is off.
    private func refreshTouchCameraRows() {
        let on = UserDefaults.standard.object(forKey: "touchCamera.enabled") as? Bool ?? true
        for tag in 40...46 {
            guard let row = rowsByTag[tag] else { continue }
            row.isUserInteractionEnabled = on
            row.alpha = on ? 1.0 : 0.5
        }
    }

    private func gyroSelectionIndex() -> Int {
        guard inputManager.isGyroSteeringEnabled else { return 0 }
        return inputManager.gyroSteeringTarget == .left ? 1 : 2
    }

    private func refreshGyroRows() {
        let enabled = inputManager.isGyroSteeringEnabled || inputManager.gamepadGyroEnabled
        for tag in 10...12 {
            guard let row = rowsByTag[tag] else { continue }
            row.isUserInteractionEnabled = enabled
            row.alpha = enabled ? 1.0 : 0.5
        }
    }

    private func mouseModeText() -> String {
        let mode = InputManager.MouseMode(rawValue: UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter") ?? .shooter
        return mode == .shooter ? tr("Режим: Шутер", "Mode: Shooter") : tr("Режим: Гонки (W газ, S тормоз)", "Mode: Racing (W gas, S brake)")
    }

    // MARK: - Status Updates

    private func startStatusUpdates() {
        statusTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshDeviceStatus()
        }
        // .common so the status keeps ticking while the page is being scrolled
        RunLoop.main.add(timer, forMode: .common)
        statusTimer = timer
    }

    private func stopStatusUpdates() {
        statusTimer?.invalidate()
        statusTimer = nil
    }

    // MARK: - Toast

    private func buildToastLabel() {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = Theme.textPrimary
        label.textAlignment = .center
        label.backgroundColor = Theme.surface
        label.layer.cornerRadius = 20
        label.layer.borderWidth = 1 / UIScreen.main.scale
        label.layer.borderColor = Theme.border
        label.clipsToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false
        view.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: 40),
        ])

        toastLabel = label
    }

    func showToast(_ text: String) {
        guard let label = toastLabel else { return }
        label.layer.removeAllAnimations()
        label.text = "  \(text)  "
        label.alpha = 0
        UIView.animate(withDuration: 0.2, animations: { label.alpha = 1 }) { finished in
            guard finished else { return }
            UIView.animate(withDuration: 0.2, delay: 1.8, options: [], animations: { label.alpha = 0 })
        }
    }
}

// MARK: - SectionCard

private class SectionCard {
    let card: UIView
    let title: String
    let rows: [UIView]
    init(card: UIView, title: String, rows: [UIView]) {
        self.card = card
        self.title = title
        self.rows = rows
        build()
    }
    private func build() {
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        // Add separators between rows
        for (i, row) in rows.enumerated() {
            if i < rows.count - 1 {
                let sep = UIView()
                sep.backgroundColor = UIColor(cgColor: Theme.border)
                sep.translatesAutoresizingMaskIntoConstraints = false
                sep.isUserInteractionEnabled = false
                card.addSubview(sep)
                NSLayoutConstraint.activate([
                    sep.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 56), // aligned with title
                    sep.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                    sep.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                    sep.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                ])
            }
        }
    }
}

// MARK: - GamepadSettingsViewController

/// Settings -> Devices -> Gamepad: status of the connected gamepad, the gamepad's own gyroscope
/// (drives the right stick) and the test screen.
private final class GamepadSettingsViewController: UIViewController {
    private let inputManager = InputManager.shared
    private let scrollView = SettingsScrollView()
    private let stack = UIStackView()
    private var statusRow: RowView?
    private var motionRow: RowView?
    private var timer: Timer?

    deinit { timer?.invalidate() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Геймпад", "Gamepad")
        view.backgroundColor = Theme.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: tr("Готово", "Done"),
            style: .done,
            target: self,
            action: #selector(doneTapped)
        )

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.delaysContentTouches = false
        view.addSubview(scrollView)

        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: guide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32),
        ])

        buildSections()
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    // MARK: Sections

    private func buildSections() {
        let status = makeInfoRow(icon: "gamecontroller.fill", title: tr("Геймпад", "Gamepad"), showsDot: true)
        let motion = makeInfoRow(icon: "gyroscope", title: tr("Датчики движения", "Motion sensors"), showsDot: false)
        statusRow = status
        motionRow = motion
        addSection(tr("Устройство", "Device"), rows: [status, motion])

        addSection(tr("Гироскоп геймпада", "Gamepad Gyroscope"), rows: [
            makeSwitchRow(icon: "gamecontroller", title: tr("Гироскоп → правый стик", "Gyro → Right Stick"),
                          subtitle: tr("Датчики самого геймпада (DualShock 4 / DualSense) водят камеру", "The gamepad's own motion sensors (DualShock 4 / DualSense) move the camera"),
                          key: "gamepadGyroEnabled") { [weak self] isOn in
                self?.inputManager.setGamepadGyroEnabled(isOn)
            },
            makeSwitchRow(icon: "arrow.left.and.right", title: tr("Инверсия по X", "Invert X"),
                          subtitle: tr("Если камера поворачивается не в ту сторону", "If the camera turns the wrong way"),
                          key: "gamepadGyroInvertX") { [weak self] isOn in
                guard let self = self else { return }
                self.inputManager.setGamepadGyroInvert(x: isOn, y: self.inputManager.gamepadGyroInvertY)
            },
            makeSwitchRow(icon: "arrow.up.and.down", title: tr("Инверсия по Y", "Invert Y"),
                          subtitle: tr("Если камера смотрит вверх/вниз наоборот", "If the camera looks up/down the wrong way"),
                          key: "gamepadGyroInvertY") { [weak self] isOn in
                guard let self = self else { return }
                self.inputManager.setGamepadGyroInvert(x: self.inputManager.gamepadGyroInvertX, y: isOn)
            },
        ])

        let test = RowView()
        test.iconImage = UIImage(systemName: "slider.horizontal.3")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        test.iconTintColor = Theme.textTertiary
        test.title = tr("Тест геймпада", "Gamepad Test")
        test.showsChevron = true
        test.highlightable = true
        test.addTarget(self, action: #selector(openTest), for: .touchUpInside)
        addSection(tr("Проверка", "Check"), rows: [test])
    }

    private func addSection(_ title: String, rows: [UIView]) {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 16
        card.layer.borderWidth = 1 / UIScreen.main.scale
        card.layer.borderColor = Theme.border
        card.clipsToBounds = true
        _ = SectionCard(card: card, title: title, rows: rows)

        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = Theme.textTertiary

        let section = UIStackView(arrangedSubviews: [label, card])
        section.axis = .vertical
        section.spacing = 8
        stack.addArrangedSubview(section)
    }

    private func makeInfoRow(icon: String, title: String, showsDot: Bool) -> RowView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.showsStatusDot = showsDot
        return row
    }

    private func makeSwitchRow(icon: String, title: String, subtitle: String, key: String, onChange: @escaping (Bool) -> Void) -> RowView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.subtitle = subtitle
        row.switchKey = key
        row.switchDefaultOn = false
        row.switchOnChange = onChange
        row.showsSwitch = true
        row.highlightable = true
        row.configure()
        return row
    }

    @objc private func openTest() {
        let nav = UINavigationController(rootViewController: GamepadTestViewController())
        nav.overrideUserInterfaceStyle = .dark
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func refresh() {
        if let gc = inputManager.connectedGamepad {
            let name = gc.vendorName ?? tr("Подключен", "Connected")
            if statusRow?.subtitle != name { statusRow?.subtitle = name }
            statusRow?.statusDotColor = UIColor.systemGreen
            let motion = inputManager.gamepadHasMotion ? tr("Доступны", "Available") : tr("Недоступны у этого геймпада", "Not available on this gamepad")
            if motionRow?.subtitle != motion { motionRow?.subtitle = motion }
        } else {
            let off = tr("Не подключен", "Not connected")
            if statusRow?.subtitle != off { statusRow?.subtitle = off }
            statusRow?.statusDotColor = Theme.textTertiary
            let dash = tr("Нужен подключённый геймпад", "A connected gamepad is needed")
            if motionRow?.subtitle != dash { motionRow?.subtitle = dash }
        }
    }
}

// MARK: - SettingsScrollView

/// Rows are UIControls, which a plain UIScrollView refuses to cancel - that would make the page impossible to
/// scroll by dragging on a row. We allow cancelling for everything except the slider, so slider drags are never stolen.
private final class SettingsScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        if view is CustomSlider { return false }
        return true
    }
}

// MARK: - RowView

private final class RowView: UIControl {
    // Content
    var iconImage: UIImage? { didSet { iconView.image = iconImage } }
    var iconTintColor: UIColor = Theme.textTertiary { didSet { iconView.tintColor = iconTintColor } }
    var title: String = "" { didSet { titleLabel.text = title } }
    var titleColor: UIColor = Theme.textPrimary { didSet { titleLabel.textColor = titleColor } }
    var subtitle: String? { didSet { subtitleLabel.text = subtitle; subtitleLabel.isHidden = subtitle == nil } }
    var showsChevron: Bool = false { didSet { chevronImageView.isHidden = !showsChevron } }
    var showsStatusDot: Bool = false { didSet { statusDot.isHidden = !showsStatusDot } }
    var statusDotColor: UIColor = Theme.textTertiary { didSet { statusDot.backgroundColor = statusDotColor } }
    /// Plain grey text on the right side of the row (port number, version, mouse mode...).
    var valueBadge: String? { didSet { valueLabel.text = valueBadge; valueLabel.isHidden = valueBadge == nil } }
    var valueBadgeColor: UIColor = Theme.textSecondary { didSet { valueLabel.textColor = valueBadgeColor } }
    /// Coloured pill on the right side of the row ("Allowed").
    var badgeText: String? { didSet { badgeView.isHidden = badgeText == nil; badgeLabel.text = badgeText } }
    var badgeColor: UIColor = Theme.accent {
        didSet {
            badgeView.backgroundColor = badgeColor.withAlphaComponent(0.15)
            badgeView.layer.borderColor = badgeColor.withAlphaComponent(0.4).cgColor
            badgeLabel.textColor = badgeColor
        }
    }
    /// Only rows that actually do something light up when touched.
    var highlightable: Bool = false

    // Switch
    var showsSwitch: Bool = false { didSet { switchControl.isHidden = !showsSwitch } }
    var switchKey: String = ""
    var switchDefaultOn: Bool = false
    var switchOnChange: ((Bool) -> Void)?

    // Slider
    var showsSlider: Bool = false { didSet { sliderStack.isHidden = !showsSlider } }
    var sliderKey: String = ""
    var sliderMin: Float = 0
    var sliderMax: Float = 1
    var sliderStep: Float = 0.01
    var sliderDefault: Float = 0
    var sliderFormat: ((Float) -> String)?
    private var lastAppliedSliderValue: Float?

    // Select
    var showsSelect: Bool = false { didSet { selectControl.isHidden = !showsSelect } }
    var selectOptions: [String] = []
    var selectIndex: Int = 0
    var selectOnChange: ((Int) -> Void)?

    // Search
    var searchableText: String {
        var parts = [title]
        if let subtitle = subtitle { parts.append(subtitle) }
        if let badge = valueBadge { parts.append(badge) }
        return parts.joined(separator: " ")
    }

    // Subviews
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let chevronImageView = UIImageView()
    private let statusDot = UIView()
    private let valueLabel = UILabel()
    private let badgeView = UIView()
    private let badgeLabel = UILabel()
    private let switchControl = CustomSwitch()
    private let sliderStack = UIStackView()
    private let slider = CustomSlider()
    private let sliderValueLabel = UILabel()
    private let selectControl = CustomSelect()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        // Barely-visible background so the whole row is hit-testable (a fully clear view is skipped)
        backgroundColor = UIColor(white: 0, alpha: 0.01)

        // Icon
        iconView.contentMode = .center
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 24).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 24).isActive = true
        iconView.isUserInteractionEnabled = false

        // Title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.isUserInteractionEnabled = false

        // Subtitle
        subtitleLabel.font = .systemFont(ofSize: 12.5)
        subtitleLabel.textColor = Theme.textTertiary
        subtitleLabel.isUserInteractionEnabled = false

        // Left stack
        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.isUserInteractionEnabled = false

        let leftStack = UIStackView(arrangedSubviews: [iconView, textStack])
        leftStack.axis = .horizontal
        leftStack.alignment = .center
        leftStack.spacing = 12
        leftStack.translatesAutoresizingMaskIntoConstraints = false
        leftStack.isUserInteractionEnabled = false

        // Chevron
        chevronImageView.image = UIImage(systemName: "chevron.right")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        chevronImageView.tintColor = Theme.textTertiary
        chevronImageView.isHidden = true
        chevronImageView.isUserInteractionEnabled = false

        // Status dot
        statusDot.layer.cornerRadius = 4
        statusDot.isHidden = true
        statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.isUserInteractionEnabled = false

        // Value text (right side)
        valueLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        valueLabel.textColor = Theme.textSecondary
        valueLabel.lineBreakMode = .byTruncatingTail
        valueLabel.isHidden = true
        valueLabel.isUserInteractionEnabled = false
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // Badge pill
        badgeView.layer.cornerRadius = 10
        badgeView.layer.borderWidth = 1 / UIScreen.main.scale
        badgeView.isHidden = true
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        badgeView.isUserInteractionEnabled = false
        badgeLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.isUserInteractionEnabled = false
        badgeView.addSubview(badgeLabel)
        NSLayoutConstraint.activate([
            badgeLabel.leadingAnchor.constraint(equalTo: badgeView.leadingAnchor, constant: 8),
            badgeLabel.trailingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: -8),
            badgeLabel.topAnchor.constraint(equalTo: badgeView.topAnchor, constant: 3),
            badgeLabel.bottomAnchor.constraint(equalTo: badgeView.bottomAnchor, constant: -3),
        ])

        // Switch
        switchControl.isHidden = true
        switchControl.addTarget(self, action: #selector(switchChanged), for: .valueChanged)

        // Slider
        sliderStack.axis = .horizontal
        sliderStack.alignment = .center
        sliderStack.spacing = 10
        sliderStack.isHidden = true

        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.value = 0
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 70).isActive = true

        sliderValueLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        sliderValueLabel.textColor = Theme.textPrimary
        sliderValueLabel.textAlignment = .right
        sliderValueLabel.isUserInteractionEnabled = false
        sliderValueLabel.translatesAutoresizingMaskIntoConstraints = false
        sliderValueLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        sliderValueLabel.setContentHuggingPriority(.required, for: .horizontal)
        sliderValueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        sliderStack.addArrangedSubview(slider)
        sliderStack.addArrangedSubview(sliderValueLabel)

        // Select
        selectControl.isHidden = true
        selectControl.addTarget(self, action: #selector(selectChanged), for: .valueChanged)

        // Right stack
        let rightStack = UIStackView(arrangedSubviews: [statusDot, valueLabel, badgeView, sliderStack, switchControl, selectControl, chevronImageView])
        rightStack.axis = .horizontal
        rightStack.alignment = .center
        rightStack.spacing = 8
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        // Main stack
        let mainStack = UIStackView(arrangedSubviews: [leftStack, rightStack])
        mainStack.axis = .horizontal
        mainStack.alignment = .center
        mainStack.distribution = .equalSpacing
        mainStack.spacing = 8
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mainStack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 54),
            mainStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            mainStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            mainStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])

        // A tap on the row itself flips a switch row (the switch control handles taps on itself)
        addTarget(self, action: #selector(rowTapped), for: .touchUpInside)
    }

    // MARK: Touch handling

    /// The stacks inside the row are ordinary interactive views; left alone they become the hit view and the row
    /// (a UIControl) never receives its touch-up event - that is why nothing in Settings reacted to taps.
    /// So: hand the touch to the control the finger is on (switch / slider / select), otherwise to the row itself.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01, self.point(inside: point, with: event) else { return nil }
        let candidates: [UIView?] = [
            showsSelect ? selectControl : nil,
            showsSwitch ? switchControl : nil,
            showsSlider ? slider : nil,
        ]
        for case let control? in candidates {
            let local = control.convert(point, from: self)
            if control.point(inside: local, with: event) {
                return control.hitTest(local, with: event) ?? control
            }
        }
        return self
    }

    override var isHighlighted: Bool {
        didSet {
            let lit = isHighlighted && highlightable
            backgroundColor = lit ? Theme.surfaceHighlight : UIColor(white: 0, alpha: 0.01)
        }
    }

    @objc private func rowTapped() {
        guard showsSwitch else { return }
        switchControl.isOn.toggle()
        switchChanged()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @objc private func switchChanged() {
        UserDefaults.standard.set(switchControl.isOn, forKey: switchKey)
        switchOnChange?(switchControl.isOn)
    }

    @objc private func sliderChanged() {
        var stepped = slider.value
        if sliderStep > 0 {
            stepped = round((slider.value - sliderMin) / sliderStep) * sliderStep + sliderMin
        }
        let clamped = min(max(stepped, sliderMin), sliderMax)
        if clamped != slider.value { slider.value = clamped }
        // Dragging produces many events per second; only act when the snapped value really changed.
        if let last = lastAppliedSliderValue, last == clamped { return }
        lastAppliedSliderValue = clamped

        UserDefaults.standard.set(Double(clamped), forKey: sliderKey)
        sliderValueLabel.text = sliderFormat?(clamped) ?? String(format: "%.2f", Double(clamped))
        // Notify InputManager if gyro
        if sliderKey.contains("gyro") {
            switch sliderKey {
            case "gyroSteeringSensitivity": InputManager.shared.setGyroSteeringSensitivity(Double(clamped))
            case "gyroSteeringDeadzone": InputManager.shared.setGyroSteeringDeadzone(Double(clamped))
            case "gyroSteeringSmoothing": InputManager.shared.setGyroSteeringSmoothing(Double(clamped))
            default: break
            }
        }
    }

    @objc private func selectChanged() {
        selectOnChange?(selectControl.selectedIndex)
    }

    // Called after the properties are set to load the stored values into the controls
    func configure() {
        // Switch
        if showsSwitch {
            switchControl.isOn = UserDefaults.standard.object(forKey: switchKey) as? Bool ?? switchDefaultOn
        }

        // Slider
        if showsSlider {
            slider.minimumValue = sliderMin
            slider.maximumValue = sliderMax
            let stored: Float
            if let number = UserDefaults.standard.object(forKey: sliderKey) as? NSNumber {
                stored = number.floatValue
            } else {
                stored = sliderDefault
            }
            slider.value = min(max(stored, sliderMin), sliderMax)
            lastAppliedSliderValue = slider.value
            sliderValueLabel.text = sliderFormat?(slider.value) ?? String(format: "%.2f", Double(slider.value))
        }

        // Select
        if showsSelect {
            selectControl.options = selectOptions
            selectControl.selectedIndex = selectIndex
        }
    }
}

// MARK: - CustomSwitch

private final class CustomSwitch: UIControl {
    private let track = UIView()
    private let thumb = UIView()

    var isOn: Bool = false { didSet { updateUI(animated: window != nil) } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = .clear
        isUserInteractionEnabled = true

        // The track and thumb must NOT take touches themselves, otherwise they become the hit view
        // and the switch (a UIControl) never gets its touch-up event.
        track.isUserInteractionEnabled = false
        thumb.isUserInteractionEnabled = false

        track.backgroundColor = Theme.switchOff
        track.layer.cornerRadius = 13
        track.translatesAutoresizingMaskIntoConstraints = false
        addSubview(track)

        thumb.backgroundColor = Theme.onAccent
        thumb.layer.cornerRadius = 10
        thumb.layer.shadowColor = UIColor.black.cgColor
        thumb.layer.shadowRadius = 2
        thumb.layer.shadowOpacity = 0.3
        thumb.layer.shadowOffset = CGSize(width: 0, height: 1)
        thumb.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(thumb)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 46),
            heightAnchor.constraint(equalToConstant: 26),

            track.leadingAnchor.constraint(equalTo: leadingAnchor),
            track.trailingAnchor.constraint(equalTo: trailingAnchor),
            track.topAnchor.constraint(equalTo: topAnchor),
            track.bottomAnchor.constraint(equalTo: bottomAnchor),

            thumb.widthAnchor.constraint(equalToConstant: 20),
            thumb.heightAnchor.constraint(equalToConstant: 20),
            thumb.leadingAnchor.constraint(equalTo: track.leadingAnchor, constant: 3),
            thumb.centerYAnchor.constraint(equalTo: track.centerYAnchor),
        ])

        addTarget(self, action: #selector(toggle), for: .touchUpInside)
        updateUI(animated: false)
    }

    /// A bit more forgiving than the 46x26 visual size.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return bounds.insetBy(dx: -8, dy: -14).contains(point)
    }

    @objc private func toggle() {
        isOn.toggle()
        sendActions(for: .valueChanged)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func updateUI(animated: Bool) {
        let animations = {
            self.track.backgroundColor = self.isOn ? Theme.accent : Theme.switchOff
            self.thumb.transform = self.isOn ? CGAffineTransform(translationX: 20, y: 0) : .identity
        }
        if animated {
            UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseOut, animations: animations)
        } else {
            animations()
        }
    }
}

// MARK: - CustomSlider

/// Slider drawn with plain frames (no constraints are added or changed during layout) and driven by
/// UIControl touch tracking, so taps on the track and drags both work and report every change.
private final class CustomSlider: UIControl {
    private let track = UIView()
    private let fill = UIView()
    private let thumb = UIView()
    private let thumbSize: CGFloat = 20

    var minimumValue: Float = 0 { didSet { setNeedsLayout() } }
    var maximumValue: Float = 1 { didSet { setNeedsLayout() } }
    var value: Float = 0 { didSet { setNeedsLayout() } }

    override var intrinsicContentSize: CGSize { CGSize(width: 110, height: 28) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = .clear

        track.isUserInteractionEnabled = false
        fill.isUserInteractionEnabled = false
        thumb.isUserInteractionEnabled = false

        track.backgroundColor = Theme.ink(0.18)
        track.layer.cornerRadius = 2
        addSubview(track)

        fill.backgroundColor = Theme.ink(0.55)
        fill.layer.cornerRadius = 2
        addSubview(fill)

        thumb.backgroundColor = Theme.accent
        thumb.layer.cornerRadius = thumbSize / 2
        thumb.layer.shadowColor = UIColor.black.cgColor
        thumb.layer.shadowRadius = 3
        thumb.layer.shadowOpacity = 0.4
        thumb.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(thumb)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let trackHeight: CGFloat = 4
        let trackX = thumbSize / 2
        let trackWidth = max(0, bounds.width - thumbSize)
        track.frame = CGRect(x: trackX, y: (bounds.height - trackHeight) / 2, width: trackWidth, height: trackHeight)

        let range = maximumValue - minimumValue
        let progress: CGFloat = range > 0 ? CGFloat(min(max((value - minimumValue) / range, 0), 1)) : 0
        let thumbX = trackX + progress * trackWidth
        fill.frame = CGRect(x: trackX, y: track.frame.minY, width: thumbX - trackX, height: trackHeight)
        thumb.bounds = CGRect(x: 0, y: 0, width: thumbSize, height: thumbSize)
        thumb.center = CGPoint(x: thumbX, y: bounds.midY)
    }

    /// Easier to grab than the 20 pt thumb.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return bounds.insetBy(dx: -4, dy: -14).contains(point)
    }

    // MARK: Touch tracking

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        UIView.animate(withDuration: 0.1) { self.thumb.transform = CGAffineTransform(scaleX: 1.2, y: 1.2) }
        updateValue(with: touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        updateValue(with: touch)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch = touch { updateValue(with: touch) }
        releaseThumb()
    }

    override func cancelTracking(with event: UIEvent?) {
        releaseThumb()
    }

    private func releaseThumb() {
        UIView.animate(withDuration: 0.15) { self.thumb.transform = .identity }
    }

    private func updateValue(with touch: UITouch) {
        let minX = thumbSize / 2
        let maxX = bounds.width - thumbSize / 2
        guard maxX > minX else { return }
        let x = touch.location(in: self).x
        let progress = Float(min(max((x - minX) / (maxX - minX), 0), 1))
        let newValue = minimumValue + progress * (maximumValue - minimumValue)
        if newValue != value {
            value = newValue
            sendActions(for: .valueChanged)
        }
    }
}

// MARK: - CustomSelect

private final class CustomSelect: UIControl {
    private let label = UILabel()
    private let chevron = UIImageView()
    private let button = UIButton(type: .system)

    var options: [String] = [] { didSet { refresh() } }
    var selectedIndex: Int = 0 { didSet { refresh() } }
    var selectedValue: String { options.indices.contains(selectedIndex) ? options[selectedIndex] : "" }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = .clear

        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = Theme.textPrimary
        label.isUserInteractionEnabled = false

        chevron.image = UIImage(systemName: "chevron.up.chevron.down")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        chevron.tintColor = Theme.textTertiary
        chevron.isUserInteractionEnabled = false

        let hStack = UIStackView(arrangedSubviews: [label, chevron])
        hStack.axis = .horizontal
        hStack.alignment = .center
        hStack.spacing = 6
        hStack.translatesAutoresizingMaskIntoConstraints = false
        hStack.isUserInteractionEnabled = false
        addSubview(hStack)

        // Transparent button on top of the label: tapping it opens the menu
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 36),
            hStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            hStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            hStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        refresh()
    }

    /// Updates the shown title and rebuilds the menu so the checkmark follows the selection.
    private func refresh() {
        label.text = selectedValue
        var actions: [UIAction] = []
        for (index, title) in options.enumerated() {
            actions.append(UIAction(title: title, state: index == selectedIndex ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                self.selectedIndex = index
                self.sendActions(for: .valueChanged)
            })
        }
        button.menu = UIMenu(title: "", children: actions)
        button.showsMenuAsPrimaryAction = true
    }
}

// MARK: - Theme Extension

// MARK: - LayoutEditorViewController

private final class LayoutEditorViewController: UIViewController {
    private let pad = ControllerView()
    private let editBar = UIView()
    private let nameLabel = UILabel()
    private lazy var shapePanel = ShapePanel(pad: pad)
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
        let remove = small(tr("Убрать", "Remove"), #selector(removeTapped))
        remove.setTitleColor(Theme.destructive, for: .normal)
        remove.setTitleColor(Theme.ink(0.3), for: .disabled)
        removeButton = remove
        addControl = add

        nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = Theme.ink(0.85)
        nameLabel.text = tr("Выберите кнопку", "Pick a control")
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [done, add, reset, flip, nameLabel, remove])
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

    private func setEditing(_ on: Bool) {
        pad.isEditing = on
        editBar.isHidden = !on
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

    @objc private func doneTapped() { dismiss(animated: true) }

    @objc private func flipTapped() {
        let toTop = barBottom.isActive
        barBottom.isActive = !toTop
        barTop.isActive = toTop
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }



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

// MARK: - GamepadTestViewController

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
        label.textColor = Theme.ink(0.9)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
        ])

        timer = Timer.scheduledTimer(withTimeInterval: 1/60, repeats: true) { [weak self] timer in
            if let self = self { self.updateDisplay() } else { timer.invalidate() }
        }
        updateDisplay()
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    private func updateDisplay() {
        guard let gc = inputManager.connectedGamepad,
              let pad = gc.extendedGamepad else {
            label.text = tr("Геймпад не подключен", "No gamepad connected")
            return
        }
        var lines = ["\(gc.vendorName ?? "Unknown")", ""]
        let pressedButtons = [
            ("A", pad.buttonA.isPressed),
            ("B", pad.buttonB.isPressed),
            ("X", pad.buttonX.isPressed),
            ("Y", pad.buttonY.isPressed),
            ("LB", pad.leftShoulder.isPressed),
            ("RB", pad.rightShoulder.isPressed),
            ("LT", pad.leftTrigger.isPressed),
            ("RT", pad.rightTrigger.isPressed),
            ("Up", pad.dpad.up.isPressed),
            ("Down", pad.dpad.down.isPressed),
            ("Left", pad.dpad.left.isPressed),
            ("Right", pad.dpad.right.isPressed),
            ("L3", pad.leftThumbstickButton?.isPressed ?? false),
            ("R3", pad.rightThumbstickButton?.isPressed ?? false),
            ("Home", pad.buttonHome?.isPressed ?? false),
        ].compactMap { $0.1 ? $0.0 : nil }
        lines += [
            "LX: \(pad.leftThumbstick.xAxis.value)  LY: \(pad.leftThumbstick.yAxis.value)",
            "RX: \(pad.rightThumbstick.xAxis.value)  RY: \(pad.rightThumbstick.yAxis.value)",
            "L2: \(pad.leftTrigger.value)  R2: \(pad.rightTrigger.value)",
            "Buttons: \(pressedButtons.joined(separator: ", "))",
        ]
        label.text = lines.joined(separator: "\n")
    }
}

// MARK: - KeyboardTestViewController

private final class KeyboardTestViewController: UIViewController {
    private let label = UILabel()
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

        label.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        label.textColor = Theme.ink(0.9)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
        ])

        Timer.scheduledTimer(withTimeInterval: 1/60, repeats: true) { [weak self] timer in
            if let self = self { self.updateDisplay() } else { timer.invalidate() }
        }
        updateDisplay()
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    private func updateDisplay() {
        guard let kb = inputManager.connectedKeyboard else {
            label.text = tr("Клавиатура не подключена", "No keyboard connected")
            return
        }
        var lines = ["\(kb.vendorName ?? "Unknown")", ""]
        lines += [
            tr("Нажмите клавиши для теста", "Press keys to test"),
            tr("Настройка клавиш в меню Клавиатура", "Configure keys in Keyboard menu"),
        ]
        label.text = lines.joined(separator: "\n")
    }
}

// MARK: - MouseTestViewController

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
        label.textColor = Theme.ink(0.9)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
        ])

        Timer.scheduledTimer(withTimeInterval: 1/60, repeats: true) { [weak self] timer in
            if let self = self { self.updateDisplay() } else { timer.invalidate() }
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
        let input = inputManager.mouseInput
        let modeName: String = mode == .shooter ? "Shooter" : "Racing"
        let buttonsHex: String = String(input.buttons, radix: 16)
        let modeLine: String = tr("Режим", "Mode") + ": " + modeName
        let stickLine: String = tr("Правый стик", "Right stick") + " (RX,RY): \(input.rx), \(input.ry)"
        let triggersLine: String = "L2: \(input.l2)  R2: \(input.r2)"
        let buttonsLine: String = tr("Кнопки", "Buttons") + ": " + buttonsHex
        lines.append(modeLine)
        lines.append("")
        lines.append(stickLine)
        lines.append(triggersLine)
        lines.append(buttonsLine)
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