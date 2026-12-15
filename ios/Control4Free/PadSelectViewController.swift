import UIKit

final class PadSelectViewController: UIViewController {
    private unowned let app: AppController
    private var buttons: [UIButton] = []
    private let message = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    init(app: AppController) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let title = UILabel()
        title.text = tr("Выберите контроллер", "Choose a controller")
        title.font = .systemFont(ofSize: 26, weight: .bold)
        title.textColor = Theme.textPrimary
        title.textAlignment = .center

        for i in 0..<4 {
            let b = UIButton(type: .system)
            b.tag = i
            Theme.style(b, filled: false)
            b.titleLabel?.numberOfLines = 0
            b.titleLabel?.textAlignment = .center
            b.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
            b.addTarget(self, action: #selector(padTapped(_:)), for: .touchUpInside)
            b.heightAnchor.constraint(equalToConstant: 110).isActive = true
            buttons.append(b)
        }
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 12

        message.font = .systemFont(ofSize: 14)
        message.textColor = Theme.warning
        message.numberOfLines = 0
        message.textAlignment = .center

        let back = UIButton(type: .system)
        back.setTitle(tr("Отключиться", "Disconnect"), for: .normal)
        Theme.style(back, filled: false)
        back.heightAnchor.constraint(equalToConstant: 44).isActive = true
        back.widthAnchor.constraint(equalToConstant: 200).isActive = true
        back.addTarget(self, action: #selector(backTapped), for: .touchUpInside)

        spinner.color = Theme.textPrimary
        spinner.hidesWhenStopped = true

        let stack = UIStackView(arrangedSubviews: [title, row, spinner, message, back])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -24),
            row.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])

        app.client.onStatus = { [weak self] _ in self?.refresh() }
        app.client.onState = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .reconnecting:
                self.message.text = tr("Переподключение к PS4…", "Reconnecting to the PS4…")
            case .connected:
                self.message.text = nil
            default:
                break
            }
        }
        refresh()
    }

    private func describe(_ info: PadInfo) -> String {
        if info.clients == 1 && !info.mine { return tr("Занят на другом устройстве", "In use on another device") }
        switch info.state {
        case "free": return tr("Свободен", "Free")
        case "connecting": return tr("Создаётся…", "Being created…")
        case "select": return tr("Ждёт выбора пользователя", "Waiting for a user")
        case "ready": return info.user.isEmpty ? tr("Готов", "Ready") : info.user
        case "paused": return tr("Пауза", "Paused")
        case "error": return tr("Ошибка", "Error")
        default: return info.state
        }
    }

    private func refresh() {
        for (i, b) in buttons.enumerated() {
            let info = app.client.pads.first(where: { $0.pad == i })
            let name = info?.name ?? "Controller \(i + 1)"
            let detail = info.map { describe($0) } ?? "…"
            b.setTitle("\(name)\n\(detail)", for: .normal)
            b.isEnabled = info.map { !($0.clients == 1 && !$0.mine) } ?? false
        }
    }

    @objc private func padTapped(_ sender: UIButton) {
        message.textColor = Theme.ink(0.8)
        message.text = tr("Создаю контроллер на PS4… это может занять до 20 секунд.",
                          "Creating the controller on the PS4… this can take up to 20 seconds.")
        spinner.startAnimating()
        buttons.forEach { $0.isEnabled = false }
        app.client.claim(sender.tag) { [weak self] error in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            if let error = error {
                self.message.textColor = Theme.warning
                self.message.text = error
                self.refresh()
            } else {
                self.app.showController()
            }
        }
    }

    @objc private func backTapped() { app.showConnect(autoConnect: false) }
}
