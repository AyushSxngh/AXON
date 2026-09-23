import XCTest
@testable import Laya

final class URLAndSecurityTests: XCTestCase {
    func testValidURLParsing() {
        let url = URL(string: "laya://triage?text=Need%20help%20with%20billing")!
        let parsed = Store.parseTriageURL(url)
        XCTAssertEqual(parsed, "Need help with billing")
    }

    func testOverLongTextCappedAt2000() {
        let longText = String(repeating: "x", count: 2500)
        let encoded = longText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
        let url = URL(string: "laya://triage?text=\(encoded)")!
        let parsed = Store.parseTriageURL(url)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.count, 2000)
        XCTAssertEqual(parsed, String(repeating: "x", count: 2000))
    }

    func testUnknownHostIgnored() {
        let url1 = URL(string: "laya://other?text=Hello")!
        XCTAssertNil(Store.parseTriageURL(url1))

        let url2 = URL(string: "laya://settings?text=Hello")!
        XCTAssertNil(Store.parseTriageURL(url2))

        let url3 = URL(string: "https://triage?text=Hello")!
        XCTAssertNil(Store.parseTriageURL(url3))
    }

    func testMissingOrEmptyTextIgnored() {
        let url1 = URL(string: "laya://triage")!
        XCTAssertNil(Store.parseTriageURL(url1))

        let url2 = URL(string: "laya://triage?text=")!
        XCTAssertNil(Store.parseTriageURL(url2))

        let url3 = URL(string: "laya://triage?other=value")!
        XCTAssertNil(Store.parseTriageURL(url3))
    }

    func testUnknownQueryParametersIgnored() {
        let url = URL(string: "laya://triage?text=Valid&hack=true&draft=yes")!
        let parsed = Store.parseTriageURL(url)
        XCTAssertEqual(parsed, "Valid")
    }

    func testTokenGeneration() {
        let token1 = Store.generateAuthToken()
        let token2 = Store.generateAuthToken()

        XCTAssertEqual(token1.count, 32)
        XCTAssertEqual(token2.count, 32)
        XCTAssertNotEqual(token1, token2)

        // Verify hex characters only
        let hexCharacterSet = CharacterSet(charactersIn: "0123456789abcdef")
        XCTAssertTrue(token1.unicodeScalars.allSatisfy { hexCharacterSet.contains($0) })
        XCTAssertTrue(token2.unicodeScalars.allSatisfy { hexCharacterSet.contains($0) })
    }
}
