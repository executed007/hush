import XCTest
@testable import HushCore

final class SwitchesTests: XCTestCase {
    func testAllOnByDefaultAndChangesAreRemembered() throws {
        let name = "hush.tests.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let switches = Switches(defaults: defaults)
        XCTAssertEqual(switches.on, ["ticks", "typing", "deleted", "lock"])
        switches.set(.typing, false)
        XCTAssertFalse(Switches(defaults: defaults).isOn(.typing))
        XCTAssertEqual(switches.on, ["ticks", "deleted", "lock"])
        switches.set(.typing, true)
        XCTAssertTrue(switches.isOn(.typing))
    }
}

final class DeletedListTests: XCTestCase {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("deleted-\(UUID())")
    var aside: URL { file.appendingPathExtension("damaged") }
    override func tearDown() { for f in [file, aside] { try? FileManager.default.removeItem(at: f) } }

    func testRememberedAfterReopening() throws {
        let list = DeletedList(file: file)
        XCTAssertFalse(list.contains("A"))
        try list.add("A")
        try list.add("B")
        XCTAssertTrue(DeletedList(file: file).contains("A"))
        XCTAssertTrue(DeletedList(file: file).contains("B"))
        XCTAssertFalse(DeletedList(file: file).contains("C"))
    }
    func testDamagedFileIsSetAsideNotOverwritten() throws {
        try Data("not a list".utf8).write(to: file)
        let list = DeletedList(file: file)
        XCTAssertTrue(list.damaged)
        try list.add("A")
        XCTAssertEqual(try Data(contentsOf: aside), Data("not a list".utf8))
        XCTAssertTrue(DeletedList(file: file).contains("A"))
    }
    func testStillLabelledNowIfSavingFails() {
        let list = DeletedList(file: URL(fileURLWithPath: "/nowhere/list"))
        XCTAssertThrowsError(try list.add("A"))
        XCTAssertTrue(list.contains("A"))
    }
}

final class RelabelTests: XCTestCase {
    func testSwapsTheWordAndKeepsSpacingAndStyle() {
        let style: [NSAttributedString.Key: Any] = [.init("size"): 11]
        let new = relabel(NSAttributedString(string: "Edited ", attributes: style), as: "Deleted")
        XCTAssertEqual(new, NSAttributedString(string: "Deleted ", attributes: style))
        XCTAssertEqual(relabel(NSAttributedString(string: " "), as: "Deleted").string, " ")
    }
}
