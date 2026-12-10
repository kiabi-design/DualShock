import UIKit
import CoreImage
import AVFoundation

private let hostKey = "ps4host"

final class ConnectViewController: UIViewController, UITextFieldDelegate, AVCaptureMetadataOutputObjectsDelegate {
    private unowned let app: AppController
    private let autoConnect: Bool
    private let hostField = UITextField()
    private let statusLabel = UILabel()
    private let connectButton = UIButton(type: .system)
    private let findButton = UIButton(type: .system)
    private let scanQRButton = UIButton(type: .system)
    private let testButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let settingsButton = UIButton(type: .system)
    private let previewButton = UIButton(type: .system)
    private let shareQRButton = UIButton(type: .system)

    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?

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
        // Top bar with Settings, Preview and Share QR buttons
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

        shareQRButton.setTitle("📤", for: .normal)
        shareQRButton.titleLabel?.font = .systemFont(ofSize: 20)
        shareQRButton.setTitleColor(.white, for: .normal)
        shareQRButton.setTitleColor(UIColor(white: 1, alpha: 0.35), for: .highlighted)
        shareQRButton.backgroundColor = UIColor(white: 1, alpha: 0.1)
        shareQRButton.layer.cornerRadius = 10
        shareQRButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        shareQRButton.translatesAutoresizingMaskIntoConstraints = false
        shareQRButton.addTarget(self, action: #selector(shareQRTapped), for: .touchUpInside)
        topBar.addSubview(shareQRButton)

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

        scanQRButton.setTitle(tr("Сканировать QR-код на PS4", "Scan QR code on PS4") + " 📷", for: .normal)
        Theme.style(scanQRButton, filled: true)
        scanQRButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        scanQRButton.addTarget(self, action: #selector(scanQRTapped), for: .touchUpInside)

        testButton.setTitle(tr("Проверить соединение", "Test Connection") + " 🔍", for: .normal)
        Theme.style(testButton, filled: false)
        testButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        testButton.addTarget(self, action: #selector(testTapped), for: .touchUpInside)

        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = Theme.warning
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center

        spinner.color = .white
        spinner.hidesWhenStopped = true

        let stack = UIStackView(arrangedSubviews: [title, hint, hostField, connectButton, findButton, scanQRButton, testButton, spinner, statusLabel])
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

            previewButton.trailingAnchor.constraint(equalTo: shareQRButton.leadingAnchor, constant: -8),
            previewButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            shareQRButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),
            shareQRButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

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

    @objc private func shareQRTapped() {
        guard let host = hostField.text, !host.isEmpty else {
            statusLabel.textColor = Theme.warning
            statusLabel.text = tr("Сначала введите IP-адрес PS4", "Enter PS4 IP address first")
            return
        }
        showQRCode(for: host)
    }

    private func showQRCode(for host: String) {
        let normalized = normalize(host) ?? host
        let urlString = "http://\(normalized)/"
        guard let data = urlString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let outputImage = filter.outputImage else { return }
        let scale = UIScreen.main.scale * 4
        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let qrImage = UIImage(ciImage: scaledImage)

        let alert = UIAlertController(title: tr("QR-код для подключения", "QR Code for Connection"), message: urlString, preferredStyle: .alert)
        let imageView = UIImageView(image: qrImage)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        alert.view.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: alert.view.centerXAnchor),
            imageView.topAnchor.constraint(equalTo: alert.view.topAnchor, constant: 60),
            imageView.widthAnchor.constraint(equalToConstant: 200),
            imageView.heightAnchor.constraint(equalToConstant: 200),
            alert.view.heightAnchor.constraint(greaterThanOrEqualToConstant: 300),
        ])
        alert.addAction(UIAlertAction(title: tr("Готово", "Done"), style: .default))
        present(alert, animated: true)
    }

    @objc private func scanQRTapped() {
        checkCameraPermissionAndScan()
    }

    private func checkCameraPermissionAndScan() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            startQRScanner()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.startQRScanner() }
                    else {
                        self?.statusLabel.textColor = Theme.warning
                        self?.statusLabel.text = tr("Доступ к камере нужен для сканирования QR-кода", "Camera access is required to scan QR code")
                    }
                }
            }
        case .denied, .restricted:
            showCameraSettingsAlert()
        @unknown default:
            break
        }
    }

    private func startQRScanner() {
        let scannerVC = QRScannerViewController()
        scannerVC.onResult = { [weak self] result in
            guard let self = self else { return }
            self.handleScannedQRCode(result)
        }
        let nav = UINavigationController(rootViewController: scannerVC)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func handleScannedQRCode(_ string: String) {
        // The QR code contains a URL like "http://192.168.1.20:4264/"
        // Extract the host from it
        if let host = extractHostFromQRString(string) {
            hostField.text = host
            connect(to: host)
        } else {
            statusLabel.textColor = Theme.warning
            statusLabel.text = tr("QR-код не содержит адрес PS4", "QR code doesn't contain a PS4 address")
        }
    }

    private func extractHostFromQRString(_ string: String) -> String? {
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["http://", "https://"] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        if let slash = text.firstIndex(of: "/") { text = String(text[..<slash]) }
        // Validate it's an IP:port format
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

    @objc private func testTapped() {
        view.endEditing(true)
        guard let host = normalize(hostField.text ?? ""), !host.isEmpty else {
            statusLabel.textColor = Theme.warning
            statusLabel.text = tr("Введите IP-адрес PS4", "Enter PS4 IP address")
            return
        }
        statusLabel.textColor = UIColor(white: 1, alpha: 0.8)
        statusLabel.text = tr("Проверяю соединение…", "Testing connection…")
        testButton.isEnabled = false
        app.client.testConnection(host: host) { [weak self] success, message in
            guard let self = self else { return }
            self.testButton.isEnabled = true
            self.statusLabel.textColor = success ? UIColor.systemGreen : Theme.warning
            self.statusLabel.text = message
            if success {
                // Also try to get status via control channel to verify WebRTC works
                self.statusLabel.text = message + " — " + tr("Попробуйте подключиться", "Try connecting")
            }
        }
    }

    private func showCameraSettingsAlert() {
        let alert = UIAlertController(
            title: tr("Нет доступа к камере", "No Camera Access"),
            message: tr("Разрешите доступ к камере в Настройках, чтобы сканировать QR-код", "Allow camera access in Settings to scan QR codes"),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: tr("Открыть настройки", "Open Settings"), style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        present(alert, animated: true)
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

/// Full-screen QR code scanner using AVFoundation
final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onResult: ((String) -> Void)?
    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let closeButton = UIButton(type: .system)
    private let torchButton = UIButton(type: .system)
    private var isTorchOn = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupCamera()
        setupUI()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startSession()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    private func setupCamera() {
        captureSession = AVCaptureSession()
        guard let session = captureSession else { return }

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            return
        }

        if session.canAddInput(input) { session.addInput(input) }

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            output.metadataObjectTypes = [.qr]
        }

        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer?.videoGravity = .resizeAspectFill
        previewLayer?.frame = view.bounds
        if let layer = previewLayer { view.layer.addSublayer(layer) }
    }

    private func setupUI() {
        // Close button
        closeButton.setTitle(tr("Закрыть", "Close"), for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.backgroundColor = UIColor(white: 0, alpha: 0.5)
        closeButton.layer.cornerRadius = 12
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 12, left: 24, bottom: 12, right: 24)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(closeButton)

        // Torch button
        torchButton.setTitle("🔦", for: .normal)
        torchButton.titleLabel?.font = .systemFont(ofSize: 24)
        torchButton.backgroundColor = UIColor(white: 0, alpha: 0.5)
        torchButton.layer.cornerRadius = 12
        torchButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        torchButton.translatesAutoresizingMaskIntoConstraints = false
        torchButton.addTarget(self, action: #selector(torchTapped), for: .touchUpInside)
        view.addSubview(torchButton)

        // Scanning area indicator
        let scanArea = UIView()
        scanArea.translatesAutoresizingMaskIntoConstraints = false
        scanArea.layer.borderColor = UIColor.systemGreen.cgColor
        scanArea.layer.borderWidth = 2
        scanArea.layer.cornerRadius = 12
        scanArea.backgroundColor = .clear
        view.addSubview(scanArea)

        let hintLabel = UILabel()
        hintLabel.text = tr("Наведите камеру на QR-код на экране PS4", "Point camera at QR code on PS4 screen")
        hintLabel.font = .systemFont(ofSize: 15, weight: .medium)
        hintLabel.textColor = .white
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            closeButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),

            torchButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            torchButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),

            scanArea.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanArea.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            scanArea.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.7),
            scanArea.heightAnchor.constraint(equalTo: scanArea.widthAnchor),

            hintLabel.topAnchor.constraint(equalTo: scanArea.bottomAnchor, constant: 24),
            hintLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 32),
            hintLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -32),
        ])
    }

    private func startSession() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.captureSession?.startRunning()
        }
    }

    private func stopSession() {
        captureSession?.stopRunning()
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    @objc private func torchTapped() {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            isTorchOn.toggle()
            device.torchMode = isTorchOn ? .on : .off
            device.unlockForConfiguration()
        } catch {
            // Ignore torch errors
        }
    }

    // MARK: - AVCaptureMetadataOutputObjectsDelegate

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let string = object.stringValue else { return }

        // Stop scanning after first successful read
        stopSession()
        onResult?(string)
        dismiss(animated: true)
    }
}
