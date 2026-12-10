import UIKit

private let hostKey = "ps4host"

final class ConnectViewController: UIViewController, UITextFieldDelegate {
    private unowned let app: AppController
    private let autoConnect: Bool
    private let hostField = UITextField()
    private let statusLabel = UILabel()
    private let connectButton = UIButton(type: .system)
    private let findButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let settingsButton = UIButton(type: .system)
    private let previewButton = UIButton(type: .system)

    init(app: AppController, autoConnect: Bool) {
        self.app = app
        self.autoConnect = autoConnect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        build()
        if let saved = UserDefaults.standard.string(forKey: hostKey), !saved.isEmpty {
            hostField.text = saved
            if autoConnect { connect(to: saved) }
        }
    }

    private func build() {
        // Top bar with Settings and Preview buttons
        let topBar = UIView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        func topButton(_ title: String, _ action: Selector) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            b.setTitleColor(.white, for: .normal)
            b.setTitleColor(UIColor(white: 1, alpha: 0.35), for: .highlighted)
            b.backgroundColor = UIColor(white: 1, alpha: 0.1)
            b.layer.cornerRadius = 10
            b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
            b.addTarget(self, action: action, for: .touchUpInside)
            return b
        }

        settingsButton.setTitle("⚙ " + tr("Настройки", "Settings"), for: .normal)
        settingsButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        settingsButton.setTitleColor(.white, for: .normal)
        settingsButton.setTitleColor(UIColor(white: 1, alpha: 0.35), for: .highlighted)
        settingsButton.backgroundColor = UIColor(white: 1, alpha: 0.1)
        settingsButton.layer.cornerRadius = 10
        settingsButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.addTarget(self, action: #selector(settingsTapped), for: .touchUpInside)
        topBar.addSubview(settingsButton)

        previewButton.setTitle(tr("Геймпад", "Gamepad") + " 🎮", for: .normal)
        previewButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        previewButton.setTitleColor(.white, for: .normal)
        previewButton.setTitleColor(UIColor(white: 1, alpha: 0.35), for: .highlighted)
        previewButton.backgroundColor = UIColor(white: 1, alpha: 0.1)
        previewButton.layer.cornerRadius = 10
        previewButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        previewButton.translatesAutoresizingMaskIntoConstraints = false
        previewButton.addTarget(self, action: #selector(previewTapped), for: .touchUpInside)
        topBar.addSubview(previewButton)

        let title = UILabel()
        title.text = "Control4Free"
        title.font = .systemFont(ofSize: 30, weight: .bold)
        title.textColor = .white
        title.textAlignment = .center

        let hint = UILabel()
        hint.text = tr("Введите IP-адрес PS4 (его показывает приложение Control4Free на консоли) или найдите её автоматически.",
                       "Enter the PS4's IP address (shown by the Control4Free app on the console) or let the app find it.")
        hint.font = .systemFont(ofSize: 15)
        hint.textColor = UIColor(white: 1, alpha: 0.7)
        hint.numberOfLines = 0
        hint.textAlignment = .center

        hostField.placeholder = "192.168.1.20"
        hostField.keyboardType = .numbersAndPunctuation
        hostField.autocorrectionType = .no
        hostField.autocapitalizationType = .none
        hostField.returnKeyType = .go
        hostField.clearButtonMode = .whileEditing
        hostField.borderStyle = .roundedRect
        hostField.textAlignment = .center
        hostField.font = .monospacedDigitSystemFont(ofSize: 20, weight: .regular)
        hostField.delegate = self
        hostField.heightAnchor.constraint(equalToConstant: 48).isActive = true

        connectButton.setTitle(tr("Подключиться", "Connect"), for: .normal)
        Theme.style(connectButton, filled: true)
        connectButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        connectButton.addTarget(self, action: #selector(connectTapped), for: .touchUpInside)

        findButton.setTitle(tr("Найти PS4 в сети", "Find my PS4"), for: .normal)
        Theme.style(findButton, filled: false)
        findButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        findButton.addTarget(self, action: #selector(findTapped), for: .touchUpInside)

        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = Theme.warning
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center

        spinner.color = .white
        spinner.hidesWhenStopped = true

        let stack = UIStackView(arrangedSubviews: [title, hint, hostField, connectButton, findButton, spinner, statusLabel])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(container)
        container.addSubview(stack)

        let guide = view.safeAreaLayoutGuide
        let preferredWidth = stack.widthAnchor.constraint(equalToConstant: 420)
        preferredWidth.priority = UILayoutPriority(750)

        NSLayoutConstraint.activate([
            // Top bar
            topBar.topAnchor.constraint(equalTo: guide.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 50),

            settingsButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            settingsButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            previewButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),
            previewButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            // Scroll view
            scroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: guide.bottomAnchor),

            container.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            container.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            container.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),

            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),
            preferredWidth,
        ])
    }

    @objc private func settingsTapped() {
        let vc = SettingsViewController(app: app)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        app.swap(to: nav)
    }

    @objc private func previewTapped() {
        let vc = GamepadPreviewViewController(app: app)
        app.swap(to: vc)
    }

    @objc private func connectTapped() {
        view.endEditing(true)
        guard let host = normalize(hostField.text ?? "") else {
            statusLabel.textColor = Theme.warning
            statusLabel.text = tr("Нужен IP-адрес вида 192.168.1.20. PS4 не принимает имена, только IP.",
                                  "Enter an IP address like 192.168.1.20. The PS4 only accepts an IP, not a name.")
            return
        }
        connect(to: host)
    }

    @objc private func findTapped() {
        view.endEditing(true)
        statusLabel.textColor = UIColor(white: 1, alpha: 0.8)
        statusLabel.text = tr("Ищу PS4… Если iOS спросит про локальную сеть, нажмите «Разрешить» и запустите поиск ещё раз.",
                              "Looking for your PS4… If iOS asks about the local network, tap Allow and search again.")
        spinner.startAnimating()
        findButton.isEnabled = false
        Discovery.scan { [weak self] host in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.findButton.isEnabled = true
            if let host = host {
                self.hostField.text = host
                self.connect(to: host)
            } else {
                self.statusLabel.textColor = Theme.warning
                self.statusLabel.text = tr("PS4 не найдена. Проверьте, что Control4Free запущен на консоли, а телефон в той же Wi-Fi сети, или введите адрес вручную.",
                                           "No PS4 found. Make sure Control4Free is running on the console and the phone is on the same Wi-Fi, or type the address.")
            }
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        connectTapped()
        return true
    }

    /// Accepts "192.168.1.20", "192.168.1.20:4264" or "http://192.168.1.20:4264/" and returns "ip:port".
    private func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["http://", "https://"] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        if let slash = text.firstIndex(of: "/") { text = String(text[..<slash]) }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { String($0) }
        guard parts.count >= 1, parts.count <= 2 else { return nil }
        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        for octet in octets {
            guard octet.count <= 3, let n = Int(octet), n >= 0, n <= 255 else { return nil }
        }
        let port = parts.count == 2 ? parts[1] : String(Discovery.port)
        guard let number = Int(port), number > 0, number < 65536 else { return nil }
        return "\(parts[0]):\(number)"
    }

    private func connect(to host: String) {
        UserDefaults.standard.set(host, forKey: hostKey)
        statusLabel.textColor = UIColor(white: 1, alpha: 0.8)
        statusLabel.text = tr("Подключаюсь к \(host)…", "Connecting to \(host)…")
        spinner.startAnimating()
        connectButton.isEnabled = false
        app.client.onState = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .connected:
                self.app.showPads()
            case .failed(let message):
                self.spinner.stopAnimating()
                self.connectButton.isEnabled = true
                self.statusLabel.textColor = Theme.warning
                self.statusLabel.text = message
            default:
                break
            }
        }
        app.client.connect(host: host)
    }
}
