import XCTest
@testable import HushCore

final class LinkPolicyTests: XCTestCase {
    func check(_ s: String, _ want: LinkAction, line: UInt = #line) {
        XCTAssertEqual(linkAction(for: URL(string: s)!), want, s, line: line)
    }
    func testWhatsAppStays() { check("https://web.whatsapp.com/x", .stay) }
    func testOtherSitesOpenInBrowser() {
        check("https://example.com", .openInBrowser)
        check("https://web.whatsapp.com.evil.com", .openInBrowser)
        check("http://web.whatsapp.com", .openInBrowser)
    }
    func testLocalAndScriptAddressesAreBlocked() {
        check("file:///etc/hosts", .block)
        check("javascript:1", .block)
    }
}
