import Foundation

/// Pure serialization helpers, independent of the pasteboard and saved conversations.
enum VerdictExport {
    enum ExportError: LocalizedError {
        case noResult, invalidJSON, clipboard
        var errorDescription: String? {
            switch self {
            case .noResult: "There is no result to export."
            case .invalidJSON: "The saved response is not a JSON object."
            case .clipboard: "The clipboard could not be updated."
            }
        }
    }
    static func markdown(for message: Message) throws -> String {
        guard let prediction = message.prediction else { throw ExportError.noResult }
        var lines = ["AXON decision summary", "", "| Field | Result | Probability of Yes | Confidence measure | Value |",
                     "| --- | --- | --- | --- | --- |"]
        for key in prediction.answers.keys.sorted() {
            guard let answer = prediction.answers[key] else { continue }
            let cells = [key.replacingOccurrences(of: "_", with: " ").capitalized, answer.value,
                         percent(answer.noul), answer.confidenceLabel, percent(answer.displayedConfidence)]
            lines.append("| " + cells.map(escapeCell).joined(separator: " | ") + " |")
        }
        lines += ["", "Original message:", ""]
        lines += message.text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { "> " + escapeInline($0) }
        return lines.joined(separator: "\n")
    }
    static func json(for message: Message) throws -> String {
        guard let prediction = message.prediction else { throw ExportError.noResult }
        let data: Data
        if let raw = message.raw { data = Data(raw.utf8) }
        else { data = try JSONEncoder().encode(prediction) }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ExportError.invalidJSON }
        return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
    private static func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.1f%%", locale: Locale(identifier: "en_US_POSIX"), value * 100)
    }
    private static func escapeInline(_ text: String) -> String {
        var escaped = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        for character in ["\\", "|", "`", "*", "_", "[", "]", "#", "~"] {
            escaped = escaped.replacingOccurrences(of: character, with: "\\" + character)
        }
        return escaped
    }
    private static func escapeCell(_ text: String) -> String {
        escapeInline(text).replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
    }
}

struct LatencySummary {
    static let minimumSampleCount = 8
    let minimum: Double
    let average: Double
    let maximum: Double
    let count: Int
    var hasSufficientSamples: Bool { count >= Self.minimumSampleCount }

    init?(_ history: [Double]) {
        let values = history.filter { $0.isFinite && $0 >= 0 }
        guard let first = values.first else { return nil }
        count = values.count
        minimum = values.min() ?? first
        maximum = values.max() ?? first
        average = values.reduce(0, +) / Double(values.count)
    }
    static func appending(_ value: Double, to history: [Double]) -> [Double] {
        guard value.isFinite, value >= 0 else { return history }
        return Array((history + [value]).suffix(20))
    }
}
