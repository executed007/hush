import XCTest
@testable import HushCore

final class NextLabelTests: XCTestCase {
    func armed(_ label: ForwardLabel, _ chat: String = "a") -> NextLabel {
        var n = NextLabel()
        n.choose(label, chat: chat)
        return n
    }
    func testOffByDefault() { var n = NextLabel(); XCTAssertNil(n.take(for: "a")) }
    func testAppliesOnce() {
        var n = armed(.many)
        XCTAssertEqual(n.take(for: "a"), .many)
        XCTAssertNil(n.take(for: "a"))
    }
    func testVisibleLabelNeverReachesAnotherChat() {
        var n = armed(.forwarded)
        XCTAssertNil(n.take(for: "b"))
        XCTAssertNil(n.take(for: "a"), "a send elsewhere cancels it")
    }
    func testNoLabelFollowsARealForwardToAnotherChat() {
        var n = armed(.none)
        XCTAssertEqual(n.take(for: "b"), ForwardLabel.none)
        XCTAssertNil(n.take(for: "b"))
    }
    func testNoLabelSurvivesOpeningTheChatItIsForwardedTo() {
        var n = armed(.none)
        n.opened("b")
        XCTAssertEqual(n.take(for: "b"), ForwardLabel.none)
    }
    func testSwitchingChatsCancelsAVisibleLabel() {
        for label in [ForwardLabel.forwarded, .many] {
            var n = armed(label)
            n.opened("a"); XCTAssertEqual(n.label, label)
            n.opened("b"); XCTAssertNil(n.label)
        }
    }
    func testLeavingTheChatCancels() { var n = armed(.many); n.opened(nil); XCTAssertNil(n.label) }
    func testCancel() { var n = armed(.many); n.cancel(); XCTAssertNil(n.take(for: "a")) }
    func testAnOlderUnsentMessageIsLeftAloneAndDoesNotUseItUp() {
        let now = Date()
        var n = NextLabel()
        n.choose(.many, chat: "a", at: now)
        XCTAssertNil(n.take(for: "a", written: now.addingTimeInterval(-60)))
        XCTAssertEqual(n.take(for: "a", written: now.addingTimeInterval(3)), .many)
    }
    func testScoresMatchWhatsApp() { XCTAssertEqual(ForwardLabel.allCases.map(\.rawValue), [0, 1, 127]) }
}
