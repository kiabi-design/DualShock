import UIKit

/// Root container: owns the connection and swaps between the three screens.
final class AppController: UIViewController {
    let client = PS4Client()
    private var current: UIViewController?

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
        client.disconnect()
        swap(to: ConnectViewController(app: self, autoConnect: autoConnect))
    }

    func showPads() { swap(to: PadSelectViewController(app: self)) }
    func showController() { swap(to: ControllerViewController(app: self)) }
}