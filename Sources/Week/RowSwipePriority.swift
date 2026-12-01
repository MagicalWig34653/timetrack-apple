#if os(iOS)
import SwiftUI
import UIKit

/// EA9B6098: the week pages are a horizontal paging scroll view that contains the day lists. A horizontal drag on a booking row is
/// claimed by the pager (the week turns) before the list's own swipe actions ("Stornieren", "Bearbeiten") can begin. This makes the
/// pager wait for the list's swipe-actions recognizer: it begins on rows that have swipe actions and fails everywhere else
/// (strip, headers, summary card, empty days), so those areas keep turning the week.
///
/// Place it inside the list (for example as a row background) so that its view has the list's collection view among its ancestors.
struct RowSwipePriority: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.install() }

    final class Probe: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            install()
        }

        func install() {
            guard window != nil else { return }
            // The list's collection view, then the next scroll view outwards: the pager.
            var chain = sequence(first: superview, next: { $0?.superview }).compactMap { $0 }
            guard let list = chain.first(where: { $0 is UICollectionView }) as? UICollectionView else { return }
            chain = Array(chain.drop(while: { $0 !== list }).dropFirst())
            guard let pager = chain.first(where: { $0 is UIScrollView }) as? UIScrollView else { return }
            for recognizer in list.gestureRecognizers ?? [] where Self.isSwipeActions(recognizer) {
                pager.panGestureRecognizer.require(toFail: recognizer)
            }
        }

        /// UIKit's own swipe-actions pan recognizer (a private subclass; matched by name, so a rename only loses this priority).
        private static func isSwipeActions(_ recognizer: UIGestureRecognizer) -> Bool {
            recognizer is UIPanGestureRecognizer && String(describing: type(of: recognizer)).localizedCaseInsensitiveContains("swipe")
        }
    }
}
#endif
