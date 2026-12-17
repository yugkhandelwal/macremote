import Foundation

/// Decides from small grey pictures of an area whether what the phone waits for has happened.
struct WatchJudge {
    enum Goal: String { case change, still }
    let goal: Goal
    private var first: [UInt8]?
    private var last: [UInt8]?
    private var differing = 0
    private var moved = false
    private var quiet = 0

    /// Pictures without movement before something counts as finished: 10 seconds at one every two seconds.
    static let quietNeeded = 5

    init(goal: Goal) { self.goal = goal }

    /// Returns true once, when it has happened.
    mutating func add(_ picture: [UInt8]) -> Bool {
        defer { last = picture }
        guard let first, let last else {
            self.first = picture
            return false
        }
        switch goal {
        case .change:
            // Twice in a row, so a passing flicker or a blinking cursor doesn't count.
            differing = Self.differ(picture, first) ? differing + 1 : 0
            return differing == 2
        case .still:
            // Only something seen moving can stop.
            if Self.differ(picture, last) { moved = true; quiet = 0 } else { quiet += 1 }
            return moved && quiet == Self.quietNeeded
        }
    }

    /// Whether at least one point in 250 changed clearly. Less than that is noise from compression and shading.
    static func differ(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return true }
        var changed = 0
        for index in a.indices where abs(Int(a[index]) - Int(b[index])) > 24 { changed += 1 }
        return changed * 250 >= max(a.count, 1)
    }
}
