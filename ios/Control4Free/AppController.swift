import UIKit

/// Root container: owns the connection and swaps between the three screens.
final class AppController: UIViewController {
    let client = PS4Client()
    private var current: UIViewController?

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        showConnect()
    }

    private func swap(to vc: UIViewController) {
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
    }

    func showConnect(autoConnect: Bool = true) {
        client.disconnect()
        swap(to: ConnectViewController(app: self, autoConnect: autoConnect))
    }

    func showPads() { swap(to: PadSelectViewController(app: self)) }
    func showController() { swap(to: ControllerViewController(app: self)) }
}
