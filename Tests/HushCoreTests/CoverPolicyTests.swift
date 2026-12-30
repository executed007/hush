import XCTest
@testable import HushCore

final class CoverPolicyTests: XCTestCase {
    let allOn: Set<String> = ["ticks", "typing", "deleted", "lock"]
    func status(_ ticks: String, _ typing: String = "working", _ deleted: String = "working") -> [String: String] {
        ["ticks": ticks, "typing": typing, "deleted": deleted]
    }
    func check(_ want: Cover, locked: Bool = false, offline: Bool = false, enabled: Set<String>? = nil,
               _ status: [String: String], ack: Bool = false, line: UInt = #line) {
        XCTAssertEqual(cover(locked: locked, offline: offline, enabled: enabled ?? allOn, status: status, acknowledged: ack),
                       want, line: line)
    }
    func testLockWinsOverEverything() { check(.lock, locked: true, offline: true, status("broken")) }
    func testOfflineWinsOverStatus() { check(.offline, offline: true, status("broken")) }
    func testLoginScreenIsVisible() { check(.none, status("loggedOut", "loggedOut", "loggedOut")) }
    func testPendingCovers() {
        check(.checking, status("pending"))
        check(.checking, status("working", "pending"))
        check(.checking, status("pending"), ack: true)
    }
    func testUnknownStatusCovers() {
        check(.checking, [:])
        check(.checking, status("surprise"))
    }
    func testBrokenWarnsUntilAcknowledged() {
        check(.warning(["ticks"]), status("broken"))
        check(.warning(["ticks", "typing"]), status("broken", "broken"))
        check(.none, status("broken"), ack: true)
    }
    func testDisabledFeatureDoesNotWarn() { check(.none, enabled: ["typing"], status("broken")) }
    func testBrokenDeletedAloneDoesNotCover() { check(.none, status("working", "working", "broken")) }
    func testAllWorkingShowsChats() { check(.none, status("working")) }
}
