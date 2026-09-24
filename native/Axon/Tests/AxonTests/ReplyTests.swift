import XCTest
@testable import Axon

final class ReplyTests: XCTestCase {
    func testReplyPayloadUsesPredictionAnswersObject() throws {
        let prediction = try JSONDecoder().decode(Prediction.self, from: Data(#"{"latency_ms":2,"usage":{},"answers":{"refund_requested":{"type":"noul","noul":0.95,"confidence":0.95}}}"#.utf8))
        let request = ReplyRequest(message: "Refund please", answers: prediction.answers, tone: ReplyTone.professional.rawValue)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(object["message"] as? String, "Refund please")
        XCTAssertEqual(object["tone"] as? String, "professional")
        let answers = try XCTUnwrap(object["answers"] as? [String: [String: Any]])
        XCTAssertEqual(answers["refund_requested"]?["noul"] as? Double, 0.95)
        XCTAssertNil(object["latency_ms"])
    }
    func testSuccessAndUnavailableResponsesDecode() throws {
        let success = try JSONDecoder().decode(ReplyResponse.self, from: Data(#"{"status":"success","draft":"Please review.","latency_ms":12}"#.utf8))
        XCTAssertEqual(success.draft, "Please review.")
        let error = try JSONDecoder().decode(ReplyResponse.self, from: Data(#"{"status":"error","error":"Reply model is not loaded."}"#.utf8))
        XCTAssertEqual(error.error, "Reply model is not loaded.")
        XCTAssertNil(error.draft)
    }
}
