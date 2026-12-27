import SwiftUI
import UIKit

final class PlannerUIScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        true
    }
}

/// Lightweight non-reactive scroll position mirror so Today-pill drag-to-drop reads live contentOffset.y with zero SwiftUI re-renders.
final class PlannerScrollMetrics {
    var contentOffsetY: CGFloat = 0
    var globalTopY: CGFloat = 0
}

/// Native UIScrollView + UIPinchGestureRecognizer host for the 24-hour Day Planner.
/// Provides photo-style pinch-to-zoom anchored to the exact 2-finger midpoint,
/// configurable top/bottom content insets, and reliable UIScrollViewDelegate hooks for 5s auto-snap.
struct PlannerZoomScrollView<Content: View>: UIViewRepresentable {
    @Binding var hourHeight: CGFloat
    let minHourHeight: CGFloat
    let maxHourHeight: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat
    let snapTrigger: Int
    let isInteractionBlocked: Bool
    let isLongPressEnabled: Bool
    let scrollMetrics: PlannerScrollMetrics?
    let onUserInteractionEnded: () -> Void
    let onUserInteractionBegan: () -> Void
    let onLongPressBegan: (CGPoint, CGFloat) -> Void
    let onLongPressChanged: (CGPoint, CGFloat) -> Void
    let onLongPressEnded: (CGPoint, CGFloat) -> Void
    @ViewBuilder let content: () -> Content

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = PlannerUIScrollView()
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
        scrollView.delegate = context.coordinator

        let host = UIHostingController(rootView: content())
        if #available(iOS 16.4, *) {
            host.safeAreaRegions = []
        }
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = true
        scrollView.addSubview(host.view)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator
        scrollView.addGestureRecognizer(pinch)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.26
        longPress.allowableMovement = 8
        longPress.cancelsTouchesInView = true
        longPress.delegate = context.coordinator
        scrollView.addGestureRecognizer(longPress)

        context.coordinator.scrollView = scrollView
        context.coordinator.hostingController = host
        context.coordinator.pinchRecognizer = pinch
        context.coordinator.longPressRecognizer = longPress
        context.coordinator.lastSnapTrigger = snapTrigger

        // Layout initial content and snap current hour to top
        DispatchQueue.main.async {
            context.coordinator.layoutHostedContent()
            context.coordinator.snapCurrentHourToTop(animated: false)
        }

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.parent = self
        uiView.isScrollEnabled = !isInteractionBlocked && !context.coordinator.isPinching && !context.coordinator.isLongPressing
        context.coordinator.longPressRecognizer?.isEnabled = isLongPressEnabled
        let desiredInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
        if uiView.contentInset != desiredInset {
            uiView.contentInset = desiredInset
        }
        context.coordinator.hostingController?.rootView = content()
        context.coordinator.layoutHostedContent()

        if context.coordinator.lastSnapTrigger != snapTrigger {
            context.coordinator.lastSnapTrigger = snapTrigger
            DispatchQueue.main.async {
                context.coordinator.layoutHostedContent()
                context.coordinator.snapCurrentHourToTop(animated: true)
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: PlannerZoomScrollView
        weak var scrollView: UIScrollView?
        var hostingController: UIHostingController<Content>?
        weak var pinchRecognizer: UIPinchGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        var lastSnapTrigger: Int = 0
        var isPinching: Bool = false
        var isLongPressing: Bool = false
        private var longPressStartPoint: CGPoint = .zero

        // Pinch anchor state
        private var pinchStartHourH: CGFloat = 54
        private var pinchAnchorMinutes: CGFloat = 0
        private var pinchFingerViewportY: CGFloat = 0

        init(parent: PlannerZoomScrollView) {
            self.parent = parent
        }

        func layoutHostedContent() {
            guard let sv = scrollView, let hostView = hostingController?.view else { return }
            let width = sv.bounds.width
            guard width > 10 else { return }
            let totalH = 24 * parent.hourHeight + 1
            if abs(hostView.frame.width - width) > 0.5 || abs(hostView.frame.height - totalH) > 0.5 {
                hostView.frame = CGRect(x: 0, y: 0, width: width, height: totalH)
                sv.contentSize = CGSize(width: width, height: totalH)
            }
        }

        func clampedOffsetY(_ rawY: CGFloat) -> CGFloat {
            guard let sv = scrollView else { return rawY }
            let minY = -sv.contentInset.top
            let maxY = max(minY, sv.contentSize.height + sv.contentInset.bottom - sv.bounds.height)
            return min(maxY, max(minY, rawY))
        }

        func snapCurrentHourToTop(animated: Bool) {
            guard let sv = scrollView, sv.bounds.height > 20, !parent.isInteractionBlocked else { return }
            let curHour = Calendar.current.component(.hour, from: Date())
            // With contentInset.top == topInset (42pt when Today toggle shown, 28pt otherwise),
            // contentOffset.y == hourY - topInset aligns hourY cleanly below the Today toggle
            let desiredY = CGFloat(curHour) * parent.hourHeight - parent.topInset
            let targetY = clampedOffsetY(desiredY)
            if abs(sv.contentOffset.y - targetY) < 1.0 { return }
            sv.setContentOffset(CGPoint(x: 0, y: targetY), animated: animated)
            parent.scrollMetrics?.contentOffsetY = targetY
        }

        // MARK: - Native Photo-Style Anchored Pinch-to-Zoom

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let sv = scrollView else { return }

            switch gesture.state {
            case .began:
                isPinching = true
                sv.isScrollEnabled = false
                parent.onUserInteractionBegan()
                pinchStartHourH = parent.hourHeight
                // Finger midpoint relative to visible scroll viewport (0 = top edge of container)
                let locInContent = gesture.location(in: sv)
                pinchFingerViewportY = locInContent.y - sv.contentOffset.y
                // Exact timeline minute under the 2-finger midpoint
                pinchAnchorMinutes = max(0, min(1440, (locInContent.y / max(1, pinchStartHourH)) * 60.0))

            case .changed:
                let nextH = min(parent.maxHourHeight, max(parent.minHourHeight, pinchStartHourH * gesture.scale))
                guard abs(nextH - parent.hourHeight) > 0.05 else { return }

                // Update hourHeight & resize content immediately
                parent.hourHeight = nextH
                let totalH = 24 * nextH + 1
                if let hostView = hostingController?.view {
                    hostView.frame = CGRect(x: 0, y: 0, width: sv.bounds.width, height: totalH)
                }
                sv.contentSize = CGSize(width: sv.bounds.width, height: totalH)

                // Keep the exact anchored minute stationary under the pinch midpoint;
                // clamps smoothly when top 00:00 or bottom 00:00 touches its 28pt edge
                let newAnchorContentY = (pinchAnchorMinutes / 60.0) * nextH
                let desiredOffsetY = newAnchorContentY - pinchFingerViewportY
                sv.contentOffset = CGPoint(x: 0, y: clampedOffsetY(desiredOffsetY))

            case .ended, .cancelled, .failed:
                isPinching = false
                sv.isScrollEnabled = !parent.isInteractionBlocked
                parent.onUserInteractionEnded()

            default:
                break
            }
        }

        // MARK: - Native Long-Press (Single Drag, Group Drag, Multi-Select & 30-min Block Creation)
        // Lives natively on UIScrollView so normal swipes on empty space OR over blocks scroll at 120fps with zero conflict.

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard let sv = scrollView, !isPinching else { return }
            let pt = gesture.location(in: sv)

            switch gesture.state {
            case .began:
                isLongPressing = true
                sv.isScrollEnabled = false
                longPressStartPoint = pt
                parent.onUserInteractionBegan()
                parent.onLongPressBegan(pt, sv.bounds.width)

            case .changed:
                guard isLongPressing else { return }
                parent.onLongPressChanged(pt, pt.y - longPressStartPoint.y)

            case .ended, .cancelled, .failed:
                guard isLongPressing else { return }
                let dy = pt.y - longPressStartPoint.y
                isLongPressing = false
                sv.isScrollEnabled = !parent.isInteractionBlocked && !isPinching
                parent.onLongPressEnded(pt, dy)
                parent.onUserInteractionEnded()

            default:
                break
            }
        }

        // MARK: - UIScrollViewDelegate (Reliable 5s Auto-Snap Detection)

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            parent.scrollMetrics?.contentOffsetY = scrollView.contentOffset.y
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            parent.onUserInteractionBegan()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {
                parent.onUserInteractionEnded()
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            parent.onUserInteractionEnded()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === pinchRecognizer && otherGestureRecognizer === scrollView?.panGestureRecognizer {
                return false
            }
            if gestureRecognizer === longPressRecognizer && otherGestureRecognizer === scrollView?.panGestureRecognizer {
                return true
            }
            return true
        }
    }
}
