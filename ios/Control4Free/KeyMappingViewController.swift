import UIKit
import GameController

/// View controller for editing keyboard key mappings.
final class KeyMappingViewController: UIViewController {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var mappings: [(keyCode: String, kind: Kind)] = []
    private var allKinds: [Kind] = Kind.allCases.filter { $0 != .leftStick && $0 != .rightStick }
    private var editingKeyCode: String?

    override var prefersStatusBarHidden: Bool { false }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tr("Клавиатура", "Keyboard")
        view.backgroundColor = Theme.background

        setupTableView()
        setupNavigation()
        loadMappings()
    }

    private func setupTableView() {
        tableView.backgroundColor = Theme.background
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(KeyMappingCell.self, forCellReuseIdentifier: "cell")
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
            title: tr("Готово", "Done"),
            style: .done,
            target: self,
            action: #selector(doneTapped)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: tr("Сброс", "Reset"),
            style: .plain,
            target: self,
            action: #selector(resetTapped)
        )
    }

    private func loadMappings() {
        let mapping = InputManager.shared.getKeyMapping()
        mappings = mapping.map { ($0.key, $0.value) }
            .sorted { $0.keyCode < $1.keyCode }
        tableView.reloadData()
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    @objc private func resetTapped() {
        let alert = UIAlertController(
            title: tr("Сбросить маппинг?", "Reset key mapping?"),
            message: tr("Все назначения клавиш вернутся к стандартным.", "All key assignments will return to defaults."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("Сбросить", "Reset"), style: .destructive) { [weak self] _ in
            InputManager.shared.setupDefaultKeyMapping()
            self?.loadMappings()
        })
        present(alert, animated: true)
    }

    private func updateMapping(at index: Int, keyCode: String, newKind: Kind?) {
        if let newKind = newKind {
            InputManager.shared.setKeyMapping(keyCode, newKind)
        } else {
            InputManager.shared.setKeyMapping(keyCode, nil)
        }
        loadMappings()
    }

    private func deleteMapping(at index: Int) {
        let keyCode = mappings[index].keyCode
        InputManager.shared.setKeyMapping(keyCode, nil)
        loadMappings()
    }

    private func addMapping(keyCode: String, kind: Kind) {
        InputManager.shared.setKeyMapping(keyCode, kind)
        loadMappings()
    }
}

extension KeyMappingViewController: UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? tr("Назначенные клавиши", "Assigned Keys") : tr("Добавить назначение", "Add Mapping")
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? mappings.count : 1
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath) as! KeyMappingCell
        if indexPath.section == 0 {
            let (keyCode, kind) = mappings[indexPath.row]
            cell.configure(keyCode: keyCode, kind: kind, onChange: { [weak self] newKind in
                self?.updateMapping(at: indexPath.row, keyCode: keyCode, newKind: newKind)
            }, onDelete: { [weak self] in
                self?.deleteMapping(at: indexPath.row)
            })
        } else {
            cell.configureForAdd { [weak self] keyCode, kind in
                self?.addMapping(keyCode: keyCode, kind: kind)
            }
        }
        return cell
    }
}

extension KeyMappingViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { 56 }
}

private final class KeyMappingCell: UITableViewCell {
    private let keyLabel = UILabel()
    private let kindButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private var onChange: ((Kind?) -> Void)?
    private var onDelete: (() -> Void)?
    private var isAddCell = false
    private var addKeyField: UITextField?
    private var addKindPicker: UIPickerView?
    private var selectedKind: Kind = .cross

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = UIColor(white: 1, alpha: 0.05)
        selectionStyle = .none

        keyLabel.font = .systemFont(ofSize: 15, weight: .medium)
        keyLabel.textColor = .white
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(keyLabel)

        kindButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        kindButton.setTitleColor(Theme.accent, for: .normal)
        kindButton.contentHorizontalAlignment = .trailing
        kindButton.translatesAutoresizingMaskIntoConstraints = false
        kindButton.addTarget(self, action: #selector(kindTapped), for: .touchUpInside)
        contentView.addSubview(kindButton)

        deleteButton.setTitle("✕", for: .normal)
        deleteButton.setTitleColor(UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 1), for: .normal)
        deleteButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium)
        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)
        contentView.addSubview(deleteButton)

        NSLayoutConstraint.activate([
            keyLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            keyLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            keyLabel.widthAnchor.constraint(equalToConstant: 120),

            deleteButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            deleteButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: 30),

            kindButton.trailingAnchor.constraint(equalTo: deleteButton.leadingAnchor, constant: -8),
            kindButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            kindButton.widthAnchor.constraint(equalToConstant: 140),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        onChange = nil
        onDelete = nil
        isAddCell = false
        addKeyField?.removeFromSuperview()
        addKeyField = nil
        addKindPicker?.removeFromSuperview()
        addKindPicker = nil
        deleteButton.isHidden = false
    }

    func configure(keyCode: String, kind: Kind, onChange: @escaping (Kind?) -> Void, onDelete: @escaping () -> Void) {
        self.onChange = onChange
        self.onDelete = onDelete
        isAddCell = false
        keyLabel.text = formatKeyCode(keyCode)
        kindButton.setTitle(kind.title, for: .normal)
        deleteButton.isHidden = false
    }

    func configureForAdd(onAdd: @escaping (String, Kind) -> Void) {
        isAddCell = true
        keyLabel.text = tr("Нажмите клавишу…", "Press a key…")
        kindButton.setTitle(Kind.cross.title, for: .normal)
        deleteButton.isHidden = true

        // Start listening for key presses via GCKeyboard
        // Handler signature: (GCKeyboardInput, GCKey, GCKeyCode, Bool)
        // GCKeyCode is the USB HID usage code type
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
            guard pressed, let self = self else { return }
            let code = self.keyCodeString(keyCode)
            DispatchQueue.main.async {
                self.keyLabel.text = self.formatKeyCode(code)
                self.addKeyField?.text = code
                onAdd(code, self.selectedKind)
            }
        }
    }

    @objc private func kindTapped() {
        guard !isAddCell else { return }
        let picker = UIPickerView()
        picker.delegate = self
        picker.dataSource = self
        let alert = UIAlertController(title: tr("Выберите действие", "Choose action"), message: "\n\n\n\n\n\n\n\n", preferredStyle: .alert)
        alert.view.addSubview(picker)
        picker.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            picker.centerXAnchor.constraint(equalTo: alert.view.centerXAnchor),
            picker.topAnchor.constraint(equalTo: alert.view.topAnchor, constant: 50),
            picker.widthAnchor.constraint(equalTo: alert.view.widthAnchor, constant: -20),
            picker.heightAnchor.constraint(equalToConstant: 160),
        ])
        alert.addAction(UIAlertAction(title: tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: tr("ОК", "OK"), style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.onChange?(self.selectedKind)
        })
        alert.addAction(UIAlertAction(title: tr("Удалить", "Delete"), style: .destructive) { [weak self] _ in
            self?.onDelete?()
        })
        // Find view controller to present
        var responder: UIResponder? = self
        while let r = responder { if let vc = r as? UIViewController { vc.present(alert, animated: true); break }; responder = r.next }
    }

    @objc private func deleteTapped() { onDelete?() }

    private let allKinds: [Kind] = Kind.allCases.filter { $0 != .leftStick && $0 != .rightStick }.sorted { $0.title < $1.title }

    private func formatKeyCode(_ code: String) -> String {
        let map: [String: String] = [
            "KeyA": "A", "KeyB": "B", "KeyC": "C", "KeyD": "D", "KeyE": "E", "KeyF": "F",
            "KeyG": "G", "KeyH": "H", "KeyI": "I", "KeyJ": "J", "KeyK": "K", "KeyL": "L",
            "KeyM": "M", "KeyN": "N", "KeyO": "O", "KeyP": "P", "KeyQ": "Q", "KeyR": "R",
            "KeyS": "S", "KeyT": "T", "KeyU": "U", "KeyV": "V", "KeyW": "W", "KeyX": "X",
            "KeyY": "Y", "KeyZ": "Z",
            "Digit1": "1", "Digit2": "2", "Digit3": "3", "Digit4": "4", "Digit5": "5",
            "Digit6": "6", "Digit7": "7", "Digit8": "8", "Digit9": "9", "Digit0": "0",
            "Space": "Space", "Enter": "Enter", "Escape": "Esc", "Tab": "Tab",
            "ShiftLeft": "L-Shift", "ShiftRight": "R-Shift",
            "ControlLeft": "L-Ctrl", "ControlRight": "R-Ctrl",
            "AltLeft": "L-Alt", "AltRight": "R-Alt",
            "MetaLeft": "L-Cmd", "MetaRight": "R-Cmd",
            "ArrowUp": "↑", "ArrowDown": "↓", "ArrowLeft": "←", "ArrowRight": "→",
            "F1": "F1", "F2": "F2", "F3": "F3", "F4": "F4", "F5": "F5", "F6": "F6",
            "F7": "F7", "F8": "F8", "F9": "F9", "F10": "F10", "F11": "F11", "F12": "F12",
            "Backspace": "Backspace", "Minus": "-", "Equal": "=",
            "BracketLeft": "[", "BracketRight": "]", "Backslash": "\\",
            "Semicolon": ";", "Quote": "'", "Backquote": "`",
            "Comma": ",", "Period": ".", "Slash": "/", "CapsLock": "Caps"
        ]
        return map[code] ?? code
    }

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

extension KeyMappingCell: UIPickerViewDataSource, UIPickerViewDelegate {
    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { allKinds.count + 1 } // +1 for "None"
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        row == 0 ? tr("— Не назначено —", "— Unassigned —") : allKinds[row - 1].title
    }
    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        selectedKind = row == 0 ? .cross : allKinds[row - 1] // cross is placeholder; actual "none" handled via nil
    }
}