import Foundation

/// Decides when the window is locked. Time is passed in so it can be tested.
public struct LockPolicy {
    static let awayLimit: TimeInterval = 300

    public var enabled: Bool
    private var locked: Bool
    private var awaySince: Date?

    public init(enabled: Bool) {
        self.enabled = enabled
        locked = enabled
    }

    public mutating func resignedActive(at now: Date) { awaySince = now }

    public mutating func becameActive(at now: Date) {
        _ = isLocked(at: now)
        awaySince = nil
    }

    public mutating func slept() { locked = enabled }

    public mutating func unlocked() {
        locked = false
        awaySince = nil
    }

    public mutating func isLocked(at now: Date) -> Bool {
        if enabled, let awaySince, now.timeIntervalSince(awaySince) >= Self.awayLimit { locked = true }
        return enabled && locked
    }
}
