import XCTest
@testable import HushCore

private class Sample: NSObject {
    @objc dynamic func send(_ item: NSObject) {}
}

final class HookTests: XCTestCase {
    func hook(_ cls: String? = nil, _ selector: String = "send:", _ shape: String = "v24@0:8@16") -> Hook {
        Hook(feature: "ticks", className: cls ?? NSStringFromClass(Sample.self), selector: selector, shape: shape)
    }
    func testExpectedFunctionIsFound() { XCTAssertTrue(hook().matches) }
    func testMissingClass() { XCTAssertFalse(hook("NoSuchClass").matches) }
    func testMissingFunction() { XCTAssertFalse(hook(nil, "sendAll:").matches) }
    func testDifferentShape() { XCTAssertFalse(hook(nil, "send:", "v32@0:8@16@24").matches) }

    func testWorkingNeedsAMatchAndABlock() {
        XCTAssertEqual(status(of: [hook()], blocked: ["ticks"]), ["ticks": "working"])
        XCTAssertEqual(status(of: [hook()], blocked: []), ["ticks": "broken"])
        XCTAssertEqual(status(of: [hook("NoSuchClass")], blocked: ["ticks"]), ["ticks": "broken"])
    }
    func testOneBadFunctionBreaksItsFeature() {
        XCTAssertEqual(status(of: [hook(), hook(nil, "sendAll:")], blocked: ["ticks"]), ["ticks": "broken"])
        XCTAssertEqual(status(of: [hook(nil, "sendAll:"), hook()], blocked: ["ticks"]), ["ticks": "broken"])
    }
}
