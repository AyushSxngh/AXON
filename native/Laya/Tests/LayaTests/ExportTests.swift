import XCTest
@testable import Laya

final class ExportTests: XCTestCase {
    private let raw = #"{"status":"success","model":"laya-mlx","latency_ms":12.5,"usage":{"input_tokens":42,"output_tokens":0},"answers":{"department":{"type":"choice","choice":"billing","confidence":0.9,"action":{"act_probability":0.8}},"refund_requested":{"type":"noul","noul":0.03},"urgency":{"type":"score","score":1.25,"confidence":0.4,"legend":{"0":"Low","1":{"label":"High"}}}}}"#
    private func fixture() throws -> Message {
        var message = Message(text: "First | line\nSecond **line**\n\n<customer>")
        message.prediction = try JSONDecoder().decode(Prediction.self, from: Data(raw.utf8))
        message.raw = raw
        return message
    }
    func testMarkdownIncludesEveryDecisionAndMultilineQuote() throws {
        let text = try VerdictExport.markdown(for: fixture())
        XCTAssertTrue(text.contains("| Department | Billing | — | Distribution certainty | 90.0% |"))
        XCTAssertTrue(text.contains("| Refund Requested | No | 3.0% | Outcome confidence | 97.0% |"))
        XCTAssertTrue(text.contains("| Urgency |"))
        XCTAssertTrue(text.contains("> First \\| line\n> Second \\*\\*line\\*\\*\n> \n> &lt;customer&gt;"))
        XCTAssertLessThan(try XCTUnwrap(text.range(of: "Department")?.lowerBound), try XCTUnwrap(text.range(of: "Urgency")?.lowerBound))
    }
    func testMarkdownEscapesTableCells() throws {
        var message = try fixture()
        message.prediction = try JSONDecoder().decode(Prediction.self, from: Data(#"{"latency_ms":1,"usage":{},"answers":{"a|b":{"type":"choice","choice":"x|y\nz","confidence":0.2}}}"#.utf8))
        let text = try VerdictExport.markdown(for: message)
        XCTAssertTrue(text.contains("A\\|B"))
        XCTAssertFalse(text.contains("y\nz"))
        XCTAssertEqual(text.components(separatedBy: "\n").filter { $0.hasPrefix("| ") }.count, 3)
    }
    func testJSONPreservesRawUnknownFieldsAndStructuredLegend() throws {
        let text = try VerdictExport.json(for: fixture())
        XCTAssertTrue(text.contains("\n"))
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? NSDictionary)
        XCTAssertEqual(result, original)
    }
    func testOlderResponseDecodingAndJSONFallback() throws {
        var message = try fixture()
        XCTAssertNil(message.prediction?.active_memory_mb)
        XCTAssertNil(message.prediction?.peak_memory_mb)
        message.raw = nil
        let decoded = try JSONDecoder().decode(Prediction.self, from: Data(VerdictExport.json(for: message).utf8))
        XCTAssertEqual(decoded.answers["refund_requested"]?.noul, 0.03)
    }
    func testTelemetryDecoding() throws {
        let data = Data(#"{"answers":{},"latency_ms":2,"usage":{},"active_memory_mb":120.3,"peak_memory_mb":200.4}"#.utf8)
        let result = try JSONDecoder().decode(Prediction.self, from: data)
        XCTAssertEqual(result.active_memory_mb, 120.3)
        XCTAssertEqual(result.peak_memory_mb, 200.4)
    }
    func testExportsRejectMissingResultOrMalformedRawJSON() throws {
        XCTAssertThrowsError(try VerdictExport.markdown(for: Message(text: "pending")))
        XCTAssertThrowsError(try VerdictExport.json(for: Message(text: "pending")))
        var message = try fixture()
        message.raw = "[]"
        XCTAssertThrowsError(try VerdictExport.json(for: message))
    }
    func testLatencyHistoryRetainsNewestTwentyAndRejectsInvalidValues() throws {
        var history: [Double] = []
        for sample in 1...25 { history = LatencySummary.appending(Double(sample), to: history) }
        XCTAssertEqual(history, Array(6...25).map(Double.init))
        XCTAssertEqual(LatencySummary.appending(.nan, to: history), history)
        XCTAssertEqual(LatencySummary.appending(-1, to: history), history)
        let summary = try XCTUnwrap(LatencySummary(history))
        XCTAssertEqual(summary.minimum, 6)
        XCTAssertEqual(summary.average, 15.5)
        XCTAssertEqual(summary.maximum, 25)
        XCTAssertNil(LatencySummary([]))
    }
}
