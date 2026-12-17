import CoreGraphics
import Foundation

/// Finds out whether macOS acts on this app's events: nudges the pointer by a point, sees whether it goes there, and
/// puts it back. A person moving the pointer at that moment proves nothing either way, so then it tries again.
struct PointerCheck {
    var location: () -> CGPoint
    var move: (CGPoint) -> Void
    var pause: (_ milliseconds: UInt32) -> Void = { usleep($0 * 1000) }

    private enum Outcome { case worked, ignored, disturbed }

    func works() -> Bool {
        var ignored = 0
        for attempt in 0..<8 {
            if attempt > 0 { pause(30) }
            switch nudge() {
            case .worked: return true
            case .ignored:
                ignored += 1
                if ignored == 2 { return false }
            case .disturbed: break
            }
        }
        return false
    }

    private func nudge() -> Outcome {
        let start = location()
        let goal = CGPoint(x: start.x + (start.x > 10 ? -1 : 1), y: start.y)
        func isAt(_ place: CGPoint, _ now: CGPoint) -> Bool { abs(now.x - place.x) < 0.5 && abs(now.y - place.y) < 0.5 }
        move(goal)
        for _ in 0..<20 {
            pause(5)
            let now = location()
            if isAt(goal, now) {
                move(start)
                return .worked
            }
            if !isAt(start, now) { return .disturbed }
        }
        return .ignored
    }
}
