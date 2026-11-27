import UIKit

final class GameViewController: UIViewController {
    override func loadView() {
        view = GameView()
    }

    override var prefersStatusBarHidden: Bool { true }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }

    func pauseGame() {
        (view as? GameView)?.pauseForScene()
    }

    func resumeGameIfNeeded() {
        (view as? GameView)?.resumeFromScene()
    }
}
