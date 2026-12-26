import SwiftUI

struct PlayfieldGestures: UIViewRepresentable {
    var piece: () -> Int?
    var input: (Play.Input) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let coordinator = context.coordinator
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.swipe(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tap(_:)))
        tap.delegate = coordinator
        tap.require(toFail: pan)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.field = self
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var field: PlayfieldGestures
        private var touchedPiece: Int?

        init(_ field: PlayfieldGestures) { self.field = field }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            touchedPiece = field.piece()
            return touchedPiece != nil
        }

        @objc func swipe(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .ended, let touchedPiece, field.piece() == touchedPiece else { return }
            let motion = recognizer.translation(in: recognizer.view)
            let across = abs(motion.x)
            // Match the web thresholds. A mostly downward swipe never steers.
            if motion.y >= 22 && motion.y >= across * 0.9 {
                field.input(.drop)
            } else if across >= 18 && across > abs(motion.y) {
                field.input(motion.x < 0 ? .left : .right)
            }
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let touchedPiece, field.piece() == touchedPiece else { return }
            field.input(.flip)
        }
    }
}
