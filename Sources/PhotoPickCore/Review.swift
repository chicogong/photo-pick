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
