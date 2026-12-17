import UIKit

/// Preview screen: shows the on-screen controller, lets you press buttons for visual feedback,
/// but doesn't connect to PS4. Great for testing layout.
final class GamepadPreviewViewController: UIViewController {
    private unowned let app: AppController
    private let pad = ControllerView()
    private let hintLabel = UILabel()

    init(app: AppController) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        // Controller view (add FIRST so it's at the bottom)
        pad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pad)
        NSLayoutConstraint.activate([
            pad.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pad.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pad.topAnchor.constraint(equalTo: view.topAnchor),
            pad.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        // Back button (add AFTER pad so it's on top)
        let backButton = UIButton(type: .system)
        backButton.setTitle("← " + tr("Назад", "Back"), for: .normal)
        backButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        backButton.setTitleColor(Theme.textPrimary, for: .normal)
        backButton.backgroundColor = Theme.shade(0.35)
        backButton.layer.cornerRadius = 10
        backButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        view.addSubview(backButton)
        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            backButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
        ])

        // Title
        let title = UILabel()
        title.text = tr("Предпросмотр геймпада", "Gamepad Preview")
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = Theme.textPrimary
        title.textAlignment = .center
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
        ])

        // Hint label at bottom
        hintLabel.text = tr("Нажимайте кнопки — это только предпросмотр, на PS4 данные не уходят",
                           "Press buttons — this is preview only, no data sent to PS4")
        hintLabel.font = .systemFont(ofSize: 14)
        hintLabel.textColor = Theme.ink(0.6)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)
        NSLayoutConstraint.activate([
            hintLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            hintLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])
        view.bringSubviewToFront(hintLabel)

        // Disable edit gestures (this is preview only, not editing)
        pad.isEditing = false
        pad.lightbar.show(.on, rgb: [255, 25, 40])   // sample color, there is no PS4 here
    }

    @objc private func backTapped() { app.showConnect(autoConnect: false) }
}