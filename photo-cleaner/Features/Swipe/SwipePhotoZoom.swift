import Photos
import SwiftUI
import UIKit

/// Only the top photo owns gestures. During a pinch the card moves in window
/// coordinates above the deck, action bar and navigation bar.
struct SwipePhotoZoom: UIViewRepresentable {
    let asset: PHAsset
    let artwork: UIImage
    let onDrag: (CGSize) -> Void
    let onEnd: (CGSize, CGSize) -> Void
    let onCancel: () -> Void
    let onLift: (Bool) -> Void

    func makeUIView(context: Context) -> GestureSurface { GestureSurface(self) }

    func updateUIView(_ view: GestureSurface, context: Context) {
        view.card = self
    }

    static func dismantleUIView(_ view: GestureSurface, coordinator: ()) {
        view.lift?.removeFromSuperview()
        view.lift = nil
    }

    final class GestureSurface: UIView {
        var card: SwipePhotoZoom
        fileprivate var lift: LiftedCard?

        init(_ card: SwipePhotoZoom) {
            self.card = card
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            addGestureRecognizer(CardPan(target: self, action: #selector(drag(_:))))
            addGestureRecognizer(CardPinch(target: self, action: #selector(pinch(_:))))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        @objc private func pinch(_ gesture: CardPinch) {
            guard let window else { return }
            switch gesture.state {
            case .began, .changed:
                guard gesture.numberOfTouches == 2 else { return }
                if gesture.state == .began { interruptReturn() }
                let point = gesture.location(in: window)
                if lift == nil {
                    guard gesture.scale > 1 else { return }
                    let frame = convert(bounds, to: window)
                    lift = LiftedCard(card, in: window, frame: frame, anchor: gesture.anchor ?? point)
                    card.onLift(true)
                }
                lift?.move(to: point, scale: gesture.scale)
            case .ended, .cancelled, .failed:
                guard let lift else { return }
                card.onLift(false)
                lift.settle(in: convert(bounds, to: window)) { [weak self, weak lift] in
                    guard let self, let lift, self.lift === lift else { return }
                    lift.removeFromSuperview()
                    self.lift = nil
                }
            default:
                break
            }
        }

        /// A new swipe or pinch can start while the previous spring is settling.
        private func interruptReturn() {
            guard let lift, !lift.isUserInteractionEnabled else { return }
            lift.removeFromSuperview()
            self.lift = nil
        }

        @objc private func drag(_ gesture: CardPan) {
            // The card itself rotates and moves, so measure against a fixed view.
            let point = gesture.translation(in: window)
            let translation = CGSize(width: point.x, height: point.y)
            switch gesture.state {
            case .began, .changed:
                if gesture.state == .began { interruptReturn() }
                card.onDrag(translation)
            case .ended:
                let velocity = gesture.velocity(in: window)
                let rate = UIScrollView.DecelerationRate.normal.rawValue
                let projection = rate / (1 - rate) / 1000
                card.onEnd(translation, CGSize(
                    width: point.x + velocity.x * projection,
                    height: point.y + velocity.y * projection
                ))
            case .cancelled:
                card.onCancel()
            default:
                break
            }
        }
    }

    /// The lightweight artwork is already in memory. A snapshot includes the
    /// card's labels and corner controls as they fade away and reappear.
    fileprivate final class LiftedCard: UIView {
        private let preview: UIImageView
        private let detail = UIImageView()
        private let original: UIView?
        private let offset: CGPoint
        private var detailTask: Task<Void, Never>?

        init(_ card: SwipePhotoZoom, in window: UIWindow, frame: CGRect, anchor: CGPoint) {
            offset = CGPoint(x: frame.midX - anchor.x, y: frame.midY - anchor.y)
            preview = UIImageView(image: card.artwork)
            original = window.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero)
            super.init(frame: window.bounds)
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            preview.frame = frame
            preview.clipsToBounds = true
            preview.layer.cornerCurve = .continuous
            preview.layer.cornerRadius = DS.Radius.xl
            addSubview(preview)

            let source = CGSize(width: card.asset.pixelWidth, height: card.asset.pixelHeight)
            detail.bounds.size = CardFit.fittedSize(source, in: frame.size)
            detail.center = CGPoint(x: frame.width / 2, y: frame.height / 2)
            softenDetailEdges(in: frame.size)
            preview.addSubview(detail)
            if let original {
                original.frame = preview.bounds
                preview.addSubview(original)
            }
            window.addSubview(self)
            loadDetail(for: card.asset)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if superview == nil { detailTask?.cancel() }
        }

        func move(to point: CGPoint, scale: CGFloat) {
            let zoom = min(5, max(1, scale))
            let progress = min(1, (zoom - 1) * 4)
            // The same point of the photo stays under the moving midpoint.
            preview.center = CGPoint(x: point.x + offset.x * zoom, y: point.y + offset.y * zoom)
            preview.transform = CGAffineTransform(scaleX: zoom, y: zoom)
            backgroundColor = UIColor.black.withAlphaComponent(min(0.8, (zoom - 1) * 1.6))
            original?.alpha = 1 - progress
            detail.alpha = progress
        }

        func settle(in frame: CGRect, completion: @escaping () -> Void) {
            detailTask?.cancel()
            isUserInteractionEnabled = false
            UIView.animate(
                withDuration: UIAccessibility.isReduceMotionEnabled ? 0.16 : 0.32,
                delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.preview.transform = .identity
                self.preview.frame = frame
                self.backgroundColor = .clear
                self.original?.alpha = 1
                self.detail.alpha = 0
            } completion: { _ in completion() }
        }

        /// Keep the baked fade into the blurred margins visible under the sharper image.
        private func softenDetailEdges(in size: CGSize) {
            let bounds = detail.bounds
            let vertical = bounds.height < size.height - 1
            guard vertical || bounds.width < size.width - 1 else { return }
            let length = vertical ? bounds.height : bounds.width
            let fade = min(0.25, SwipeCardRenderer.feather / max(1, length))
            let mask = CAGradientLayer()
            mask.frame = bounds
            mask.startPoint = vertical ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0, y: 0.5)
            mask.endPoint = vertical ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 0.5)
            mask.colors = [UIColor.clear, .black, .black, .clear].map(\.cgColor)
            mask.locations = [fade / 2, fade, 1 - fade, 1 - fade / 2].map { NSNumber(value: Double($0)) }
            detail.layer.mask = mask
        }

        /// One bounded request per pinch, even for panoramas and 48 MP originals.
        private func loadDetail(for asset: PHAsset) {
            let size = detail.bounds.size
            let scale = min(
                CGFloat(asset.pixelWidth) / size.width,
                traitCollection.displayScale * 3,
                4096 / max(size.width, size.height),
                sqrt(8_000_000 / (size.width * size.height))
            )
            let pixels = CGSize(width: size.width * scale, height: size.height * scale)
            detailTask = Task { [weak self] in
                guard let image = await PhotoManager.shared.requestThumbnail(
                    for: asset, targetSize: pixels, resizeMode: .exact
                ), !Task.isCancelled else { return }
                let prepared = await image.byPreparingForDisplay()
                guard let self, !Task.isCancelled else { return }
                detail.image = prepared ?? image
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.duration = 0.15
                detail.layer.add(fade, forKey: "detailFade")
            }
        }
    }

    /// UIKit may continue a pinch with one finger. Return immediately on
    /// the first lift, without using the remaining finger as a new anchor.
    private final class CardPinch: UIPinchGestureRecognizer {
        var anchor: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if numberOfTouches == 2 { anchor = location(in: view?.window) }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesEnded(touches, with: event)
            if state == .began || state == .changed { state = .ended }
        }

        override func reset() {
            super.reset()
            anchor = nil
        }
    }

    /// A second finger disarms even an already-committed-looking drag. Allow
    /// UIKit's pinch to take over the same touch sequence, right up to lift-off.
    private final class CardPan: UIPanGestureRecognizer {
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if numberOfTouches > 1 {
                state = state == .possible ? .failed : .cancelled
            }
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
            if preventedGestureRecognizer is UIPinchGestureRecognizer { return false }
            return super.canPrevent(preventedGestureRecognizer)
        }
    }
}
