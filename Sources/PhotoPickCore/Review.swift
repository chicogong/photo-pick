import Foundation

/// The identity shown to the user must match the identity being marked.
public struct ReviewGate: Sendable {
    public private(set) var current: String?
    public private(set) var ready: String?
    public private(set) var inFlight: String?
    public init() {}
    public mutating func show(_ id: String?) { current = id; ready = nil }
    public mutating func loaded(_ id: String) { if current == id { ready = id } }
    public mutating func begin() -> String? {
        guard inFlight == nil, let id = current, ready == id else { return nil }
        inFlight = id; return id
    }
    public mutating func finish(_ id: String) { if inFlight == id { inFlight = nil } }
}

/// Only a short, unmodified press and release of Fn is an action.
public struct FnTap: Sendable {
    private var start: TimeInterval?
    public init() {}
    public mutating func down(at time: TimeInterval, otherModifiers: Bool) {
        start = otherModifiers ? nil : time
    }
    public mutating func cancel() { start = nil }
    public mutating func up(at time: TimeInterval, otherModifiers: Bool) -> Bool {
        defer { start = nil }
        guard let start, !otherModifiers else { return false }
        return time >= start && time - start <= 0.65
    }
}

public enum ReviewCursor {
    /// Iterate a lazy source; never materialize or decode the entire library.
    public static func next(count: Int, startingAt start: Int, step: Int = 1, isEligible: (Int) -> Bool) -> Int? {
        guard step == 1 || step == -1 else { return nil }
        var i = start
        while i >= 0 && i < count {
            if isEligible(i) { return i }
            i += step
        }
        return nil
    }
}

enum ManagedAlbum: String {
    case pending = "PhotoPick · 待删除"
    case temporary = "PhotoPick · 临时收藏"

    var title: String { rawValue }

    func accepts(title actual: String?, regular: Bool, editable: Bool,
                               id: String, boundID: String) -> Bool {
        actual == title && regular && editable && !boundID.isEmpty && id == boundID
    }
}

public enum ReviewAction: Equatable {
    case mark, keep, undo, previous, next, grid

    public static func swipe(x: Double, y: Double) -> ReviewAction? {
        if abs(y) > abs(x) * 1.3 {
            if y > 56 { return .grid }
            if y < -85 { return .mark }
        }
        if abs(x) > abs(y) * 1.3, abs(x) > 48 { return x < 0 ? .keep : .previous }
        return nil
    }
}

/// The arm state survives slowing down at release. Pulling back near the
/// starting position or turning sideways gives the user a way to cancel.
struct MarkPull {
    static let range: ClosedRange<Double> = 8...72
    static let defaultDistance: Double = 16
    let distance: CGFloat
    private(set) var armed = false

    init(distance: Double = Self.defaultDistance) {
        let value = distance.isFinite ? distance : Self.defaultDistance
        self.distance = CGFloat(min(Self.range.upperBound, max(Self.range.lowerBound, value)))
    }

    mutating func update(up: CGFloat, across: CGFloat, upwardSpeed: CGFloat) {
        guard up >= distance * 0.52, up > abs(across) * 1.12 else {
            armed = false
            return
        }
        if up >= distance || (up >= max(8, (distance * 0.7).rounded()) && upwardSpeed >= 520) { armed = true }
    }
}

/// A finished cursor resumes *after* its anchor, so later arrivals can still be reviewed.
public struct Bookmark: Codable, Equatable {
    public let id: String
    public let index: Int
    public let completed: Bool
    let finishedAt: Date?
    let blocks: Data?

    init(id: String, index: Int, completed: Bool, finishedAt: Date? = nil, blocks: Data? = nil) {
        self.id = id
        self.index = index
        self.completed = completed
        self.finishedAt = finishedAt
        self.blocks = blocks
    }

    public func start(resolved: Int?, count: Int) -> Int {
        if let resolved, (0..<count).contains(resolved) { return resolved + (completed ? 1 : 0) }
        return min(max(0, index), max(0, count - 1))
    }
}
