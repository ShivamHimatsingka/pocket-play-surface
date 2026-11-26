import SwiftUI
import UIKit

/// One finger's state at a moment in time.
struct TouchSample {
    let id: Int
    let location: CGPoint
    /// Contact radius in points (iPhones have no pressure sensor).
    let radius: CGFloat
    /// 0…1 where hardware reports force (some iPads / Apple Pencil); 0 otherwise.
    let force: CGFloat
}

enum TouchIDs {
    private static var counter = 0
    static func next() -> Int { counter += 1; return counter }
}

/// A UIKit view that tracks every finger independently (true 10-finger multi-touch)
/// with no gesture-recogniser delays.
final class TouchView: UIView {
    var onBegan: ((TouchSample) -> Void)?
    var onMoved: ((TouchSample) -> Void)?
    var onEnded: ((TouchSample) -> Void)?
    private var ids: [ObjectIdentifier: Int] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func sample(_ t: UITouch, id: Int) -> TouchSample {
        let f: CGFloat = t.maximumPossibleForce > 0 ? t.force / t.maximumPossibleForce : 0
        return TouchSample(id: id, location: t.location(in: self), radius: t.majorRadius, force: f)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let id = TouchIDs.next()
            ids[ObjectIdentifier(t)] = id
            onBegan?(sample(t, id: id))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let id = ids[ObjectIdentifier(t)] else { continue }
            onMoved?(sample(t, id: id))
        }
    }

    private func finish(_ touches: Set<UITouch>) {
        for t in touches {
            guard let id = ids.removeValue(forKey: ObjectIdentifier(t)) else { continue }
            onEnded?(sample(t, id: id))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
}

struct TouchCapture: UIViewRepresentable {
    var onBegan: (TouchSample) -> Void = { _ in }
    var onMoved: (TouchSample) -> Void = { _ in }
    var onEnded: (TouchSample) -> Void = { _ in }

    func makeUIView(context: Context) -> TouchView { TouchView() }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onBegan = onBegan
        view.onMoved = onMoved
        view.onEnded = onEnded
    }
}
