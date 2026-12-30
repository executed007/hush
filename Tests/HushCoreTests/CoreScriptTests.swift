import JavaScriptCore
import XCTest

/// Runs the real hush-core.js against a fake page.
final class CoreScriptTests: XCTestCase {
    var js: JSContext!

    override func setUpWithError() throws {
        js = JSContext()
        js.exceptionHandler = { _, e in XCTFail("JS error: \(e?.toString() ?? "?")") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        js.evaluateScript(try String(contentsOf: root.appendingPathComponent("Resources/hush-core.js"), encoding: .utf8))
        js.evaluateScript("""
        var loggedIn = true, calls = {read: 0, typing: 0, revoke: 0}, result = {read: true, typing: true, revoke: true};
        function attach(name) { calls[name]++; if (result[name] === "throw") throw new Error("gone"); return result[name]; }
        var fake = {
          isLoggedIn: function () { if (loggedIn === "throw") throw new Error("gone"); return loggedIn; },
          hookRead: function (f) { return attach("read"); },
          hookTyping: function (f) { return attach("typing"); },
          hookRevoke: function (f) { return attach("revoke"); }
        };
        var hush = createHush(fake, {ticks: true, typing: true, deleted: true});
        """)
    }

    func run(_ code: String) -> String { js.evaluateScript(code).toString() }
    func status(_ code: String) -> String { run("var s = \(code); [s.ticks, s.typing, s.deleted].join()") }

    func testLoggedOut() {
        js.evaluateScript("loggedIn = false")
        XCTAssertEqual(status("hush.tick(0)"), "loggedOut,loggedOut,loggedOut")
        XCTAssertEqual(run("calls.read"), "0")
    }
    func testAttachedIsWorkingAndAttachesOnce() {
        XCTAssertEqual(status("hush.tick(0)"), "working,working,working")
        XCTAssertEqual(status("hush.tick(1)"), "working,working,working")
        XCTAssertEqual(run("calls.read"), "1")
    }
    func testNotReadyIsPendingThenBrokenAfter20Seconds() {
        js.evaluateScript("result.read = false")
        XCTAssertEqual(status("hush.tick(0)"), "pending,working,working")
        XCTAssertEqual(status("hush.tick(19)"), "pending,working,working")
        XCTAssertEqual(status("hush.tick(1)"), "broken,working,working")
    }
    func testOneFailureDoesNotStopTheOthers() {
        js.evaluateScript("result.read = 'throw'")
        XCTAssertEqual(status("hush.tick(0)"), "broken,working,working")
    }
    func testUnclearLoginStateIsNotTreatedAsLoggedOut() {
        js.evaluateScript("loggedIn = 'throw'")
        XCTAssertEqual(status("hush.tick(0)"), "broken,broken,broken")
    }
    func testLoggingBackInAttachesAgain() {
        _ = status("hush.tick(0)")
        js.evaluateScript("loggedIn = false")
        XCTAssertEqual(status("hush.tick(1)"), "loggedOut,loggedOut,loggedOut")
        js.evaluateScript("loggedIn = true")
        XCTAssertEqual(status("hush.tick(1)"), "working,working,working")
        XCTAssertEqual(run("calls.read"), "2")
    }
}
