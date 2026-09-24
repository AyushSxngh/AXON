import XCTest
@testable import Axon

final class AnswerTests: XCTestCase {
    private func decode(_ text: String) throws -> Answer {
        try JSONDecoder().decode(Answer.self, from: Data(text.utf8))
    }
    func testNegativeBinaryResponseIsClearlyNo() throws {
        let answer = try decode(#"{"type":"noul","noul":0.03,"confidence":0.97}"#)
        XCTAssertEqual(answer.value, "No")
        XCTAssertEqual(answer.displayedConfidence, 0.97)
        XCTAssertEqual(answer.displayedProbabilities["Yes"], 0.03)
        XCTAssertEqual(answer.displayedProbabilities["No"], 0.97)
    }
    func testOlderSavedBinaryResponseAndTie() throws {
        let old = try decode(#"{"type":"noul","noul":0.97}"#)
        XCTAssertEqual(old.value, "Yes")
        XCTAssertEqual(old.displayedConfidence, 0.97)
        let tie = try decode(#"{"type":"noul","noul":0.5}"#)
        XCTAssertEqual(tie.value, "Uncertain")
        XCTAssertEqual(tie.displayedConfidence, 0.5)
    }
    func testStructuredScoreLegendAndNumericOrder() throws {
        let answer = try decode(#"{"type":"score","score":1.2,"confidence":0.3,"legend":{"0":"Calm","2":{"label":"Urgent","level":2},"10":["Critical","Outage"]},"probabilities":{"0":0.2,"2":0.7,"10":0.1}}"#)
        XCTAssertEqual(answer.probabilityKeys, ["0", "2", "10"])
        XCTAssertEqual(answer.legend?["0"]?.displayText, "Calm")
        XCTAssertEqual(answer.legend?["2"]?.displayText, #"{"label":"Urgent","level":2}"#)
        XCTAssertEqual(answer.legend?["10"]?.displayText, #"["Critical","Outage"]"#)
        XCTAssertEqual(answer.confidenceLabel, "Distribution certainty")
    }
}
