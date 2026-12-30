import CryptoKit
import Security
import XCTest
@testable import HushCore

final class KeyStoreTests: XCTestCase {
    let key = SymmetricKey(size: .bits256)
    var file: URL!

    override func setUpWithError() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("keys")
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    func item(_ account: String, _ extra: [CFString: Any] = [:]) -> [String: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "svc", kSecAttrAccount: account]
        q.merge(extra) { $1 }
        return Dictionary(uniqueKeysWithValues: q.map { ($0 as String, $1) })
    }
    func secret(_ s: String) -> [CFString: Any] { [kSecValueData: Data(s.utf8)] }
    func read(_ store: KeyStore, _ account: String) -> String? {
        (store.copy(item(account, [kSecReturnData: true])).1 as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    func testAddThenRead() throws {
        let s = try KeyStore(file: file, key: key)
        XCTAssertEqual(s.add(item("a", secret("one"))).0, errSecSuccess)
        XCTAssertEqual(read(s, "a"), "one")
    }
    func testDuplicateIsRefused() throws {
        let s = try KeyStore(file: file, key: key)
        _ = s.add(item("a", secret("one")))
        XCTAssertEqual(s.add(item("a", secret("two"))).0, errSecDuplicateItem)
        XCTAssertEqual(read(s, "a"), "one")
    }
    func testAccessGroupsAreSeparate() throws {
        let s = try KeyStore(file: file, key: key)
        XCTAssertEqual(s.add(item("a", secret("x").merging([kSecAttrAccessGroup: "g1"]) { $1 })).0, errSecSuccess)
        XCTAssertEqual(s.add(item("a", secret("y").merging([kSecAttrAccessGroup: "g2"]) { $1 })).0, errSecSuccess)
        XCTAssertEqual(s.copy(item("a", [kSecAttrAccessGroup: "g2", kSecReturnData: true])).1 as? Data, Data("y".utf8))
    }
    func testMissingItem() throws {
        let s = try KeyStore(file: file, key: key)
        XCTAssertEqual(s.copy(item("a")).0, errSecItemNotFound)
        XCTAssertEqual(s.update(item("a"), [:]), errSecItemNotFound)
        XCTAssertEqual(s.delete(item("a")), errSecItemNotFound)
    }
    func testUpdateAndDelete() throws {
        let s = try KeyStore(file: file, key: key)
        _ = s.add(item("a", secret("one")))
        XCTAssertEqual(s.update(item("a"), [kSecValueData as String: Data("two".utf8)]), errSecSuccess)
        XCTAssertEqual(read(s, "a"), "two")
        XCTAssertEqual(s.delete(item("a")), errSecSuccess)
        XCTAssertNil(read(s, "a"))
    }
    func testMatchAllReturnsAttributes() throws {
        let s = try KeyStore(file: file, key: key)
        _ = s.add(item("a", secret("one")))
        _ = s.add(item("b", secret("two")))
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecMatchLimit as String: kSecMatchLimitAll,
                                kSecReturnAttributes as String: true]
        let all = s.copy(q).1 as? [[String: Any]]
        XCTAssertEqual(Set(all?.compactMap { $0[kSecAttrAccount as String] as? String } ?? []), ["a", "b"])
        XCTAssertNil(all?.first?[kSecValueData as String])
    }
    func testSurvivesReopeningAndIsNotPlainText() throws {
        _ = try KeyStore(file: file, key: key).add(item("account-name", secret("top-secret")))
        XCTAssertEqual(read(try KeyStore(file: file, key: key), "account-name"), "top-secret")
        let raw = try Data(contentsOf: file)
        XCTAssertNil(raw.range(of: Data("top-secret".utf8)))
        XCTAssertNil(raw.range(of: Data("account-name".utf8)))
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }
    func testWrongKeyOrDamageStopsAndKeepsTheFile() throws {
        _ = try KeyStore(file: file, key: key).add(item("a", secret("one")))
        let before = try Data(contentsOf: file)
        XCTAssertThrowsError(try KeyStore(file: file, key: SymmetricKey(size: .bits256)))
        XCTAssertEqual(try Data(contentsOf: file), before)
        try Data("damaged".utf8).write(to: file)
        XCTAssertThrowsError(try KeyStore(file: file, key: key))
        XCTAssertEqual(try Data(contentsOf: file), Data("damaged".utf8))
    }
    func testUnsupportedValueIsRefused() throws {
        let s = try KeyStore(file: file, key: key)
        XCTAssertEqual(s.add(item("a", [kSecValueRef: NSObject()])).0, errSecUnimplemented)
        XCTAssertEqual(s.copy(item("a")).0, errSecItemNotFound)
    }
    func testFailedSaveIsReportedAndUndone() throws {
        let s = try KeyStore(file: file.appendingPathComponent("no/such/folder"), key: key)
        XCTAssertEqual(s.add(item("a", secret("one"))).0, errSecIO)
        XCTAssertNil(read(s, "a"))
    }
}
