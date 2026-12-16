import UIKit

/// Root container: owns the connection and swaps between the three screens.
final class AppController: UIViewController {
    let client = PS4Client()
    private var current: UIViewController?
    /// The running game screen while Settings are open on top of it: the PS4 connection stays alive.
    private var suspendedGame: ControllerViewController?

    /// The root controller decides the orientation for the whole app, so it must forward to the visible screen:
    /// menus and settings are portrait only, the gamepad screen is landscape only.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        current?.supportedInterfaceOrientations ?? .portrait
    }
    override var shouldAutorotate: Bool { true }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        showConnect()
    }

    func swap(to vc: UIViewController) {
        client.clearHandlers()
        if let old = current {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(vc)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(vc.view)
        vc.didMove(toParent: self)
        current = vc
        updateOrientation()
    }

    /// Rotates the interface to whatever the newly shown screen allows.
    private func updateOrientation() {
        let mask = supportedInterfaceOrientations
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        } else {
            let now = view.window?.windowScene?.interfaceOrientation ?? .portrait
            let nowMask = UIInterfaceOrientationMask(rawValue: 1 << now.rawValue)
            guard !mask.contains(nowMask) else { return }
            let target: UIInterfaceOrientation = mask.contains(.portrait) ? .portrait : .landscapeRight
            UIDevice.current.setValue(target.rawValue, forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    func showConnect(autoConnect: Bool = true) {
        suspendedGame = nil
        client.disconnect()
        swap(to: ConnectViewController(app: self, autoConnect: autoConnect))
    }

    func showPads() {
        suspendedGame = nil
        swap(to: PadSelectViewController(app: self))
    }

    func showController() {
        suspendedGame = nil
        swap(to: ControllerViewController(app: self))
    }

    /// Opens the full Settings from inside a game WITHOUT touching the PS4 connection (no disconnect, no re-claim).
    func openSettingsFromGame() {
        guard let game = current as? ControllerViewController else { return }
        game.gameWillSuspend()
        suspendedGame = game
        swap(to: SettingsViewController.makeHost(app: self, returnToGame: true))
    }

    /// Back from the in-game Settings to the very same game screen.
    func returnToGame() {
        guard let game = suspendedGame else { showConnect(autoConnect: false); return }
        suspendedGame = nil
        swap(to: game)
        game.gameDidResume()
    }
}