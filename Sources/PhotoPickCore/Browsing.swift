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
        guard abs(x) > 65 && abs(x) > abs(y) * 1.3 else { return nil }
        return x < 0 ? .next : .previous
    }
}

/// One horizontal turn per finger gesture. Never process inertial scroll events.
struct PageGesture {
    private var origin: UUID?
    private var x = 0.0
    private var y = 0.0

    mutating func begin(_ generation: UUID) {
        self = PageGesture()
        origin = generation
    }

    mutating func move(dx: Double, dy: Double) {
        x += dx
        y += dy
    }

    mutating func finish(_ generation: UUID) -> ReviewAction? {
        defer { self = PageGesture() }
        guard origin == generation else { return nil }
        return ReviewAction.horizontalSwipe(x: x, y: y)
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
