import UIKit

/// Settings screen: edit the on-screen controller layout without connecting to PS4.
final class SettingsViewController: UIViewController {
    private unowned let app: AppController
    private let pad = ControllerView()
    private let editBar = UIView()
    private let nameLabel = UILabel()
    private let slider = UISlider()
    private let opacitySlider = UISlider()
    private var barTop: NSLayoutConstraint!
    private var barBottom: NSLayoutConstraint!
    private var removeButton: UIButton?
    private var addControl: UIButton?

    init(app: AppController) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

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
        backButton.setTitleColor(.white, for: .normal)
        backButton.backgroundColor = UIColor(white: 0, alpha: 0.35)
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
        title.text = tr("Настройка раскладки", "Layout Settings")
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = .white
        title.textAlignment = .center
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
        ])

        buildEditBar()

        pad.onSelection = { [weak self] kind in self?.selectionChanged(kind) }
        pad.onLayoutChange = { LayoutStore.save($0) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setEditing(true)
    }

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

        let row = UIStackView(arrangedSubviews: [done, add, reset, flip, nameLabel, slider, opacityLabel, opacitySlider, remove])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        editBar.addSubview(row)
        view.addSubview(editBar)

        let guide = view.safeAreaLayoutGuide
        barTop = editBar.topAnchor.constraint(equalTo: guide.topAnchor, constant: 50)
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

    @objc private func backTapped() { app.showConnect(autoConnect: false) }
    @objc private func doneTapped() { setEditing(false); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.setEditing(true) } }

    @objc private func flipTapped() {
        let toTop = barBottom.isActive
        barBottom.isActive = !toTop
        barTop.isActive = toTop
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    @objc private func sliderChanged() { pad.setSelectedScale(CGFloat(slider.value)) }
    @objc private func sliderDone() { pad.commitLayout() }

    @objc private func opacityChanged() {
        pad.setSelectedOpacity(CGFloat(opacitySlider.value))
    }

    @objc private func removeTapped() {
        pad.hideSelected()
        updateAddEnabled()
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