import UIKit
import GameController

/// Settings redesigned: card-based sections, sticky header, search, custom controls
final class SettingsViewController: UIViewController {
    private unowned let app: AppController
    private let inputManager = InputManager.shared

    // UI
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let topBar = UIView()
    private let searchBarField = UISearchBar()
    private var searchBarTopConstraint: NSLayoutConstraint!
    private var isSearchExpanded = false
    private var toastLabel: UILabel?

    // Section cards (for search filtering)
    private var sectionCards: [SectionCard] = []

    // Live update timer
    private var statusTimer: Timer?

    // RTT from PS4Client
    private var rtt: Int?

    init(app: AppController) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { false }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        buildUI()
        setupClientCallbacks()
        startStatusUpdates()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshDeviceStatus()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        statusTimer?.invalidate()
        statusTimer = nil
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

        // Top bar (sticky)
        buildTopBar()
        contentStack.addArrangedSubview(topBar)

        // Search bar (hidden initially)
        buildSearchBar()
        contentStack.addArrangedSubview(searchBarField)

        // Connection banner
        let connBanner = buildConnectionBanner()
        contentStack.addArrangedSubview(connBanner)
        contentStack.setCustomSpacing(8, after: connBanner)

        // Sections
        buildAllSections()

        // Bottom padding
        let bottomPad = UIView()
        bottomPad.heightAnchor.constraint(equalToConstant: 24).isActive = true
        contentStack.addArrangedSubview(bottomPad)

        // Toast label (hidden initially)
        buildToastLabel()
    }

    private func buildTopBar() {
        topBar.backgroundColor = Theme.surfaceElevated.withAlphaComponent(0.92)
        topBar.layer.borderWidth = 1 / UIScreen.main.scale
        topBar.layer.borderColor = Theme.border
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let backBtn = UIButton(type: .system)
        backBtn.setTitle("‹ " + tr("Назад", "Back"), for: .normal)
        backBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        backBtn.setTitleColor(.white, for: .normal)
        backBtn.backgroundColor = Theme.accent
        backBtn.layer.cornerRadius = 20
        backBtn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        backBtn.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        backBtn.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = tr("Настройки", "Settings")
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = Theme.textPrimary

        let searchBtn = makeIconButton(systemName: "magnifyingglass", action: #selector(toggleSearch))
        let infoBtn = makeIconButton(systemName: "info.circle", action: #selector(showInfo))

        let rightStack = UIStackView(arrangedSubviews: [searchBtn, infoBtn])
        rightStack.axis = .horizontal
        rightStack.spacing = 8
        rightStack.alignment = .center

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

    private func buildSearchBar() {
        searchBarField.placeholder = tr("Поиск по настройкам…", "Search settings…")
        searchBarField.searchBarStyle = .minimal
        searchBarField.backgroundColor = .clear
        searchBarField.backgroundImage = UIImage()
        searchBarField.delegate = self
        searchBarField.translatesAutoresizingMaskIntoConstraints = false
        searchBarField.isHidden = true
        searchBarField.alpha = 0

        // Style text field
        if let textField = searchBarField.value(forKey: "searchField") as? UITextField {
            textField.backgroundColor = Theme.surface
            textField.layer.cornerRadius = 12
            textField.layer.borderWidth = 1 / UIScreen.main.scale
            textField.layer.borderColor = Theme.border
            textField.textColor = Theme.textPrimary
            textField.font = .systemFont(ofSize: 14)
            textField.leftView?.tintColor = Theme.textTertiary
            textField.attributedPlaceholder = NSAttributedString(
                string: tr("Поиск по настройкам…", "Search settings…"),
                attributes: [.foregroundColor: Theme.textTertiary]
            )
        }

        searchBarTopConstraint = searchBarField.topAnchor.constraint(equalTo: topBar.bottomAnchor)
        NSLayoutConstraint.activate([
            searchBarTopConstraint,
            searchBarField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            searchBarField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            searchBarField.heightAnchor.constraint(equalToConstant: 44),
        ])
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
        objc_setAssociatedObject(card, "statusLabel", statusLabel, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(card, "dot", dot, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(card, "rttLabel", rttLabel, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        return card
    }

    private func buildAllSections() {
        // Section 1: Devices
        let devicesCard = makeCard()
        let devicesSection = SectionCard(card: devicesCard, title: tr("Устройства", "Devices"), rows: [
            makeDeviceRow(icon: "gamecontroller.fill", title: tr("Геймпад", "Gamepad"), subtitle: tr("Не подключен", "Not connected"), tag: 1, hasChevron: true, action: #selector(openGamepadSettings)),
            makeDeviceRow(icon: "keyboard.fill", title: tr("Клавиатура", "Keyboard"), subtitle: tr("Не подключена", "Not connected"), tag: 2, hasChevron: true, action: #selector(openKeyboardSettings)),
            makeDeviceRow(icon: "cursorarrow.click", title: tr("Мышь", "Mouse"), subtitle: tr("Не подключена", "Not connected"), tag: 3, hasChevron: true, valueBadge: mouseModeText(), action: #selector(cycleMouseMode)),
            makeRow(icon: "slider.horizontal.3", title: tr("Тест ввода / Оборудования", "Input / Hardware Test"), subtitle: nil, hasChevron: true, action: #selector(openInputTest)),
        ])
        sectionCards.append(devicesSection)
        addSectionToStack(devicesSection)

        // Section 2: Control & Gyro
        let controlCard = makeCard()
        let controlSection = SectionCard(card: controlCard, title: tr("Управление и Гиро-руль", "Control & Gyro"), rows: [
            makeSwitchRow(icon: "iphone.gen3.radiowaves.left.and.right", title: tr("Виброотклик", "Haptics"), subtitle: tr("Вибро на кнопках экрана", "Screen button haptics"), key: "tapHaptics", defaultOn: true),
            makeSwitchRow(icon: "rotate.3d", title: tr("Гиро-руль", "Gyro Steering"), subtitle: tr("Заменяет левый стик X наклоном телефона", "Replaces left stick X with phone tilt"), key: "gyroSteeringEnabled", defaultOn: false, onChange: { [weak self] _ in self?.refreshGyroRows() }),
            makeSliderRow(icon: "slider.horizontal.3", title: tr("Чувствительность", "Sensitivity"), key: "gyroSteeringSensitivity", min: 0.1, max: 3.0, step: 0.1, format: { "\($0)x" }, tag: 10),
            makeSliderRow(icon: "scope", title: tr("Мёртвая зона", "Deadzone"), key: "gyroSteeringDeadzone", min: 0, max: 0.3, step: 0.01, format: { String(format: "%.0f°", $0 * 180 / .pi) }, tag: 11),
            makeSliderRow(icon: "waveform", title: tr("Сглаживание", "Smoothing"), key: "gyroSteeringSmoothing", min: 0, max: 0.99, step: 0.01, format: { String(format: "%.0f%%", (1 - $0) * 100) }, tag: 12),
            makeRow(icon: "plus.circle", title: tr("Калибровать ноль", "Calibrate Zero"), subtitle: tr("Текущее положение телефона = прямо", "Current phone position = straight"), hasChevron: true, action: #selector(calibrateGyro)),
        ])
        sectionCards.append(controlSection)
        addSectionToStack(controlSection)

        // Section 3: Layout
        let layoutCard = makeCard()
        let layoutSection = SectionCard(card: layoutCard, title: tr("Раскладка", "Layout"), rows: [
            makeRow(icon: "pencil.and.ruler.fill", title: tr("Редактировать раскладку", "Edit Layout"), subtitle: tr("Перетаскивание, размер, прозрачность кнопок", "Drag, resize, button opacity"), hasChevron: true, action: #selector(openLayoutEditor)),
            makeDestructiveRow(icon: "arrow.counterclockwise", title: tr("Сбросить раскладку", "Reset Layout"), subtitle: tr("По умолчанию", "Default"), action: #selector(confirmResetLayout)),
        ])
        sectionCards.append(layoutSection)
        addSectionToStack(layoutSection)

        // Section 4: Network
        let networkCard = makeCard()
        let networkSection = SectionCard(card: networkCard, title: tr("Сеть", "Network"), rows: [
            makeSwitchRow(icon: "arrow.clockwise.circle", title: tr("Автоподключение", "Auto-connect"), subtitle: tr("Подключаться к последнему IP при запуске", "Connect to last IP on launch"), key: "autoConnect", defaultOn: true),
            makeBadgeRow(icon: "wifi", title: tr("Локальная сеть", "Local Network"), subtitle: tr("Доступ к устройствам в Wi-Fi", "Access to devices on Wi-Fi"), badgeText: tr("Разрешён", "Allowed"), badgeColor: .systemGreen),
            makeRow(icon: "cable.connector", title: tr("UDP порт", "UDP Port"), subtitle: "4264 (WebRTC data channel)", valueBadge: "4264"),
        ])
        sectionCards.append(networkSection)
        addSectionToStack(networkSection)

        // Section 5: Language
        let langCard = makeCard()
        let langSection = SectionCard(card: langCard, title: tr("Язык", "Language"), rows: [
            makeSelectRow(icon: "globe", title: tr("Язык интерфейса", "Interface Language"), options: AppLanguage.allCases.map { $0.title }, selected: AppLanguage.current.rawValue) { [weak self] value in
                if let lang = AppLanguage(rawValue: value) { lang.select() }
                self?.refreshLanguageRow()
            }
        ])
        sectionCards.append(langSection)
        addSectionToStack(langSection)

        // Section 6: Advanced
        let advancedCard = makeCard()
        let advancedSection = SectionCard(card: advancedCard, title: tr("Дополнительно", "Advanced"), rows: [
            makeSwitchRow(icon: "doc.text.fill", title: tr("Логирование", "Logging"), subtitle: tr("Сохранять логи для отладки", "Save logs for debugging"), key: "loggingEnabled", defaultOn: false),
            makeRow(icon: "info.circle", title: tr("Версия приложения", "App Version"), subtitle: "2.0.0 (build 42)", valueBadge: "2.0.0"),
        ])
        sectionCards.append(advancedSection)
        addSectionToStack(advancedSection)

        // Section 7: Reset
        let resetCard = makeCard()
        let resetSection = SectionCard(card: resetCard, title: tr("Сброс", "Reset"), rows: [
            makeDestructiveRow(icon: "trash.fill", title: tr("Сбросить всё", "Reset All"), subtitle: tr("Раскладка, прозрачность, назначения клавиш, настройки гиро", "Layout, opacity, key mappings, gyro settings"), action: #selector(confirmResetAll)),
        ])
        sectionCards.append(resetSection)
        addSectionToStack(resetSection)

        // Initial refresh
        refreshDeviceStatus()
        refreshGyroRows()
        refreshLanguageRow()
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
            row.isUserInteractionEnabled = true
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
        row.isUserInteractionEnabled = true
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
            row.isUserInteractionEnabled = true
        }
        return row
    }

    private func makeBadgeRow(icon: String, title: String, subtitle: String?, badgeText: String, badgeColor: UIColor) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.subtitle = subtitle
        row.badgeText = badgeText
        row.badgeColor = badgeColor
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
        row.configure()
        return row
    }

    private func makeSliderRow(icon: String, title: String, key: String, min: Float, max: Float, step: Float, format: @escaping (Float) -> String, tag: Int) -> UIView {
        let row = RowView()
        row.tag = tag
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.sliderKey = key
        row.sliderMin = min
        row.sliderMax = max
        row.sliderStep = step
        row.sliderFormat = format
        row.showsSlider = true
        row.configure()
        return row
    }

    private func makeSelectRow(icon: String, title: String, options: [String], selected: String, onChange: @escaping (String) -> Void) -> UIView {
        let row = RowView()
        row.iconImage = UIImage(systemName: icon)?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        row.iconTintColor = Theme.textTertiary
        row.title = title
        row.selectOptions = options
        row.selectSelected = selected
        row.selectOnChange = onChange
        row.showsSelect = true
        row.configure()
        return row
    }

    // MARK: - Actions

    @objc private func backTapped() { app.showConnect(autoConnect: false) }

    @objc private func toggleSearch() {
        isSearchExpanded.toggle()
        searchBarField.isHidden = false
        UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut) {
            self.searchBarField.alpha = self.isSearchExpanded ? 1 : 0
            self.searchBarField.layoutIfNeeded()
        } completion: { _ in
            if !self.isSearchExpanded { self.searchBarField.isHidden = true }
            else { self.searchBarField.becomeFirstResponder() }
        }
    }

    @objc private func showInfo() { showToast("Control4Free 2.0.0 · build 42") }

    @objc private func changeControllerTapped() {
        if let pad = app.client.wantedPad { app.client.leave(pad) }
        app.showPads()
    }

    @objc private func openGamepadSettings() { openGamepadTest() }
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
            LayoutStore.save(LayoutStore.defaults())
            InputManager.shared.setupDefaultKeyMapping()
            UserDefaults.standard.set(true, forKey: "tapHaptics")
            UserDefaults.standard.set(false, forKey: "gyroSteeringEnabled")
            UserDefaults.standard.set(1.0, forKey: "gyroSteeringSensitivity")
            UserDefaults.standard.set(0.05, forKey: "gyroSteeringDeadzone")
            UserDefaults.standard.set(0.85, forKey: "gyroSteeringSmoothing")
            UserDefaults.standard.set(0.0, forKey: "gyroSteeringZeroRoll")
            self?.refreshDeviceStatus()
            self?.refreshGyroRows()
            self?.refreshLanguageRow()
            self?.showToast(tr("Все настройки сброшены", "All settings reset"))
        })
        present(alert, animated: true)
    }

    // MARK: - Refresh

    private func refreshDeviceStatus() {
        // Connection banner
        if let connBanner = contentStack.arrangedSubviews[2] as? UIView,
           let statusLabel = objc_getAssociatedObject(connBanner, "statusLabel") as? UILabel,
           let dot = objc_getAssociatedObject(connBanner, "dot") as? UIView,
           let rttLabel = objc_getAssociatedObject(connBanner, "rttLabel") as? UILabel {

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

            if let rtt = rtt { rttLabel.text = "\(rtt) мс" } else { rttLabel.text = "—" }
        }

        // Device rows in first section
        if let devicesStack = contentStack.arrangedSubviews[3] as? UIStackView,
           let devicesCard = devicesStack.arrangedSubviews[1] as? UIView {
            updateDeviceRow(in: devicesCard, tag: 1, device: inputManager.connectedGamepad)
            updateDeviceRow(in: devicesCard, tag: 2, device: inputManager.connectedKeyboard as? GCController)
            updateDeviceRow(in: devicesCard, tag: 3, device: inputManager.connectedMouse as? GCController)
        }
    }

    private func updateDeviceRow(in card: UIView, tag: Int, device: GCController?) {
        for subview in card.subviews {
            if let stack = subview as? UIStackView {
                for row in stack.arrangedSubviews {
                    if let rowView = row as? RowView, rowView.tag == tag {
                        if let device = device {
                            rowView.subtitle = device.vendorName ?? tr("Подключен", "Connected")
                            rowView.statusDotColor = UIColor.systemGreen
                        } else {
                            rowView.subtitle = tag == 2 ? tr("Не подключена", "Not connected") : tr("Не подключен", "Not connected")
                            rowView.statusDotColor = Theme.textTertiary
                        }
                        break
                    }
                }
            }
        }
    }

    private func refreshGyroRows() {
        let enabled = inputManager.isGyroSteeringEnabled
        // Find slider rows (tags 10, 11, 12) and enable/disable
        for stack in contentStack.arrangedSubviews {
            if let sectionStack = stack as? UIStackView,
               let card = sectionStack.arrangedSubviews.last as? UIView {
                for subview in card.subviews {
                    if let rowStack = subview as? UIStackView {
                        for row in rowStack.arrangedSubviews {
                            if let rowView = row as? RowView, rowView.tag >= 10 && rowView.tag <= 12 {
                                rowView.isUserInteractionEnabled = enabled
                                rowView.alpha = enabled ? 1.0 : 0.5
                            }
                        }
                    }
                }
            }
        }
    }

    private func refreshLanguageRow() {
        for stack in contentStack.arrangedSubviews {
            if let sectionStack = stack as? UIStackView,
               let card = sectionStack.arrangedSubviews.last as? UIView {
                for subview in card.subviews {
                    if let rowStack = subview as? UIStackView {
                        for row in rowStack.arrangedSubviews {
                            if let rowView = row as? RowView, rowView.showsSelect {
                                // Update select to current language
                                break
                            }
                        }
                    }
                }
            }
        }
    }

    private func mouseModeText() -> String {
        let mode = InputManager.MouseMode(rawValue: UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter") ?? .shooter
        return mode == .shooter ? tr("Режим: Шутер (R2/L2)", "Mode: Shooter (R2/L2)") : tr("Режим: Гонки (L2/R2 на клавиатуре)", "Mode: Racing (L2/R2 on keyboard)")
    }

    // MARK: - Status Updates

    private func startStatusUpdates() {
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshDeviceStatus()
        }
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
        label.text = "  \(text)  "
        label.sizeToFit()
        UIView.animate(withDuration: 0.2, animations: { label.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.2, delay: 1.8, options: [], animations: { label.alpha = 0 }) { _ in }
        }
    }
}

// MARK: - UISearchBarDelegate

extension SettingsViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for stack in contentStack.arrangedSubviews {
            guard let sectionStack = stack as? UIStackView,
                  let titleLabel = objc_getAssociatedObject(sectionStack, "titleLabel") as? UILabel,
                  let card = sectionStack.arrangedSubviews.last as? UIView else { continue }

            var visibleCount = 0
            for subview in card.subviews {
                if let rowStack = subview as? UIStackView {
                    for row in rowStack.arrangedSubviews {
                        if let rowView = row as? RowView {
                            let match = query.isEmpty || rowView.searchableText.lowercased().contains(query)
                            rowView.isHidden = !match
                            if match { visibleCount += 1 }
                        }
                    }
                }
            }
            sectionStack.isHidden = visibleCount == 0 && !query.isEmpty
            titleLabel.isHidden = visibleCount == 0 && !query.isEmpty
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }
    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.text = ""
        searchBar.resignFirstResponder()
        searchBar(searchBar, textDidChange: "")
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
    var valueBadge: String? { didSet { badgeLabel.text = valueBadge; badgeLabel.isHidden = valueBadge == nil } }
    var valueBadgeColor: UIColor = Theme.textSecondary { didSet { badgeLabel.textColor = valueBadgeColor } }
    var badgeText: String? { didSet { badgeView.isHidden = badgeText == nil; badgeLabel.text = badgeText } }
    var badgeColor: UIColor = Theme.accent { didSet { badgeView.backgroundColor = badgeColor.withAlphaComponent(0.15); badgeLabel.textColor = badgeColor } }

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
    var sliderFormat: ((Float) -> String)?

    // Select
    var showsSelect: Bool = false { didSet { selectControl.isHidden = !showsSelect } }
    var selectOptions: [String] = []
    var selectSelected: String = ""
    var selectOnChange: ((String) -> Void)?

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
        backgroundColor = .clear

        // Icon
        iconView.contentMode = .center
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 24).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 24).isActive = true

        // Title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary

        // Subtitle
        subtitleLabel.font = .systemFont(ofSize: 12.5)
        subtitleLabel.textColor = Theme.textTertiary

        // Left stack
        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        let leftStack = UIStackView(arrangedSubviews: [iconView, textStack])
        leftStack.axis = .horizontal
        leftStack.alignment = .center
        leftStack.spacing = 12
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        // Chevron
        chevronImageView.image = UIImage(systemName: "chevron.right")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        chevronImageView.tintColor = Theme.textTertiary
        chevronImageView.isHidden = true

        // Status dot
        statusDot.layer.cornerRadius = 4
        statusDot.isHidden = true
        statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        // Badge
        badgeView.layer.cornerRadius = 10
        badgeView.layer.borderWidth = 1 / UIScreen.main.scale
        badgeView.isHidden = true
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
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

        sliderValueLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        sliderValueLabel.textColor = Theme.textPrimary
        sliderValueLabel.textAlignment = .right
        sliderValueLabel.setContentHuggingPriority(.required, for: .horizontal)
        sliderValueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        sliderStack.addArrangedSubview(slider)
        sliderStack.addArrangedSubview(sliderValueLabel)

        // Select
        selectControl.isHidden = true
        selectControl.addTarget(self, action: #selector(selectChanged), for: .valueChanged)

        // Right stack
        let rightStack = UIStackView(arrangedSubviews: [statusDot, badgeView, sliderStack, switchControl, selectControl, chevronImageView])
        rightStack.axis = .horizontal
        rightStack.alignment = .center
        rightStack.spacing = 8
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        // Main stack
        let mainStack = UIStackView(arrangedSubviews: [leftStack, rightStack])
        mainStack.axis = .horizontal
        mainStack.alignment = .center
        mainStack.distribution = .equalSpacing
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mainStack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 54),
            mainStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            mainStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            mainStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])

        // Touch feedback
        addTarget(self, action: #selector(touchDown), for: .touchDown)
        addTarget(self, action: #selector(touchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    override var isHighlighted: Bool {
        didSet {
            backgroundColor = isHighlighted ? Theme.surfaceHighlight : .clear
        }
    }

    @objc private func touchDown() { backgroundColor = Theme.surfaceHighlight }
    @objc private func touchUp() { backgroundColor = .clear }

    @objc private func switchChanged() {
        UserDefaults.standard.set(switchControl.isOn, forKey: switchKey)
        switchOnChange?(switchControl.isOn)
    }

    @objc private func sliderChanged() {
        let stepped = round((slider.value - sliderMin) / sliderStep) * sliderStep + sliderMin
        let clamped = min(max(stepped, sliderMin), sliderMax)
        if clamped != slider.value { slider.value = clamped }
        UserDefaults.standard.set(Double(clamped), forKey: sliderKey)
        sliderValueLabel.text = sliderFormat?(clamped) ?? String(format: "%.2f", clamped)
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
        selectOnChange?(selectControl.selectedValue)
    }

    // Called after init to configure dynamic parts
    func configure() {
        // Switch
        if showsSwitch {
            switchControl.isOn = UserDefaults.standard.object(forKey: switchKey) as? Bool ?? switchDefaultOn
        }

        // Slider
        if showsSlider {
            slider.minimumValue = sliderMin
            slider.maximumValue = sliderMax
            let val = Float(UserDefaults.standard.double(forKey: sliderKey))
            slider.value = val == 0 && sliderMin > 0 ? sliderMin : val
            sliderValueLabel.text = sliderFormat?(slider.value) ?? String(format: "%.2f", slider.value)
        }

        // Select
        if showsSelect {
            selectControl.options = selectOptions
            selectControl.selectedValue = selectSelected
        }
    }
}

// MARK: - CustomSwitch

private final class CustomSwitch: UIControl {
    private let track = UIView()
    private let thumb = UIView()

    var isOn: Bool = false { didSet { updateUI(animated: true) } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = .clear
        isUserInteractionEnabled = true

        track.backgroundColor = Theme.switchOff
        track.layer.cornerRadius = 13
        track.translatesAutoresizingMaskIntoConstraints = false
        addSubview(track)

        thumb.backgroundColor = .white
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

private final class CustomSlider: UIControl {
    private let track = UIView()
    private let fill = UIView()
    private let thumb = UIView()

    var minimumValue: Float = 0 { didSet { updateThumb() } }
    var maximumValue: Float = 1 { didSet { updateThumb() } }
    var value: Float = 0 { didSet { updateThumb() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = .clear

        track.backgroundColor = Theme.switchOff
        track.layer.cornerRadius = 2
        track.translatesAutoresizingMaskIntoConstraints = false
        addSubview(track)

        fill.backgroundColor = Theme.accent
        fill.layer.cornerRadius = 2
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)

        thumb.backgroundColor = .white
        thumb.layer.cornerRadius = 9
        thumb.layer.shadowColor = UIColor.black.cgColor
        thumb.layer.shadowRadius = 3
        thumb.layer.shadowOpacity = 0.4
        thumb.layer.shadowOffset = CGSize(width: 0, height: 2)
        thumb.translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumb)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 18),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 115),

            track.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            track.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            track.centerYAnchor.constraint(equalTo: centerYAnchor),
            track.heightAnchor.constraint(equalToConstant: 4),

            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),

            thumb.widthAnchor.constraint(equalToConstant: 18),
            thumb.heightAnchor.constraint(equalToConstant: 18),
            thumb.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
        addGestureRecognizer(pan)
        addTarget(self, action: #selector(touchBegan), for: .touchDown)
        addTarget(self, action: #selector(touchEnded), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        updateThumb()
    }

    @objc private func touchBegan() {
        UIView.animate(withDuration: 0.1) { self.thumb.transform = CGAffineTransform(scaleX: 1.2, y: 1.2) }
    }

    @objc private func touchEnded() {
        UIView.animate(withDuration: 0.15) { self.thumb.transform = .identity }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let location = gesture.location(in: self)
        let trackMinX = track.frame.minX
        let trackMaxX = track.frame.maxX
        let clampedX = min(max(location.x, trackMinX), trackMaxX)
        let progress = (clampedX - trackMinX) / (trackMaxX - trackMinX)
        let newValue = minimumValue + Float(progress) * (maximumValue - minimumValue)
        value = newValue
        if gesture.state == .ended || gesture.state == .cancelled {
            sendActions(for: .valueChanged)
        }
    }

    private func updateThumb() {
        let progress = (value - minimumValue) / (maximumValue - minimumValue)
        let trackWidth = track.bounds.width
        let thumbX = track.frame.minX + CGFloat(progress) * trackWidth
        fill.widthAnchor.constraint(equalToConstant: max(0, thumbX - track.frame.minX)).isActive = true
        thumb.center.x = thumbX
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateThumb()
    }
}

// MARK: - CustomSelect

private final class CustomSelect: UIControl {
    private let label = UILabel()
    private let chevron = UIImageView()
    private let button = UIButton(type: .system)

    var options: [String] = [] { didSet { updateMenu() } }
    var selectedValue: String = "" { didSet { label.text = selectedValue } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = .clear

        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = Theme.textPrimary

        chevron.image = UIImage(systemName: "chevron.up.chevron.down")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        chevron.tintColor = Theme.textTertiary

        let hStack = UIStackView(arrangedSubviews: [label, chevron])
        hStack.axis = .horizontal
        hStack.alignment = .center
        hStack.spacing = 6
        hStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hStack)

        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(showMenu), for: .touchUpInside)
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

        updateMenu()
    }

    private func updateMenu() {
        var actions: [UIAction] = []
        for opt in options {
            actions.append(UIAction(title: opt, state: opt == selectedValue ? .on : .off) { [weak self] _ in
                self?.selectedValue = opt
                self?.sendActions(for: .valueChanged)
            })
        }
        let menu = UIMenu(title: "", children: actions)
        button.menu = menu
        button.showsMenuAsPrimaryAction = true
    }

    @objc private func showMenu() { /* handled by showsMenuAsPrimaryAction */ }
}

// MARK: - Theme Extension

private extension Theme {
    static var surface: UIColor { UIColor(white: 0.08, alpha: 1) }
    static var surfaceElevated: UIColor { UIColor(white: 0.12, alpha: 1) }
    static var surfaceHighlight: UIColor { UIColor(white: 0.18, alpha: 1) }
    static var border: CGColor { UIColor(white: 1, alpha: 0.08).cgColor }
    static var textPrimary: UIColor { .white }
    static var textSecondary: UIColor { UIColor(white: 1, alpha: 0.7) }
    static var textTertiary: UIColor { UIColor(white: 1, alpha: 0.45) }
    static var switchOff: UIColor { UIColor(white: 0.25, alpha: 1) }
    static var destructive: UIColor { UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 1) }
}

// MARK: - LayoutEditorViewController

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