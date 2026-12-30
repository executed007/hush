import XCTest
@testable import HushCore

/// Stands in for WhatsApp's functions: same shapes, and remembers what got through.
private final class Fake: NSObject {
    var got: [String] = []
    @objc dynamic func ticks(_ messages: NSArray, origin: NSObject?) { got.append("ticks \(messages.count)") }
    @objc dynamic func played(_ messages: NSArray) { got.append("played \(messages.componentsJoined(by: ","))") }
    @objc dynamic func typing(_ state: UInt, jid: NSObject?, update: Bool, ai: Bool, agent: NSObject?) { got.append("typing \(state)") }
    @objc dynamic func revoke(_ message: NSObject, by: NSObject?, on: NSObject?, early: Bool, admin: NSObject?, later: (() -> Void)?) {
        got.append("revoke \(message) \(early)")
    }
}

final class BlocksTests: XCTestCase {
    private var undo: [() -> Void] = []
    override func tearDown() { undo.forEach { $0() }; undo = [] }

    private func hook(_ selector: String, _ shape: String) -> Hook {
        let method = class_getInstanceMethod(Fake.self, NSSelectorFromString(selector))!
        let original = method_getImplementation(method)
        undo.append { method_setImplementation(method, original) }
        return Hook(feature: "x", className: NSStringFromClass(Fake.self), selector: selector, shape: shape)
    }

    func testTicksStopOnlyWhileOnAndTheOriginalStillSends() throws {
        var on = true
        let send = try XCTUnwrap(blockTicks(hook("ticks:origin:", "v32@0:8@16@24")) { on })
        let fake = Fake()
        fake.ticks(["a"], origin: nil)
        XCTAssertEqual(fake.got, [])
        send(fake, ["a", "b"])
        on = false
        fake.ticks(["a"], origin: nil)
        XCTAssertEqual(fake.got, ["ticks 2", "ticks 1"])
    }

    func testPlayedLetsOnlyAllowedMessagesThrough() {
        var on = true
        XCTAssertTrue(blockViews(hook("played:", "v24@0:8@16"), allow: { $0 as? String == "once" }) { on })
        let fake = Fake()
        fake.played(["voice"])
        fake.played(["voice", "once"])
        on = false
        fake.played(["voice"])
        XCTAssertEqual(fake.got, ["played once", "played voice"])
    }

    func testTypingStopsOnlyWhileOn() {
        var on = true
        XCTAssertTrue(blockTyping(hook("typing:jid:update:ai:agent:", "v48@0:8Q16@24B32B36@40")) { on })
        let fake = Fake()
        for state in [1, 2, 0] as [UInt] { fake.typing(state, jid: nil, update: true, ai: false, agent: nil) }
        XCTAssertEqual(fake.got, [])
        on = false
        fake.typing(1, jid: nil, update: true, ai: false, agent: nil)
        XCTAssertEqual(fake.got, ["typing 1"])
    }

    func testDeletionIsSkippedOnlyWhenKept() {
        XCTAssertTrue(blockDeletion(hook("revoke:by:on:early:admin:later:", "v60@0:8@16@24@32B40@44@?52")) { message, early in
            message as? String == "theirs" && !early
        })
        let fake = Fake()
        fake.revoke("theirs" as NSString, by: nil, on: nil, early: false, admin: nil, later: {})
        fake.revoke("mine" as NSString, by: nil, on: nil, early: false, admin: nil, later: {})
        fake.revoke("theirs" as NSString, by: nil, on: nil, early: true, admin: nil, later: nil)
        XCTAssertEqual(fake.got, ["revoke mine false", "revoke theirs true"])
    }

    func testPlayedVoiceNotesCanGetAReadTickAgain() {
        final class Message: NSObject {
            @objc dynamic var messageStatus: Int
            init(_ status: Int) { messageStatus = status }
        }
        // 4: played, mark held back. 5: played, mark sent. 6: read tick waiting. 8: read tick sent.
        let messages = [4, 5, 6, 8].map(Message.init)
        XCTAssertEqual(readyForReadTick(messages), 1)
        XCTAssertEqual(messages.map(\.messageStatus), [6, 5, 6, 8])
    }

    func testChangedFunctionIsLeftAlone() {
        XCTAssertNil(blockTicks(hook("ticks:origin:", "v24@0:8@16")) { true })
        XCTAssertFalse(blockTyping(hook("played:", "v24@0:8@16")) { true })
        let fake = Fake()
        fake.ticks(["a"], origin: nil)
        XCTAssertEqual(fake.got, ["ticks 1"])
    }
}
