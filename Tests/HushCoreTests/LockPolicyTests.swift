import XCTest
@testable import HushCore

final class LockPolicyTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func unlockedPolicy() -> LockPolicy {
        var p = LockPolicy(enabled: true)
        p.unlocked()
        return p
    }

    func testLockedAtLaunch() {
        var p = LockPolicy(enabled: true)
        XCTAssertTrue(p.isLocked(at: t0))
    }
    func testDisabledNeverLocks() {
        var p = LockPolicy(enabled: false)
        p.slept()
        XCTAssertFalse(p.isLocked(at: t0))
    }
    func testTurningLockOnDoesNotLockImmediately() {
        var p = LockPolicy(enabled: false)
        p.slept()
        p.enabled = true
        XCTAssertFalse(p.isLocked(at: t0))
    }
    func testShortAwayStaysOpen() {
        var p = unlockedPolicy()
        p.resignedActive(at: t0)
        XCTAssertFalse(p.isLocked(at: at(299)))
    }
    func testLongAwayLocksInBackground() {
        var p = unlockedPolicy()
        p.resignedActive(at: t0)
        XCTAssertTrue(p.isLocked(at: at(300)))
    }
    func testReturningLateStaysLocked() {
        var p = unlockedPolicy()
        p.resignedActive(at: t0)
        p.becameActive(at: at(301))
        XCTAssertTrue(p.isLocked(at: at(302)))
    }
    func testReturningEarlyResets() {
        var p = unlockedPolicy()
        p.resignedActive(at: t0)
        p.becameActive(at: at(100))
        XCTAssertFalse(p.isLocked(at: at(500)))
    }
    func testSleepLocks() {
        var p = unlockedPolicy()
        p.slept()
        XCTAssertTrue(p.isLocked(at: t0))
    }
}
