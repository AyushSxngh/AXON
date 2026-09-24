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
        XCTAssertEqual(answer.displayedOutcomeProbability, 0.97)
        XCTAssertEqual(answer.displayedOutcomeLabel, "Probability of No")
        XCTAssertEqual(answer.displayedProbabilities["Yes"], 0.03)
        XCTAssertEqual(answer.displayedProbabilities["No"], 0.97)
    }
    func testOlderSavedBinaryResponseAndTie() throws {
        let old = try decode(#"{"type":"noul","noul":0.97}"#)
        XCTAssertEqual(old.value, "Yes")
        XCTAssertEqual(old.displayedConfidence, 0.97)
        XCTAssertEqual(old.displayedOutcomeProbability, 0.97)
        XCTAssertEqual(old.displayedOutcomeLabel, "Probability of Yes")
        let tie = try decode(#"{"type":"noul","noul":0.5}"#)
        XCTAssertEqual(tie.value, "Uncertain")
        XCTAssertEqual(tie.displayedConfidence, 0.5)
        XCTAssertEqual(tie.displayedOutcomeProbability, 0.5)
        XCTAssertEqual(tie.displayedOutcomeLabel, "Probability of either outcome")
    }
    func testBinaryDisplayedProbabilityOutcomes() throws {
        let yesAnswer = try decode(#"{"type":"noul","noul":0.85}"#)
        XCTAssertEqual(yesAnswer.value, "Yes")
        XCTAssertEqual(yesAnswer.displayedOutcomeProbability, 0.85)
        XCTAssertEqual(yesAnswer.displayedOutcomeLabel, "Probability of Yes")

        let noAnswer = try decode(#"{"type":"noul","noul":0.15}"#)
        XCTAssertEqual(noAnswer.value, "No")
        XCTAssertEqual(noAnswer.displayedOutcomeProbability, 0.85)
        XCTAssertEqual(noAnswer.displayedOutcomeLabel, "Probability of No")

        let tieAnswer = try decode(#"{"type":"noul","noul":0.5}"#)
        XCTAssertEqual(tieAnswer.value, "Uncertain")
        XCTAssertEqual(tieAnswer.displayedOutcomeProbability, 0.5)
        XCTAssertEqual(tieAnswer.displayedOutcomeLabel, "Probability of either outcome")
    }
    func testStructuredScoreLegendAndNumericOrder() throws {
        let answer = try decode(#"{"type":"score","score":1.2,"confidence":0.3,"legend":{"0":"Calm","2":{"label":"Urgent","level":2},"10":["Critical","Outage"]},"probabilities":{"0":0.2,"2":0.7,"10":0.1}}"#)
        XCTAssertEqual(answer.probabilityKeys, ["0", "2", "10"])
        XCTAssertEqual(answer.legend?["0"]?.displayText, "Calm")
        XCTAssertEqual(answer.legend?["2"]?.displayText, #"{"label":"Urgent","level":2}"#)
        XCTAssertEqual(answer.legend?["10"]?.displayText, #"["Critical","Outage"]"#)
        XCTAssertEqual(answer.confidenceLabel, "Distribution certainty")
    }

    func testChoiceAnswerOutcomeProbabilityAndLabel() throws {
        let answer = try decode(#"{"type":"choice","choice":"billing","confidence":0.35,"probabilities":{"billing":0.88,"sales":0.10,"support":0.02}}"#)
        XCTAssertEqual(answer.value, "Billing")
        XCTAssertEqual(answer.displayedOutcomeProbability, 0.88)
        XCTAssertEqual(answer.displayedOutcomeLabel, "Probability of Billing")
        XCTAssertEqual(answer.confidence, 0.35)
        XCTAssertEqual(answer.confidenceLabel, "Distribution certainty")
    }

    func testChoiceAnswerWithoutProbabilitiesFallsBackToConfidence() throws {
        let answer = try decode(#"{"type":"choice","choice":"sales_inquiry","confidence":0.92}"#)
        XCTAssertEqual(answer.value, "Sales Inquiry")
        XCTAssertEqual(answer.displayedOutcomeProbability, 0.92)
        XCTAssertEqual(answer.displayedOutcomeLabel, "Probability of Sales Inquiry")
        XCTAssertEqual(answer.confidence, 0.92)
    }
}
