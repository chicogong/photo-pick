import Foundation

extension ReviewAction {
    /// macOS arrows can have both the numeric-pad and function flags.
    static func arrow(keyCode: UInt16) -> Self? {
        switch keyCode {
        case 123, 126: return .previous
        case 124, 125: return .next
        default: return nil
        }
    }

    static func horizontalSwipe(x: Double, y: Double) -> Self? {
        guard abs(x) > 48 && abs(x) > abs(y) * 1.3 else { return nil }
        return x < 0 ? .next : .previous
    }
}

/// Fire at the threshold, then disarm until a fresh finger-down event.
struct PageGesture {
    private var origin: UUID?
    private var x = 0.0
    private var y = 0.0
    private(set) var gridProgress = 0.0

    mutating func begin(_ generation: UUID) {
        self = PageGesture()
        origin = generation
    }

    mutating func move(dx: Double, dy: Double, generation: UUID) -> ReviewAction? {
        guard origin == generation else { self = PageGesture(); return nil }
        x += dx
        y += dy
        let vertical = abs(y) > abs(x) * 1.3
        gridProgress = vertical ? min(1, max(0, y / 64)) : 0
        if vertical, y < -64 { self = PageGesture(); return nil }
        if gridProgress > 0 { return nil }
        guard let action = ReviewAction.horizontalSwipe(x: x, y: y) else { return nil }
        self = PageGesture()
        return action
    }

    mutating func end(generation: UUID) -> ReviewAction? {
        defer { self = PageGesture() }
        return origin == generation && gridProgress >= 1 ? .grid : nil
    }
}

struct WheelTurn {
    private var lastTime = -Double.infinity
    mutating func turn(down: Double, time: Double) -> ReviewAction? {
        guard down != 0, time - lastTime >= 0.12 else { return nil }
        lastTime = time
        return down > 0 ? .next : .previous
    }
}

/// A click must begin and end on the same photo. Even an out-and-back drag
/// must never turn into a mark.
struct ReviewPress {
    let token: UUID
    let secondary: Bool
    let canMark: Bool
    let start: Double
    var dragged = false

    func release(on generation: UUID, secondary: Bool, canMark: Bool,
                 time: Double, dx: Double, dy: Double) -> ReviewAction? {
        guard token == generation, self.secondary == secondary, time >= start else { return nil }
        if dragged || hypot(dx, dy) > 6 {
            return secondary ? nil : ReviewAction.horizontalSwipe(x: dx, y: dy)
        }
        guard time - start < 0.7 else { return nil }
        return secondary ? .next : (self.canMark && canMark ? .mark : nil)
    }
}

/// Existing cursor keys and the original string format survive upgrades.
final class Bookmarks {
    private let defaults: UserDefaults
    private var cache: [String: Bookmark] = [:]

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    subscript(source: String) -> Bookmark? {
        if let value = cache[source] { return value }
        let key = "cursor." + source
        let value = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Bookmark.self, from: $0) }
            ?? defaults.string(forKey: key).map { Bookmark(id: $0, index: 0, completed: false) }
        cache[source] = value
        return value
    }

    func save(_ value: Bookmark, in source: String) {
        guard self[source] != value, let data = try? JSONEncoder().encode(value) else { return }
        cache[source] = value
        defaults.set(data, forKey: "cursor." + source)
    }
}
