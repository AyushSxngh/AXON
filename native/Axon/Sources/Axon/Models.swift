import Foundation

struct Preset: Decodable, Identifiable {
    var id: String = ""
    let name: String
    let description: String
    let questions: [String: JSONValue]
    enum CodingKeys: String, CodingKey { case name, description, questions }
    var symbol: String {
        switch id { case "support_triage": "person.crop.circle.badge.questionmark"; case "guardrails": "checkmark.shield"; case "email_triage": "envelope"; default: "arrow.triangle.branch" }
    }
    var title: String {
        switch id { case "support_triage": "Customer support"; case "guardrails": "Guardrails"; case "email_triage": "Email & security"; default: "Quick triage" }
    }
}
indirect enum JSONValue: Codable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else { self = .array(try c.decode([JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .string(let v): try c.encode(v); case .number(let v): try c.encode(v); case .bool(let v): try c.encode(v); case .object(let v): try c.encode(v); case .array(let v): try c.encode(v); case .null: try c.encodeNil() }
    }
    var displayText: String {
        if case .string(let text) = self { return text }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "—"
    }
}
struct Answer: Codable {
    let type: String
    let choice: String?
    let score: Double?
    let noul: Double?
    let confidence: Double?
    let probabilities: [String: Double]?
    let legend: [String: JSONValue]?
    var value: String {
        if let choice { return choice.replacingOccurrences(of: "_", with: " ").capitalized }
        if let noul { return noul == 0.5 ? "Uncertain" : noul > 0.5 ? "Yes" : "No" }
        return (score ?? 0).formatted(.number.precision(.fractionLength(2)))
    }
    var displayedConfidence: Double? {
        // Older saved responses did not include binary confidence.
        if let noul { return max(noul, 1 - noul) }
        return confidence
    }
    var displayedOutcomeProbability: Double? {
        if let noul { return max(noul, 1 - noul) }
        if let choice {
            if let prob = displayedProbabilities[choice] ?? probabilities?[choice] ?? probabilities?[choice.lowercased()] {
                return prob
            }
            return confidence
        }
        return nil
    }
    var displayedOutcomeLabel: String? {
        if let noul {
            if noul == 0.5 { return "Probability of either outcome" }
            return noul > 0.5 ? "Probability of Yes" : "Probability of No"
        }
        if let choice {
            return "Probability of \(choice.replacingOccurrences(of: "_", with: " ").capitalized)"
        }
        return nil
    }
    var confidenceLabel: String { noul == nil ? "Distribution certainty" : "Outcome confidence" }
    var confidenceExplanation: String {
        noul == nil
            ? "One minus normalized entropy. This measures how concentrated the distribution is, not the probability that the result is correct."
            : "Probability of the displayed outcome (\(value))."
    }
    var displayedProbabilities: [String: Double] {
        if let noul { return ["No": 1 - noul, "Yes": noul] }
        return probabilities ?? [:]
    }
    var probabilityKeys: [String] {
        displayedProbabilities.keys.sorted {
            if type == "score", let a = Int($0), let b = Int($1) { return a < b }
            return $0 < $1
        }
    }
}
struct Prediction: Codable {
    let answers: [String: Answer]
    let latency_ms: Double
    let usage: [String: Int]
    var active_memory_mb: Double? = nil
    var peak_memory_mb: Double? = nil
}
struct Message: Codable, Identifiable {
    var id = UUID()
    let text: String
    var prediction: Prediction?
    var raw: String?
    var error: String?
}
struct Conversation: Codable, Identifiable {
    var id = UUID()
    var title = "New conversation"
    var preset = "demo_triage"
    var messages: [Message] = []
    var date = Date()
    // Optional so conversations saved by earlier builds still decode.
    var customQuestionsJSON: String?
}


enum ReplyTone: String, CaseIterable {
    case professional, friendly, concise
}
struct ReplyRequest: Encodable {
    let message: String
    let answers: [String: Answer]
    let tone: String
}
struct ReplyResponse: Decodable {
    let status: String
    let draft: String?
    let error: String?
    let latency_ms: Double?
}
