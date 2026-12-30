import XCTest
@testable import HushCore

private class Target: NSObject {
    var got: [Any?] = []
    @objc dynamic func one(_ a: NSArray?) { got = [a] }
    @objc dynamic func two(_ a: NSArray?, origin: NSString?) { got = [a, origin] }
    @objc dynamic func typing(_ s: UInt, jid: NSString, update: Bool, meta: Bool, agent: NSString?) {
        got = [s, jid, update, meta, agent]
    }
    @objc dynamic func revoke(_ m: NSString, by: NSString, on: NSDate, late: Bool, admin: NSString?, action: (() -> Void)?) {
        got = [m, by, on, late, admin]
        action?()
    }
}

final class CounterTests: XCTestCase {
    private func hook(_ selector: String, _ shape: String) -> Hook {
        Hook(feature: "x", className: NSStringFromClass(Target.self), selector: selector, shape: shape)
    }
    func testCountsAndPassesEverythingThrough() {
        var seen: [String] = []
        let shapes = [("one:", "v24@0:8@16"), ("two:origin:", "v32@0:8@16@24"),
                      ("typing:jid:update:meta:agent:", "v48@0:8Q16@24B32B36@40"),
                      ("revoke:by:on:late:admin:action:", "v60@0:8@16@24@32B40@44@?52")]
        for (selector, shape) in shapes {
            XCTAssertTrue(count(hook(selector, shape)) { seen.append("\(selector) \($0)") }, selector)
        }
        let t = Target()
        t.one(["a", "b"])
        XCTAssertEqual(t.got[0] as? NSArray, ["a", "b"])
        t.two(nil, origin: "o")
        XCTAssertNil(t.got[0]); XCTAssertEqual(t.got[1] as? String, "o")
        t.typing(3, jid: "j", update: true, meta: false, agent: nil)
        XCTAssertEqual(t.got[0] as? UInt, 3); XCTAssertEqual(t.got[1] as? String, "j")
        XCTAssertEqual(t.got[2] as? Bool, true); XCTAssertEqual(t.got[3] as? Bool, false); XCTAssertNil(t.got[4])
        var ran = false
        let date = NSDate()
        t.revoke("m", by: "b", on: date, late: true, admin: "admin", action: { ran = true })
        XCTAssertEqual(t.got[2] as? NSDate, date); XCTAssertEqual(t.got[3] as? Bool, true)
        XCTAssertEqual(t.got[4] as? String, "admin"); XCTAssertTrue(ran)
        // Only sizes and state numbers are reported, never contents.
        XCTAssertEqual(seen, ["one: 2", "two:origin: 0", "typing:jid:update:meta:agent: 3", "revoke:by:on:late:admin:action: 1"])
    }
    func testRefusesAnythingUnexpected() {
        XCTAssertFalse(count(hook("one:", "v32@0:8@16@24")) { _ in })
        XCTAssertFalse(count(hook("gone:", "v24@0:8@16")) { _ in })
    }
}
