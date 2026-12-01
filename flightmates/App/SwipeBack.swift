import UIKit

/// Brings back the swipe-from-the-left-edge "back" gesture. UIKit turns it off when the
/// navigation bar is hidden, and every Flightmates screen hides it.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    /// Only when there's a page to go back to (never on the home screen).
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        return viewControllers.count > 1
    }

    /// The edge swipe wins over the screen's own gestures (globe spin, map pan). It fails at
    /// once for touches away from the edge, so those still work normally.
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                  shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === interactivePopGestureRecognizer
    }
}
