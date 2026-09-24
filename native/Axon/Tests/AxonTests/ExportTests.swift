import XCTest
@testable import Axon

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
        XCTAssertTrue(text.hasPrefix("AXON decision summary"))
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
    func testLatencySummarySampleCounts() throws {
        // Sample count 0: returns nil
        XCTAssertNil(LatencySummary([]))

        // Sample count 1: valid summary, but insufficient (< 8)
        let s1 = try XCTUnwrap(LatencySummary([12.5]))
        XCTAssertEqual(s1.count, 1)
        XCTAssertFalse(s1.hasSufficientSamples)
        XCTAssertEqual(s1.minimum, 12.5)
        XCTAssertEqual(s1.average, 12.5)
        XCTAssertEqual(s1.maximum, 12.5)

        // Sample count 7: valid summary, but insufficient (< 8)
        let s7 = try XCTUnwrap(LatencySummary([10, 12, 14, 16, 18, 20, 22]))
        XCTAssertEqual(s7.count, 7)
        XCTAssertFalse(s7.hasSufficientSamples)

        // Sample count 8: threshold reached (>= 8)
        let s8 = try XCTUnwrap(LatencySummary([10, 12, 14, 16, 18, 20, 22, 24]))
        XCTAssertEqual(s8.count, 8)
        XCTAssertTrue(s8.hasSufficientSamples)
        XCTAssertEqual(s8.minimum, 10)
        XCTAssertEqual(s8.maximum, 24)

        // Sample count 20: capped capacity, sufficient (>= 8)
        let samples20 = (1...20).map(Double.init)
        let s20 = try XCTUnwrap(LatencySummary(samples20))
        XCTAssertEqual(s20.count, 20)
        XCTAssertTrue(s20.hasSufficientSamples)
        XCTAssertEqual(s20.minimum, 1)
        XCTAssertEqual(s20.maximum, 20)
        XCTAssertEqual(s20.average, 10.5)
    }

    func testFormatJSONForDisplayFloatsClampedToFourDecimals() throws {
        let rawJSON = #"""
        {
            "latency_ms": 18.423984729384,
            "status": "success",
            "active": true,
            "tokens": 42,
            "answers": {
                "confidence": 0.85239102938472,
                "score": 2.0,
                "very_small": 0.000049
            }
        }
        """#

        let formatted = VerdictExport.formatJSONForDisplay(rawJSON)
        // Verify formatted is valid JSON
        let data = try XCTUnwrap(formatted.data(using: .utf8))
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        // Verify float formatting: at most 4 decimals
        XCTAssertEqual(dict["latency_ms"] as? Double, 18.424)
        XCTAssertEqual(dict["status"] as? String, "success")
        XCTAssertEqual(dict["active"] as? Bool, true)
        XCTAssertEqual(dict["tokens"] as? Int, 42)

        let answers = try XCTUnwrap(dict["answers"] as? [String: Any])
        XCTAssertEqual(answers["confidence"] as? Double, 0.8524)
        XCTAssertEqual(answers["score"] as? Double, 2.0)
        XCTAssertEqual(answers["very_small"] as? Double, 0.0)

        // Raw string should remain unmodified
        XCTAssertTrue(rawJSON.contains("18.423984729384"))
        XCTAssertTrue(rawJSON.contains("0.85239102938472"))
    }

    func testInvalidJSONReturnsRawUnmodified() {
        let invalid = "not a valid json string"
        XCTAssertEqual(VerdictExport.formatJSONForDisplay(invalid), invalid)
    }
}
